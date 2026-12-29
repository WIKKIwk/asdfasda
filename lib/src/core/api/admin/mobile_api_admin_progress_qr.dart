part of '../mobile_api.dart';

/// A scan may supply one key. Every supplied key must identify the same roll.
bool matchesWipIdentity({
  required String batchId,
  required String qrPayload,
  String expectedBatchId = '',
  String expectedQr = '',
}) {
  final id = expectedBatchId.trim();
  final qr = expectedQr.trim().toUpperCase();
  return (id.isNotEmpty || qr.isNotEmpty) &&
      batchId.trim().isNotEmpty &&
      qrPayload.trim().isNotEmpty &&
      (id.isEmpty || batchId.trim() == id) &&
      (qr.isEmpty || qrPayload.trim().toUpperCase() == qr);
}

void _requireWipIdentity({
  required String batchId,
  required String qrPayload,
  required String expectedBatchId,
  required String expectedQr,
  UsbRpsPrintRequest? job,
}) {
  if (!matchesWipIdentity(
        batchId: batchId,
        qrPayload: qrPayload,
        expectedBatchId: expectedBatchId,
        expectedQr: expectedQr,
      ) ||
      (job != null &&
          job.epc.trim().toUpperCase() != qrPayload.trim().toUpperCase())) {
    throw const MobileApiException(
      code: 'wip_identity_mismatch',
      message: 'WIP ruloni va QR kodi mos kelmadi. Rulonni qayta tekshiring.',
    );
  }
}
