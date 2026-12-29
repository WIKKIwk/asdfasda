import 'dart:convert';
import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/session/accounts/account_switch_runtime.dart';
import 'package:accord_mobile_v2/src/core/session/accounts/saved_account_runtime.dart';
import 'package:accord_mobile_v2/src/core/session/state/app_session.dart';
import 'package:accord_mobile_v2/src/features/shared/models/app_models.dart';
import 'package:accord_mobile_v2/src/features/shared/presentation/device_sessions_sheet.dart';
import 'package:accord_mobile_v2/src/features/shared/presentation/profile_screen.dart';
import 'package:accord_mobile_v2/src/core/security/state/security_controller.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart'
    show TextField, Icons, Size, ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'profile_credentials_test.dart' show app;

class _Secrets implements AccountSecretStore {
  final entries = <String, String>{};
  @override
  Future<void> delete(String key) async => entries.remove(key);
  @override
  Future<String?> read(String key) async => entries[key];
  @override
  Future<void> write(String key, String value) async => entries[key] = value;
}

const admin = SessionProfile(
    role: UserRole.admin,
    displayName: 'Admin',
    legalName: '',
    ref: 'admin',
    phone: '+998901112233',
    avatarUrl: '',
    capabilities: ['admin.access']);
const worker = SessionProfile(
    role: UserRole.aparatchi,
    displayName: 'Ali',
    legalName: '',
    ref: 'worker',
    phone: '+998901112234',
    avatarUrl: '');
final api = MobileApi.instance;
final runtime = SavedAccountRuntime.instance;
final active = AppSession.instance;
Map<String, dynamic> row(String id) => {
      'session_id': id,
      'device_id': 'group-001',
      'current': id == 'here',
      'name': 'Ali',
      'model': 'Galaxy A55',
      'os': 'Android 15',
      'app_version': '2.3.0',
      'ip': '192.0.2.8',
      'created_at': '2026-09-01T10:00:00Z',
      'last_active': '2026-09-01T10:10:00Z'
    };
http.Response result() => http.Response(
    jsonEncode({
      'sessions': [row('here'), row('old')],
      'current_revoked': false
    }),
    200);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'Accord',
        packageName: 'accord',
        version: '2.3.0',
        buildNumber: '10',
        buildSignature: '');
    await runtime.initialize(
        preferences: await SharedPreferences.getInstance(),
        secretStore: _Secrets(),
        baseUrl: MobileApi.baseUrl);
    active.token = 'token';
    active.profile = admin;
    await runtime.store.upsertAuthenticated(
        baseUrl: MobileApi.baseUrl,
        profile: admin,
        token: 'token',
        phone: admin.phone,
        code: 'old-code',
        makeActive: true);
  });
  tearDown(() async {
    await active.clear();
  });
  test('same installation sends its model and stable id at login', () async {
    const channel = MethodChannel('accord/session_device');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (_) async => {'model': 'Galaxy A55', 'os': 'Android 15'});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final ids = <String>{};
    await http.runWithClient(() async {
      for (var i = 0; i < 2; i++) {
        await api.authenticateAccount(phone: admin.phone, code: 'test');
      }
    },
        () => MockClient((request) async {
              final header = request.headers['x-accord-device']!;
              final d = jsonDecode(
                  utf8.decode(base64Url.decode(base64Url.normalize(header))));
              expect(d['model'], 'Galaxy A55');
              expect(d['app_version'], contains('2.3.0'));
              ids.add(d['id'] as String);
              return http.Response(
                  jsonEncode({'profile': admin.toJson(), 'token': 'test'}),
                  200);
            }));
    expect(ids.single, startsWith('device_'));
  });
  test('401 removes admin without silently logging back in', () async {
    final paths = <String>[];
    await http.runWithClient(() async {
      await expectLater(api.profile(), throwsException);
    },
        () => MockClient((r) async {
              paths.add(r.url.path);
              return http.Response('{}', 401);
            }));
    expect(paths, ['/v1/mobile/profile']);
    expect(active.token, isNull);
    expect(runtime.store.activeAccountId, isNull);
  });
  test(
      'switch to a revoked admin checks the old token and preserves the worker',
      () async {
    final id = runtime.store.activeAccountId!;
    await runtime.store.upsertAuthenticated(
        baseUrl: MobileApi.baseUrl,
        profile: worker,
        token: 'w',
        phone: worker.phone,
        code: 'worker-code',
        makeActive: true);
    active.profile = worker;
    active.token = 'w';
    final paths = <String>[];
    await http.runWithClient(() async {
      await expectLater(createRuntimeAccountSwitchController().switchTo(id),
          throwsA(anything));
    },
        () => MockClient((r) async {
              paths.add(r.url.path);
              expect(r.headers['Authorization'], 'Bearer token');
              return http.Response('{}', 401);
            }));
    expect(paths, ['/v1/mobile/me']);
    expect(active.token, 'w');
  });
  test('rejects workers and ignores old admin mutation replies after a switch',
      () async {
    active.profile = worker;
    await expectLater(api.deviceSessions(), throwsA(isA<StateError>()));
    active.profile = admin;
    await http.runWithClient(() async {
      await expectLater(
          api.deviceSessions({'action': 'revoke_all'}), throwsA(anything));
    },
        () => MockClient((r) async {
              active.token = 'replacement';
              return http.Response(
                  '{"sessions":[],"current_revoked":true}', 200);
            }));
    expect(active.token, 'replacement');
  });
  test('all sessions signs out locally and does not resend credentials',
      () async {
    await http.runWithClient(() async {
      await api.deviceSessions({'action': 'revoke_all'});
    },
        () => MockClient((r) async {
              expect(r.method, 'POST');
              expect(r.url.path, '/v1/mobile/auth/devices');
              expect(jsonDecode(r.body), {'action': 'revoke_all'});
              return http.Response(
                  '{"sessions":[],"current_revoked":true}', 200);
            }));
    expect(active.token, isNull);
    expect(runtime.store.activeAccountId, isNull);
  });
  for (final profile in [admin, worker]) {
    testWidgets('device controls in profile for ${profile.role.name}',
        (tester) async {
      active.profile = profile;
      await SecurityController.instance.load();
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(app(const ProfileScreen()));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        final button = find.byKey(const ValueKey('profile-devices'));
        if (profile.role == UserRole.admin) {
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(find.byType(DeviceSessionsSheet), findsOneWidget);
          expect(find.textContaining('192.0.2.8'), findsNWidgets(2));
        } else {
          expect(button, findsNothing);
        }
      },
          () => MockClient((r) async {
                if (r.url.path == '/v1/mobile/auth/devices') return result();
                return http.Response('{}', 404);
              }));
    });
  }

  testWidgets('one device groups both sessions and labels current session',
      (tester) async {
    final commands = <Map<String, dynamic>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(app(const DeviceSessionsSheet()));
      await tester.pumpAndSettle();
      expect(find.text('Ali'), findsOneWidget);
      expect(find.textContaining('192.0.2.8'), findsNWidgets(2));
      expect(find.textContaining('Joriy sessiya'), findsOneWidget);
      await tester.tap(find.byTooltip('Qurilma nomi'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Doston');
      await tester.tap(find.text('Saqlash'));
      await tester.pumpAndSettle();
      expect(commands.single,
          {'action': 'rename', 'device_id': 'group-001', 'name': 'Doston'});
      final end = find.text('Sessiyani uzish').last;
      await tester.ensureVisible(end);
      await tester.pumpAndSettle();
      await tester.tap(end);
      await tester.pumpAndSettle();
      expect(commands.length, 1);
      await tester.tap(find.text('Chiqish'));
      await tester.pumpAndSettle();
      expect(commands.last, {'action': 'revoke_session', 'session_id': 'old'});
    },
        () => MockClient((r) async {
              if (r.method == 'POST') {
                commands.add(jsonDecode(r.body) as Map<String, dynamic>);
              }
              return result();
            }));
  });
}
