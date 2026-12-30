import 'package:material_ui/material_ui.dart';
import '../../../../core/native_bluetooth_printer.dart' show SamplePaper;
import '../../../../core/native_usb_printer.dart';
import '../../../../core/print_service.dart';
import '../../../../core/session/session_read_scope.dart';
import '../../../../core/widgets/feedback/rps_qr_reprint_sheet.dart';
import 'worker_wip_details_sheet.dart';

// Reuse the last paper selection while this account prints more samples.
({String scope, SamplePaper paper})? _selection;

Future<void> showSampleQr(
  BuildContext context, {
  required String id,
  required String qr,
  required String title,
  required bool fresh,
  required bool Function() canPrint,
  required UsbRpsPrintRequest Function(
          String printer, String mode, SamplePaper paper)
      label,
  required List<RpsQrDetail> details,
}) {
  final scope = currentSessionReadScope();
  var paper =
      _selection?.scope == scope ? _selection!.paper : SamplePaper.standard;
  return showWorkerOutputQr(
      context: context,
      payload: qr,
      canReprint: () => canPrint() && currentSessionReadScope() == scope,
      bluetoothOnly: true,
      printLabel: (option) async {
        final bt = option.bluetoothPrinter;
        if (bt == null || scope != currentSessionReadScope()) {
          throw const RpsQrReprintCancelled();
        }
        final result = await PrintService.printRps(
            label(bt.printer, bt.printMode, paper),
            transport: option.transport,
            bluetoothPrinter: bt,
            bluetoothQrCode: true);
        if (!result.ok) throw StateError('Chop etilmadi');
        return null;
      },
      builder: (reprint) => RpsQrReprintSheet(
          title: 'Andoza №$id',
          payload: qr,
          printLabel: fresh ? 'Chop etish' : 'Qayta chop etish',
          itemName: title,
          successMessage: 'Andoza yorlig‘i printerga yuborildi',
          details: details,
          afterDetails: reprint == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: StatefulBuilder(
                      builder: (context, setState) =>
                          SegmentedButton<SamplePaper>(
                            expandedInsets: EdgeInsets.zero,
                            showSelectedIcon: false,
                            segments: [
                              for (final size in SamplePaper.values)
                                ButtonSegment(
                                    value: size, label: Text(size.caption)),
                            ],
                            selected: {paper},
                            onSelectionChanged: (sizes) => setState(() {
                              paper = sizes.single;
                              _selection = (scope: scope, paper: paper);
                            }),
                          )),
                ),
          onReprint: reprint,
          errorMessage: (_) =>
              'Chop etilmadi. Printerni tekshirib qayta urining.'));
}
