import 'package:material_ui/material_ui.dart';

import '../../../app/access/route_access.dart';
import '../../../app/app_routes.dart';
import '../../../core/api/mobile_api.dart';
import '../../../core/formatters/date_time_formatters.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/native_usb_printer.dart';
import '../../../core/print_service.dart';
import '../../../core/session/session_read_scope.dart';
import '../../../core/widgets/feedback/rps_qr_reprint_sheet.dart';
import '../../../core/widgets/lists/expandable_section_header.dart';
import '../../../core/widgets/lists/history_event_row.dart';
import '../../../core/widgets/lists/m3_segmented_list.dart';
import '../../../core/widgets/shell/app_shell.dart';
import '../../production/logic/canonical_apparatus_groups.dart';
import '../../production/models/production_map_models.dart';
import '../../shared/presentation/widgets/worker_wip_details_sheet.dart';
import '../logic/otk_sample_stages.dart';
import 'otk_navigation.dart';

Future<void> showOtkHistory(BuildContext context, String orderId,
        {bool canPrint = false,
        String? orderLabel,
        ProductionMapDefinition? map}) =>
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => AppShell(
            title: 'OTK andozalari',
            subtitle: orderLabel ?? orderId,
            contentPadding: const EdgeInsets.symmetric(horizontal: 2),
            nativeTopBar: true,
            bottom:
                RouteAccess.canOpen(AppRoutes.otkHome) ? const OtkDock() : null,
            child:
                OtkHistory(orderId: orderId, canPrint: canPrint, map: map))));

String otkError(Object error) => error is MobileApiException
    ? error.message
    : 'Ma’lumotni olib bo‘lmadi. Qayta urinib ko‘ring.';

// Use the existing multiline 56 × 60 mm Bluetooth layout. The QR always
// identifies the sample, never the WIP, pallet or order.
UsbRpsPrintRequest otkLabel(
    OtkSample sample, String printer, String printMode) {
  String short(String text) =>
      String.fromCharCodes(text.replaceAll(RegExp(r'\s+'), ' ').runes.take(38));
  return UsbRpsPrintRequest(
      epc: sample.qr,
      itemCode: sample.qr,
      itemName: sample.title,
      warehouse: 'OTK',
      printer: printer,
      printMode: printMode,
      grossQty: 1,
      unit: 'dona',
      labelKind: 'paddon_code',
      paddonLabelLines: [
        'ACCORD OTK  #${sample.id}',
        'Buyurtma: ${short(sample.number)}',
        short(sample.title),
        'Bosqich: ${short(sample.stage)}',
        if (sample.apparatus != sample.stage)
          'Uskuna: ${short(sample.apparatus)}',
        if (sample.worker.isNotEmpty) 'Ishchi: ${short(sample.worker)}',
        'OTK: ${short(sample.actor)}',
        formatUnixSecondsLocalDateTime(sample.createdAt),
      ]);
}

Future<void> showOtkSample(BuildContext context, OtkSample sample,
    {required bool canPrint, bool fresh = false}) {
  final scope = currentSessionReadScope();
  return showWorkerOutputQr(
      context: context,
      payload: sample.qr,
      canReprint: () => canPrint && currentSessionReadScope() == scope,
      bluetoothOnly: true,
      printLabel: (option) async {
        final bt = option.bluetoothPrinter;
        if (bt == null || scope != currentSessionReadScope()) {
          throw const RpsQrReprintCancelled();
        }
        final result = await PrintService.printRps(
            otkLabel(sample, bt.printer, bt.printMode),
            transport: option.transport,
            bluetoothPrinter: bt,
            bluetoothQrCode: true);
        if (!result.ok) throw StateError('Chop etilmadi');
        return null;
      },
      builder: (reprint) => RpsQrReprintSheet(
          title: 'Andoza №${sample.id}',
          payload: sample.qr,
          printLabel: fresh ? 'Chop etish' : 'Qayta chop etish',
          itemName: sample.title,
          successMessage: 'Andoza yorlig‘i printerga yuborildi',
          details: [
            RpsQrDetail('Buyurtma', sample.number),
            RpsQrDetail('Bosqich', sample.stage),
            RpsQrDetail('Uskuna', sample.apparatus),
            if (sample.worker.isNotEmpty) RpsQrDetail('Ishchi', sample.worker),
            if (sample.rollQr.isNotEmpty)
              RpsQrDetail('Rulon QR', sample.rollQr),
            RpsQrDetail('OTK', sample.actor),
            RpsQrDetail('Olingan vaqt',
                formatUnixSecondsLocalDateTime(sample.createdAt)),
          ],
          onReprint: reprint,
          errorMessage: (_) =>
              'Chop etilmadi. Printerni tekshirib qayta urining.'));
}

class OtkHistory extends StatefulWidget {
  const OtkHistory(
      {super.key, required this.orderId, required this.canPrint, this.map});
  final String orderId;
  final ProductionMapDefinition? map;
  final bool canPrint;
  @override
  State<OtkHistory> createState() => _OtkHistoryState();
}

class _OtkHistoryState extends State<OtkHistory> {
  final _scope = currentSessionReadScope();
  final _rows = <OtkSample>[];
  final _collapsed = <String>{};
  bool _loading = false, _more = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (_loading || _scope != currentSessionReadScope()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = <OtkSample>[];
      var before = append ? _rows.last.id : '0';
      bool more;
      do {
        final page = await MobileApi.instance
            .otkSamples(orderId: widget.orderId, before: before);
        if (!mounted || _scope != currentSessionReadScope()) return;
        rows.addAll(page.samples);
        more = page.more;
        // A stage can span pages. Collect the order before showing stage counts.
        if (!more || widget.map == null) break;
        if (page.samples.isEmpty || page.samples.last.id == before) {
          throw const FormatException('Andozalar sahifasi takrorlandi');
        }
        before = page.samples.last.id;
      } while (more);
      setState(() {
        if (!append) _rows.clear();
        _rows.addAll(rows);
        _more = more;
      });
    } catch (e) {
      if (mounted) setState(() => _error = otkError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _sampleRow(List<OtkSample> rows, int index) {
    final row = rows[index];
    final timestamp = formatUnixSecondsLocalDateTime(row.createdAt).split(' ');
    final grouped = widget.map != null;
    final details = [if (grouped) row.qr, row.actor, timestamp.first]
        .where((value) => value.isNotEmpty)
        .join(' · ');
    return HistoryEventRow(
      key: ValueKey(row.qr),
      slot: M3SegmentedListGeometry.standaloneListSlotForIndex(
          index, rows.length),
      icon: Icons.qr_code_rounded,
      title: grouped
          ? (row.apparatus.trim().isEmpty ? row.stage : row.apparatus)
          : '${row.qr} · №${row.number} · ${row.title}',
      subtitle: grouped ? details : '${row.stage}\n$details',
      timeLabel: timestamp.last,
      onTap: () {
        if (_scope == currentSessionReadScope()) {
          showOtkSample(context, row, canPrint: widget.canPrint);
        }
      },
    );
  }

  String _stageLabel(OtkSampleStage stage) {
    if (stage.label.isNotEmpty) return stage.label;
    final first = stage.samples.first;
    final group = CanonicalApparatusGroup(
        operation: first.operation, apparatus: const []);
    if (group.isClassified) {
      return canonicalApparatusGroupLabel(group, context.l10n);
    }
    return first.stage;
  }

  Widget _section(OtkSampleStage stage, int index) {
    final expanded = !_collapsed.contains(stage.key);
    final rows = stage.samples;
    return M3SegmentSpacedColumn(
      children: [
        ExpandableSectionHeader(
          title:
              '${index + 1}. ${_stageLabel(stage)} · ${rows.length} ta andoza',
          expanded: expanded,
          onTap: () => setState(() {
            if (expanded) {
              _collapsed.add(stage.key);
            } else {
              _collapsed.remove(stage.key);
            }
          }),
        ),
        if (expanded)
          for (var i = 0; i < rows.length; i++) _sampleRow(rows, i),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_scope != currentSessionReadScope()) return const SizedBox.shrink();
    final map = widget.map;
    final groups = map == null ? null : otkSampleStages(map, _rows);
    final count = groups?.length ?? _rows.length;
    return RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: M3SegmentedListGeometry.gap),
            separatorBuilder: (_, __) =>
                const SizedBox(height: M3SegmentedListGeometry.gap),
            itemCount: count + 1,
            itemBuilder: (context, index) {
              if (index == count) {
                if (_loading) return const LinearProgressIndicator();
                if (_error != null) {
                  return TextButton(onPressed: _load, child: Text(_error!));
                }
                if (_more) {
                  return TextButton(
                      onPressed: () => _load(append: true),
                      child: const Text('Yana yuklash'));
                }
                return _rows.isEmpty
                    ? const Center(
                        child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('Hali andoza olinmagan')))
                    : const SizedBox.shrink();
              }
              return groups == null
                  ? _sampleRow(_rows, index)
                  : _section(groups[index], index);
            }));
  }
}
