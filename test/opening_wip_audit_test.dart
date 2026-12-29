import 'dart:convert';

import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/session/session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:accord_mobile_v2/src/features/shared/models/app_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = MobileApi.instance;
  final session = AppSession.instance;
  const path = '/v1/mobile/admin/production-maps/opening-wip';
  final batch = AdminOpeningWipBatch.fromJson({
    'order_id': 'order-1',
    'batch_id': 'roll-1',
    'qr_payload': 'QR-001',
    'wip_status': 'waiting',
  });
  const admin = SessionProfile(
      role: UserRole.admin,
      ref: 'admin',
      displayName: 'Admin',
      legalName: '',
      phone: '',
      avatarUrl: '',
      capabilities: ['admin.access']);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TestModeController.instance.setEnabled(false);
    session.profile = admin;
    session.token = 'test-bearer';
  });
  tearDown(() async {
    session.profile = null;
    session.token = null;
  });
  Future<void> cancel(
          {bool confirmed = true, String reason = '  Noto‘g‘ri vazn  '}) =>
      api.adminDeleteOpeningWipBatch(
          batch: batch, reason: reason, confirmed: confirmed);

  test('only confirmed cancellation sends identity, reason and one request ID',
      () async {
    final calls = <http.Request>[];
    await http.runWithClient(() async {
      await expectLater(
          cancel(confirmed: false), throwsA(isA<MobileApiException>()));
      await expectLater(
          cancel(reason: '   '), throwsA(isA<MobileApiException>()));
      await expectLater(
          cancel(reason: 'x' * 501), throwsA(isA<MobileApiException>()));
      expect(calls, isEmpty);
      await cancel();
    },
        () => MockClient((req) async {
              calls.add(req);
              return http.Response(
                  '{"ok":true,"batch":{"batch_id":"roll-1","wip_status":"void"}}',
                  200);
            }));
    final req = calls.single;
    expect(req.method, 'DELETE');
    expect(req.url.path, path);
    expect(req.url.queryParameters, {'batch_id': 'roll-1'});
    expect(req.headers['authorization'], 'Bearer test-bearer');
    expect(req.headers['idempotency-key'], isNotEmpty);
    expect(req.headers['x-accord-device'], isNotEmpty);
    expect(jsonDecode(utf8.decode(req.bodyBytes)), {
      'reason': 'Noto‘g‘ri vazn',
      'order_id': 'order-1',
      'qr_payload': 'QR-001',
      'confirmed': true,
      'source': 'long_press',
    });
  });
  test('a lost reply never resends DELETE or reauthenticates', () async {
    final methods = <String>[];
    await http.runWithClient(() async {
      await expectLater(cancel(), throwsA(anything));
    },
        () => MockClient((req) async {
              methods.add(req.method);
              throw http.ClientException('reply lost');
            }));
    expect(methods, ['DELETE']);
  });
  test('audit is admin only and a late response cannot cross sessions',
      () async {
    final calls = <http.Request>[];
    await http.runWithClient(() async {
      session.profile = const SessionProfile(
          role: UserRole.brigader,
          ref: 'b',
          displayName: 'B',
          legalName: '',
          phone: '',
          avatarUrl: '',
          capabilities: ['brigader.access']);
      await expectLater(api.openingWipAudit(), throwsA(anything));
      expect(calls, isEmpty);
      session.profile = admin;
      await expectLater(
          api.openingWipAudit(before: 8), throwsA(isA<MobileApiException>()));
    },
        () => MockClient((req) async {
              calls.add(req);
              session.token = 'replacement';
              return http.Response('{"records":[]}', 200);
            }));
    expect(calls.single.method, 'GET');
    expect(calls.single.url.path, '$path/audit');
    expect(calls.single.url.queryParameters, {'before': '8'});
  });
}
