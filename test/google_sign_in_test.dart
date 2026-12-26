import 'dart:convert';

import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/localization/app_localizations.dart';
import 'package:accord_mobile_v2/src/core/network/server_endpoint_store.dart';
import 'package:accord_mobile_v2/src/core/security/google_identity.dart';
import 'package:accord_mobile_v2/src/core/session/accounts/saved_account_runtime.dart';
import 'package:accord_mobile_v2/src/core/session/session_read_scope.dart';
import 'package:accord_mobile_v2/src/core/session/state/app_session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:accord_mobile_v2/src/features/auth/presentation/login_screen.dart';
import 'package:accord_mobile_v2/src/features/shared/models/app_models.dart';
import 'package:accord_mobile_v2/src/features/shared/presentation/profile_screen.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Secrets implements AccountSecretStore {
  final Map<String, String> entries = {};
  @override
  Future<void> delete(String key) async => entries.remove(key);
  @override
  Future<String?> read(String key) async => entries[key];
  @override
  Future<void> write(String key, String value) async => entries[key] = value;
}

Widget app(Widget home) => MaterialApp(
      locale: const Locale('uz'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const worker = SessionProfile(
      role: UserRole.aparatchi,
      displayName: 'Ali',
      legalName: 'Ali',
      ref: 'worker',
      phone: '+998901112233',
      avatarUrl: '',
      capabilities: ['apparatus.queue.read']);
  final api = MobileApi.instance;
  final runtime = SavedAccountRuntime.instance;
  late _Secrets secrets;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServerEndpointStore.instance.clearOverride();
    await TestModeController.instance.setEnabled(false);
    secrets = _Secrets();
    await runtime.initialize(
        preferences: await SharedPreferences.getInstance(),
        secretStore: secrets,
        baseUrl: MobileApi.baseUrl);
    AppSession.instance.token = 'old';
    AppSession.instance.profile = worker;
  });
  tearDown(() async {
    await AppSession.instance.clear();
    await TestModeController.instance.setEnabled(false);
  });

  test(
      'Google profile read, link, replace and unlink use the current bearer and revision',
      () async {
    final bodies = <Object>[];
    await http.runWithClient(() async {
      expect((await api.googleLinkStatus()).email, isNull);
      for (final (revision, token) in [
        (null, 'signed'),
        ('first', 'new'),
        ('second', null)
      ]) {
        await api.changeGoogleLink(
            code: ' 401234 ',
            revision: revision,
            idToken: token,
            scope: currentSessionReadScope());
      }
    },
        () => MockClient((request) async {
              expect(request.url.path, '/v1/mobile/profile/google');
              expect(request.headers['authorization'], 'Bearer old');
              if (request.method == 'PUT') {
                bodies.add(jsonDecode(request.body) as Object);
              } else {
                expect(request.method, 'GET');
              }
              return http.Response('{"email":null,"revision":null}', 200);
            }));
    expect(bodies, [
      {'action': 'link', 'id_token': 'signed', 'code': '401234'},
      {
        'action': 'link',
        'id_token': 'new',
        'code': '401234',
        'revision': 'first'
      },
      {'action': 'unlink', 'code': '401234', 'revision': 'second'},
    ]);
    expect(AppSession.instance.token, 'old');
  });

  test('replacing or removing a link updates only Google session credentials',
      () async {
    for (final google in [true, false]) {
      final account = await runtime.store.upsertAuthenticated(
        baseUrl: MobileApi.baseUrl,
        profile: worker,
        token: 'old',
        phone: worker.phone,
        code: 'original',
        googleLinkId: google ? 'first' : null,
        makeActive: true,
      );
      for (final unlink in [false, true]) {
        await http.runWithClient(
          () => api.changeGoogleLink(
            code: 'confirmation',
            revision: unlink ? 'second' : 'first',
            idToken: unlink ? null : 'new',
            scope: currentSessionReadScope(),
          ),
          () => MockClient((_) async => http.Response(
              unlink
                  ? '{"email":null,"revision":null}'
                  : '{"email":"ali@example.org","revision":"second"}',
              200)),
        );
        final session = (await runtime.store.sessionFor(account.id))!;
        expect(session.googleLinkId, google && !unlink ? 'second' : null);
        expect(session.token, 'old');
        expect(session.code, google ? '' : 'original');
      }
    }
  });

  test('Google selection is detached and saves only an ERP session and link ID',
      () async {
    var calls = 0;
    await http.runWithClient(() async {
      final result = await api.authenticateGoogle('signed',
          scope: currentSessionReadScope(), choose: (profiles) async {
        expect(profiles.last.role, UserRole.aparatchi);
        return profiles.last.id;
      });
      expect(result!.profile.ref, 'worker');
      expect(result.profile.hasCapability('apparatus.queue.read'), isTrue);
      expect(AppSession.instance.token, 'old');
      final saved = await runtime.store.upsertAuthenticated(
          baseUrl: MobileApi.baseUrl,
          profile: result.profile,
          token: result.token,
          phone: result.profile.phone,
          code: 'do-not-retain',
          googleLinkId: result.googleLinkId,
          makeActive: true);
      final session = await runtime.store.sessionFor(saved.id);
      expect(session!.code, isEmpty);
      expect(session.googleLinkId, 'two');
      expect(secrets.entries.values.join(), isNot(contains('signed')));
    },
        () => MockClient((request) async {
              expect(request.method, 'POST');
              expect(request.url.path, '/v1/mobile/auth/google');
              expect(request.headers['authorization'], isNull);
              expect(jsonDecode(request.body),
                  {'id_token': 'signed', if (calls > 0) 'link_id': 'two'});
              if (calls++ == 0) {
                return http.Response(
                    '{"profiles":[{"name":"First","role":"rezka_master","link_id":"one"},{"name":"Ali","role":"aparatchi","link_id":"two"}]}',
                    200);
              }
              return http.Response(
                  jsonEncode({
                    'token': 'erp',
                    'profile': worker.toJson(),
                    'google_link_id': 'two',
                    'capabilities': ['apparatus.queue.read']
                  }),
                  200);
            }));
    expect(calls, 2);
  });

  test(
      'unknown Google identity never creates an account or replaces the active session',
      () async {
    await http.runWithClient(() async {
      await expectLater(
          api.authenticateGoogle('signed', scope: currentSessionReadScope()),
          throwsA(isA<MobileApiException>()
              .having((e) => e.code, 'reason', 'google_not_linked')));
    },
        () => MockClient((request) async =>
            http.Response('{"error":"google_not_linked"}', 403)));
    expect(AppSession.instance.token, 'old');
    expect(runtime.store.accountsForEndpoint(MobileApi.baseUrl), isEmpty);
  });

  test('account change and test mode cancel Google writes before sending',
      () async {
    final scope = currentSessionReadScope();
    AppSession.instance.profile = worker.copyWith(ref: 'other');
    await http.runWithClient(() async {
      await expectLater(
          api.changeGoogleLink(
              code: '40123', revision: null, idToken: 'signed', scope: scope),
          throwsA(isA<MobileApiException>()));
      await TestModeController.instance.setEnabled(true);
      await expectLater(
          api.authenticateGoogle('signed', scope: currentSessionReadScope()),
          throwsA(isA<MobileApiException>()));
    }, () => MockClient((request) async => fail('unexpected write')));
  });

  test(
      'profile selection cannot redirect a pending Google login after an identity change',
      () async {
    var calls = 0;
    await http.runWithClient(() async {
      await expectLater(
          api.authenticateGoogle('signed', scope: currentSessionReadScope(),
              choose: (items) async {
            AppSession.instance.profile = worker.copyWith(ref: 'other');
            return items.first.id;
          }),
          throwsA(isA<MobileApiException>()));
    },
        () => MockClient((request) async {
              calls++;
              return http.Response(
                  '{"profiles":[{"name":"A","role":"aparatchi","link_id":"a"},{"name":"B","role":"aparatchi","link_id":"b"}]}',
                  200);
            }));
    expect(calls, 1);
  });

  testWidgets(
      'phone and code fields remain available with and without Google configuration',
      (tester) async {
    await tester.pumpWidget(app(const LoginScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Google orqali kirish'),
        GoogleIdentity.enabled ? findsOneWidget : findsNothing);
  });

  testWidgets('profile settings only load the Google link when configured',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await http.runWithClient(() async {
      await tester.pumpWidget(app(const ProfileScreen()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Google hisobi'),
          GoogleIdentity.enabled ? findsOneWidget : findsNothing);
      if (GoogleIdentity.enabled) {
        expect(find.text('ali@example.org'), findsOneWidget);
        await tester.ensureVisible(find.text('Uzish'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Uzish'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Joriy kirish kodi'), findsOneWidget);
        await tester.tap(find.text('Yopish'));
        await tester.pumpAndSettle();
      }
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/mobile/profile/google') {
                expect(request.method, 'GET');
                return http.Response(
                    '{"email":"ali@example.org","revision":"first"}', 200);
              }
              return http.Response('{}', 404);
            }));
  });
}
