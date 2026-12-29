import 'dart:convert';

import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/native_bluetooth_printer.dart';
import 'package:accord_mobile_v2/src/core/native_usb_printer.dart';
import 'package:accord_mobile_v2/src/core/print_service.dart';
import 'package:accord_mobile_v2/src/core/print_transport.dart';
import 'package:accord_mobile_v2/src/core/session/session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'order_scan_bootstrap_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('accord/bluetooth_printer');
  const epcA = '400118DF777A61655B58863F';
  const epcB = '400118DE52D377560B196C52';
  final completedA =
      DateTime(2026, 10, 18, 14, 37).millisecondsSinceEpoch ~/ 1000;
  final completedB =
      DateTime(2026, 10, 17, 9, 12).millisecondsSinceEpoch ~/ 1000;
  final captured = <Map<Object?, Object?>>[];

  Map<String, dynamic> batch(String epc, int completedAt) => {
        'batch_id': 'batch-$epc',
        'order_id': scanOrder,
        'apparatus': scanApparatus,
        'qr_payload': epc,
        'label_item_code': 'ZIZI',
        'label_item_name': 'ZIZI SPONGE YARIM TAYYOR',
        'produced_qty': 6500,
        'uom': 'm',
        'completed_at_unix': completedAt,
      };
  Map<String, dynamic> printJob(String epc) => {
        'ok': true,
        'status': 'prepared',
        'epc': epc,
        'item_code': 'ZIZI',
        'order_code': 'WORK-42',
        'item_name': 'ZIZI SPONGE YARIM TAYYOR',
        'label_kind': 'progress',
        'gross_qty': 107,
        'progress_qty': 6500,
        'progress_unit': 'm',
      };

  Future<void> printBluetooth(UsbRpsPrintRequest request) async {
    await PrintService.printRps(
      request,
      transport: PrintTransport.bluetooth,
      bluetoothPrinter: const BluetoothPrinterProfile(
        name: 'XP-P323B',
        address: 'wip-test-printer',
      ),
    );
  }

  setUp(() async {
    captured.clear();
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.token = 'wip-print-token';
    await TestModeController.instance.setEnabled(false);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'printLabel');
      captured.add(Map<Object?, Object?>.from(call.arguments as Map));
      return <String, Object?>{'ok': true};
    });
  });
  tearDown(() {
    AppSession.instance.token = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
      'queue labels keep each WIP completion time through saved Bluetooth jobs',
      () async {
    await http.runWithClient(() async {
      final result = await MobileApi.instance.adminApparatusQueueActionResult(
        apparatus: scanApparatus,
        orderId: scanOrder,
        action: 'complete',
        printTransport: PrintTransport.bluetooth,
      );
      expect(result.printJob!.completedAtUnix, completedA);
      expect(result.printJobs.map((job) => job.completedAtUnix),
          [completedB, completedA]);
      for (final job in result.printJobs) {
        // Print retries restore the saved job; the original completion survives.
        await printBluetooth(UsbRpsPrintRequest.fromPrintJson(job.toJson()));
      }
    },
        () => MockClient((request) async {
              expect(request.url.path.endsWith('/queue-action'), isTrue);
              return http.Response(
                  jsonEncode({
                    'states': {scanOrder: 'completed'},
                'progress_batch': batch(epcA, 0),
                    'progress_batches': [
                      batch(epcA, completedA),
                      batch(epcB, completedB)
                    ],
                    'print': printJob(epcA),
                    'prints': [printJob(epcB), printJob(epcA)],
                  }),
                  200);
            }));
    expect(captured[0]['completed_at_unix'], completedB);
    expect(captured[0]['order_code'], 'WORK-42');
    expect(captured[0]['progress_code_x'], 84);
    expect((captured[0]['progress_lines'] as List).last['text'], 'ISH KODI: WORK-42');
    expect(captured[0]['completed_at_label'], '17.10.2026 09:12');
    expect(captured[1]['completed_at_unix'], completedA);
    expect(captured[1]['completed_at_label'], '18.10.2026 14:37');
  });

  test('two Rezka slots cannot claim the same QR', () {
    AdminRezkaOutputReport? report(String secondQr) =>
        AdminRezkaOutputReport.tryFromJson({
          'cycle_id': 'cycle',
          'frames': [
            for (final index in [1, 2])
              {
                'frame_index': index,
                'batch_id': 'batch-$index',
                'qr_payload': index == 1 ? epcA : secondQr,
                'input': <String, dynamic>{},
              },
          ],
        });
    expect(report(epcA.toLowerCase()), isNull);
    expect(report(epcB)!.frameAt(1)!.qrPayload, epcB);
  });

  test('new Opening WIP accepts only its own intake and distinct QRs',
      () async {
    const roll = AdminOpeningWipBatchInput(
      quantityBasis: AdminOpeningWipQuantityBasis.measured,
      finishedGoodsMeter: 100,
      finishedGoodsKg: 10,
      bobinaKg: 1,
    );
    const input = AdminOpeningWipCreateInput(
      idempotencyKey: 'new',
      orderId: scanOrder,
      sourceApparatus: scanApparatus,
      sourceStageNodeId: 'source',
      batches: [roll, roll],
    );
    for (final scenario in ['replayed', 'duplicate', 'valid']) {
      await http.runWithClient(() async {
        final result = MobileApi.instance.adminCreateOpeningWip(input);
        if (scenario == 'valid') {
          expect((await result).batches.last.qrPayload, epcB);
        } else {
          await expectLater(
              result,
              throwsA(isA<MobileApiException>()
                  .having((e) => e.code, 'code', 'wip_identity_mismatch')));
        }
      },
          () => MockClient((_) async => http.Response(
              jsonEncode({
                'record': {
                  'intake': {
                    'intake_id': 'intake',
                    'order_id': scanOrder,
                    'idempotency_key': scenario == 'replayed' ? 'old' : 'new',
                  },
                  'batches': [
                    for (final epc in [epcA, epcB])
                      {
                        ...batch(epc, completedB),
                        'intake_id': 'intake',
                        if (scenario == 'duplicate') 'qr_payload': epcA,
                      },
                  ],
                },
              }),
              200)));
    }
  });

  test('refresh requires all supplied keys and permits single-key scans', () {
    bool matches(String id, String qr) => matchesWipIdentity(
          batchId: 'B',
          qrPayload: epcB,
          expectedBatchId: id,
          expectedQr: qr,
        );
    expect(matches('B', epcA), isFalse);
    expect(matches('A', epcB), isFalse);
    expect(matches('', ''), isFalse);
    expect(matches('B', ''), isTrue);
    expect(matches('', epcB), isTrue);
    expect(matches('B', epcB.toLowerCase()), isTrue);
  });

  for (final opening in [false, true]) {
    test('rejects a different QR during scoped lookup (opening: $opening)',
        () async {
      await http.runWithClient(() async {
        final api = MobileApi.instance;
        final result = opening
            ? api.adminLookupOpeningWip(
                apparatus: scanApparatus,
                orderId: scanOrder,
                batchId: 'batch-$epcB',
                qrPayload: epcB,
              )
            : api.adminProgressQrLookup(epcB,
                apparatus: scanApparatus, orderId: scanOrder);
        await expectLater(
            result,
            throwsA(isA<MobileApiException>()
                .having((e) => e.code, 'code', 'wip_identity_mismatch')));
      },
          () => MockClient((_) async => http.Response(
              jsonEncode({
                'validated_apparatus': scanApparatus,
                'validated_order_id': scanOrder,
                'batch': {...batch(epcB, completedB), 'qr_payload': epcA},
              }),
              200)));
    });
    for (final mismatch in ['id', 'qr', 'print']) {
      test(
          'rejects mismatched $mismatch on ${opening ? "opening" : "progress"} reprint',
          () async {
        final responseBatch = {
          ...batch(epcB, completedB),
          if (mismatch == 'id') 'batch_id': 'batch-$epcA',
          if (mismatch == 'qr') 'qr_payload': epcA,
        };
        await http.runWithClient(() async {
          final api = MobileApi.instance;
          final result = opening
              ? api.adminPrintOpeningWip(
                  batchId: 'batch-$epcB',
                  qrPayload: epcB,
                  printTransport: PrintTransport.bluetooth,
                )
              : api.adminProgressQrReprint(
                  progressBatchId: 'batch-$epcB',
                  qrPayload: epcB,
                  printTransport: PrintTransport.bluetooth,
                );
          await expectLater(
              result,
              throwsA(isA<MobileApiException>()
                  .having((e) => e.code, 'code', 'wip_identity_mismatch')));
        },
            () => MockClient((_) async => http.Response(
                jsonEncode({
                  'ok': true,
                  'batch': responseBatch,
                  'print': printJob(mismatch == 'id' ? epcB : epcA),
                }),
                200)));
        expect(captured, isEmpty);
      });
    }
  }

  for (final mixedBatch in [false, true]) {
    test('block stale WIP label even if batch list is stale ($mixedBatch)',
        () async {
      final result = await http.runWithClient(
        () => MobileApi.instance.adminApparatusQueueActionResult(
          apparatus: scanApparatus,
          orderId: scanOrder,
          action: 'complete',
          printTransport: PrintTransport.bluetooth,
        ),
        () => MockClient((_) async => http.Response(
            jsonEncode({
              'states': {scanOrder: 'completed'},
              'progress_batch': batch(epcB, completedB),
              'progress_batches': [
                {
                  ...batch(epcB, completedB),
                  if (mixedBatch) 'qr_payload': epcA,
                },
              ],
              'print': printJob(epcA),
              'prints': [printJob(epcA)],
            }),
            200)),
      );
      expect(result.progressBatch!.qrPayload, epcB);
      expect(result.printIdentityMismatch, isTrue);
      expect(result.printJobs, isEmpty);
      expect(result.printJob, isNull);
    });
  }

  test('WIP reprint uses the saved production completion date', () async {
    await http.runWithClient(() async {
      final result = await MobileApi.instance.adminProgressQrReprint(
        qrPayload: epcB,
        printTransport: PrintTransport.bluetooth,
      );
      expect(result.printJob!.completedAtUnix, completedB);
      await printBluetooth(result.printJob!);
    },
        () => MockClient((request) async {
              expect(request.url.path.endsWith('/progress-qr/reprint'), isTrue);
              return http.Response(
                  jsonEncode({
                    'ok': true,
                    'batch': batch(epcB, completedB),
                    'print': printJob(epcB),
                  }),
                  200);
            }));
    expect(captured.single['completed_at_label'], '17.10.2026 09:12');
    expect(captured.single['progress_code_x'], 84);
    expect((captured.single['progress_lines'] as List).last['text'], 'ISH KODI: WORK-42');
  });

  test('legacy WIP without a completion timestamp does not invent a date',
      () async {
    await printBluetooth(UsbRpsPrintRequest.fromPrintJson(printJob(epcA)));
    expect(captured.single, isNot(contains('completed_at_unix')));
    expect(captured.single, isNot(contains('completed_at_label')));
  });
}
