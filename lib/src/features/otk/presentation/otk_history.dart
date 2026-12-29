import 'package:material_ui/material_ui.dart';

import '../../../core/api/mobile_api.dart';
import '../../../core/formatters/date_time_formatters.dart';
import '../../../core/native_usb_printer.dart';
import '../../../core/print_service.dart';
import '../../../core/session/session_read_scope.dart';
import '../../../core/widgets/feedback/rps_qr_reprint_sheet.dart';
import '../../../core/widgets/lists/app_segment_surface_card.dart';
import '../../../core/widgets/shell/app_shell.dart';
import '../../shared/presentation/widgets/worker_wip_details_sheet.dart';

Future<void> showOtkHistory(BuildContext context, String orderId) =>
    Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => AppShell(
            title: 'OTK andozalari',
            subtitle: orderId,
            nativeTopBar: true,
            child: OtkHistory(orderId: orderId, canPrint: false))));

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
      {super.key,
      this.orderId = '',
      required this.canPrint,
      this.cardSpacing = 6});
  final String orderId;
  final double cardSpacing;
  final bool canPrint;
  @override
  State<OtkHistory> createState() => _OtkHistoryState();
}

class _OtkHistoryState extends State<OtkHistory> {
  final _scope = currentSessionReadScope();
  final _rows = <OtkSample>[];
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
      final page = await MobileApi.instance.otkSamples(
          orderId: widget.orderId, before: append ? _rows.last.id : '0');
      if (!mounted || _scope != currentSessionReadScope()) return;
      setState(() {
        if (!append) _rows.clear();
        _rows.addAll(page.samples);
        _more = page.more;
      });
    } catch (e) {
      if (mounted) setState(() => _error = otkError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_scope != currentSessionReadScope()) return const SizedBox.shrink();
    return RefreshIndicator(
        onRefresh: _load,
        child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(
                vertical: widget.cardSpacing,
                horizontal: widget.orderId.isEmpty ? 0 : widget.cardSpacing),
            itemCount: _rows.length + 1,
            itemBuilder: (context, index) {
              if (index == _rows.length) {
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
              final row = _rows[index];
              return Padding(
                  padding: EdgeInsets.only(bottom: widget.cardSpacing),
                  child: AppSegmentSurfaceCard(
                      child: ListTile(
                    title: Text('№${row.number} · ${row.title}'),
                    subtitle: Text(
                        '${row.stage} · ${row.qr}\n${row.actor} · ${formatUnixSecondsLocalDateTime(row.createdAt)}'),
                    trailing: const Icon(Icons.qr_code_rounded),
                    onTap: () {
                      if (_scope == currentSessionReadScope()) {
                        showOtkSample(context, row, canPrint: widget.canPrint);
                      }
                    },
                  )));
            }));
  }
}
