import 'package:material_ui/material_ui.dart';
import '../../../../core/native_usb_printer.dart';
import '../../../../core/print_service.dart';
import '../../../../core/session/session_read_scope.dart';
import '../../../../core/widgets/feedback/rps_qr_reprint_sheet.dart';
import 'worker_wip_details_sheet.dart';

Future<void> showSampleQr(
  BuildContext context, {
  required String id,
  required String qr,
  required String title,
  required bool fresh,
  required bool Function() canPrint,
  required UsbRpsPrintRequest Function(String printer, String mode) label,
  required List<RpsQrDetail> details,
}) {
  final scope = currentSessionReadScope();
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
            label(bt.printer, bt.printMode),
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
          onReprint: reprint,
          errorMessage: (_) =>
              'Chop etilmadi. Printerni tekshirib qayta urining.'));
}
