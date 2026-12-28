import 'dart:convert';

import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/session/state/app_session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    resetMobileApiTestModeData();
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'worker-token';
  });
  tearDown(() {
    AppSession.instance.token = null;
  });

  Future<Map<String, dynamic>> submit(
          {double waste = 0, bool legacy = false}) =>
      MobileApi.instance.adminBosmaAstatkaReport(
        apparatus: 'apparatus:default:bosma_8',
        orderId: 'zakaz-bosma-astatka',
        totalWaste: waste,
        finishedGoodsMeter: legacy ? 80 : null,
        finishedGoodsKg: legacy ? 12 : null,
        bobinaKg: legacy ? 1 : null,
        returnedPaintItems: const [],
        returnedPaintImageId: 'paint-image',
        description: 'Hisobot',
      );

  test(
      'bosma astatka sends only standalone report endpoint and validates response',
      () async {
    final requests = <http.Request>[];
    final report = await http.runWithClient(
        submit,
        () => MockClient((request) async {
              requests.add(request);
              return http.Response(
                  jsonEncode({
                    'ok': true,
                    'report': {'report_id': 'astatka-1'}
                  }),
                  200);
            }));
    expect(report['report_id'], 'astatka-1');
    expect(requests, hasLength(1));
    final request = requests.single;
    expect(request.method, 'POST');
    expect(request.url.path, '/v1/mobile/admin/production-maps/bosma-astatka');
    expect(request.headers['authorization'], contains('worker-token'));
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    expect(body['total_waste'], 0);
    expect(body['returned_paint_image_id'], 'paint-image');
    for (final field in [
      'finished_goods_meter',
      'finished_goods_kg',
      'bobina_kg',
      'action',
      'complete_without_output',
      'progress_batch_id',
      'produced_qty',
      'printer'
    ]) {
      expect(body.containsKey(field), isFalse, reason: field);
    }
  });

  test('Bosma closing and astatka send two independent measurements', () async {
    const split = WasteSplit(0, 2.75);
    const machine = 'apparatus:default:bosma_8';
    final writes = <String>[];
    await http.runWithClient(() async {
      await MobileApi.instance.adminBosmaAstatkaReport(
        apparatus: machine,
        orderId: 'order',
        wasteSplit: split,
        returnedPaintItems: const [],
        returnedPaintImageId: 'paint-image',
      );
      await MobileApi.instance.adminApparatusQueueActionResult(
        apparatus: machine,
        orderId: 'order',
        action: 'complete',
        completeWithoutOutput: true,
        progressBatchId: 'previous',
        wasteSplit: split,
        returnedPaintImageId: 'paint-image',
      );
    }, () => MockClient((request) async {
      writes.add(request.url.pathSegments.last);
      final body = jsonDecode(request.body) as Map;
      expect(body.containsKey('total_waste'), isFalse);
      expect(body['waste_split'], {'clean_kg': 0, 'film_kg': 2.75});
      return http.Response(
          '{"ok":true,"report":{"report_id":"new"},"states":{"order":"completed"}}',
          200);
    }));
    expect(writes, ['bosma-astatka', 'queue-action']);
  });

  test('rejects invalid or ambiguous split before sending', () async {
    for (final (split, total) in [
      (const WasteSplit(-1, 0), null),
      (const WasteSplit(0.0000001, 0), null),
      (const WasteSplit(1, double.nan), null),
      (const WasteSplit(1, 3), 4.0),
    ]) {
      await expectLater(
        MobileApi.instance.adminBosmaAstatkaReport(
          apparatus: 'apparatus:default:bosma_8',
          orderId: 'order',
          wasteSplit: split,
          totalWaste: total,
          returnedPaintItems: const [],
          returnedPaintImageId: 'paint-image',
        ),
        throwsA(isA<MobileApiException>()),
      );
    }
  });

  test('bosma astatka keeps legacy metrics compatible', () async {
    await http.runWithClient(
      () => submit(legacy: true),
      () => MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['finished_goods_meter'], 80);
        expect(body['finished_goods_kg'], 12);
        expect(body['bobina_kg'], 1);
        return http.Response(
            '{"ok":true,"report":{"report_id":"legacy-1"}}', 200);
      }),
    );
  });

  test('bosma astatka backend rejection never falls back to complete or pause',
      () async {
    final requests = <http.Request>[];
    await expectLater(
        http.runWithClient(
            submit,
            () => MockClient((request) async {
                  requests.add(request);
                  return http.Response('{"error":"order_not_started"}', 409);
                })),
        throwsA(isA<MobileApiException>()));
    expect(requests, hasLength(1));
    expect(requests.single.url.path,
        '/v1/mobile/admin/production-maps/bosma-astatka');
  });

  test('bosma astatka rejects negative waste before sending', () async {
    await expectLater(
        http.runWithClient(
            () => submit(waste: -1),
            () => MockClient((request) async {
                  fail('Invalid report must not be sent');
                })),
        throwsA(isA<MobileApiException>()));
  });
}
