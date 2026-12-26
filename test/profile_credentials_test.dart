import 'dart:convert';

import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/localization/app_localizations.dart';
import 'package:accord_mobile_v2/src/core/network/server_endpoint_store.dart';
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

  Future<String> seed({bool google = false}) async {
    final account = await runtime.store.upsertAuthenticated(
      baseUrl: MobileApi.baseUrl,
      profile: worker,
      token: 'old',
      phone: worker.phone,
      code: '401234',
      googleLinkId: google ? 'link' : null,
      makeActive: true,
    );
    return account.id;
  }

  http.Response success(
          {String ref = 'worker', String phone = '+998901112235'}) =>
      http.Response(
          jsonEncode({
            'token': 'new',
            'profile': {...worker.toJson(), 'phone': phone, 'ref': ref},
            'capabilities': worker.capabilities,
          }),
          200);

  test('a formatted phone accepted by profile settings also works on login',
      () async {
    await http.runWithClient(() async {
      final result = await api.authenticateAccount(
          phone: '+998 (90) 111-22-35', code: '40123456');
      expect(result.profile.ref, worker.ref);
    },
        () => MockClient((request) async {
              expect(jsonDecode(request.body),
                  {'phone': '+998901112235', 'code': '40123456'});
              return success();
            }));
  });

  testWidgets('login conceals personal codes and only reveals them on request',
      (tester) async {
    await tester.pumpWidget(app(const LoginScreen()));
    await tester.pump(const Duration(seconds: 1));
    final code = find.byType(TextField).at(1);
    expect(tester.widget<TextField>(code).obscureText, isTrue);
    await tester.enterText(code, '93123456');
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<TextField>(code).keyboardType, TextInputType.number);
    final toggle = find.byKey(const ValueKey('login-code-visibility'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<TextField>(code).obscureText, isFalse);
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<TextField>(code).obscureText, isTrue);
  });

  test('a reassigned phone cannot change the account during automatic login',
      () async {
    final id = await seed();
    var reads = 0;
    await http.runWithClient(() async {
      await expectLater(api.profile(), throwsException);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/mobile/auth/login') {
                return success(ref: 'different', phone: worker.phone);
              }
              reads++;
              return http.Response('{}', 401);
            }));
    expect(reads, 1);
    expect(runtime.store.accounts.single.id, id);
    expect(runtime.store.activeAccountId, isNull);
    expect(AppSession.instance.token, isNull);
  });

  test('a late 401 cannot replace a freshly edited login', () async {
    final id = await seed();
    var logins = 0;
    await http.runWithClient(() async {
      await expectLater(api.profile(), throwsException);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/mobile/auth/login') {
                logins++;
                return http.Response('{}', 401);
              }
              if (request.method == 'PUT') return success();
              await api.changeCredentials(
                  scope: currentSessionReadScope(),
                  code: '401234',
                  phone: '901112235');
              return http.Response('{}', 401);
            }));
    expect(logins, 0);
    expect(runtime.store.activeAccountId, id);
    expect(AppSession.instance.token, 'new');
    expect(AppSession.instance.profile!.phone, '+998901112235');
  });

  test('a delayed automatic login does not overwrite a replacement session',
      () async {
    final id = await seed();
    await http.runWithClient(() async {
      await expectLater(api.profile(), throwsException);
    },
        () => MockClient((request) async {
              if (request.url.path == '/v1/mobile/auth/login') {
                AppSession.instance.token = 'replacement';
                return success(phone: worker.phone);
              }
              return http.Response('{}', 401);
            }));
    expect(AppSession.instance.token, 'replacement');
    expect((await runtime.store.sessionFor(id))!.token, 'old');
  });

  final profileRequests = {
    'profile': () => api.profile(),
    'nickname': () => api.updateNickname('Ali'),
    'avatar': () => api.uploadAvatar(bytes: [1], filename: 'avatar.jpg'),
  };
  for (final request in profileRequests.entries) {
    test('a late ${request.key} response cannot restore the old phone',
        () async {
      final id = await seed();
      await http.runWithClient(() async {
        final current = await request.value();
        expect(current.phone, '+998901112235');
        expect((await runtime.store.sessionFor(id))!.account.profile.phone,
            current.phone);
        expect(AppSession.instance.profile!.phone, current.phone);
      },
          () => MockClient((call) async {
                if (call.url.path == '/v1/mobile/profile/credentials') {
                  return success();
                }
                await api.changeCredentials(
                    scope: currentSessionReadScope(),
                    code: '401234',
                    phone: '901112235');
                return http.Response(jsonEncode(worker.toJson()), 200);
              }));
    });
  }

  test('a profile response for another employee cannot replace the login',
      () async {
    final id = await seed();
    await http.runWithClient(() async {
      await expectLater(
          api.updateNickname('Ali'),
          throwsA(isA<MobileApiException>()
              .having((e) => e.code, 'code', 'session_scope_changed')));
    },
        () => MockClient((_) async => http.Response(
            jsonEncode({...worker.toJson(), 'ref': 'other'}), 200)));
    expect(AppSession.instance.profile!.ref, worker.ref);
    expect(
        (await runtime.store.sessionFor(id))!.account.profile.ref, worker.ref);
  });

  test('change updates the same saved account, session, phone and code',
      () async {
    final id = await seed();
    await http.runWithClient(
        () => api.changeCredentials(
              scope: currentSessionReadScope(),
              code: '401234',
              phone: '901112235',
              newCode: '40123456',
            ),
        () => MockClient((r) async {
              expect(r.method, 'PUT');
              expect(r.url.path, '/v1/mobile/profile/credentials');
              expect(r.headers['authorization'], 'Bearer old');
              expect(jsonDecode(r.body), {
                'code': '401234',
                'phone': '+998901112235',
                'new_code': '40123456'
              });
              return success();
            }));
    expect(runtime.store.accounts, hasLength(1));
    expect(runtime.store.activeAccountId, id);
    final saved = (await runtime.store.sessionFor(id))!;
    expect(saved.code, '40123456');
    expect(saved.phone, '+998901112235');
    expect(saved.account.profile.phone, saved.phone);
    expect(saved.token, 'new');
    expect(AppSession.instance.profile!.ref, worker.ref);
    expect(AppSession.instance.profile!.phone, saved.phone);
    expect(AppSession.instance.profile!.capabilities, worker.capabilities);
  });

  test(
      'phone change retains Google session without storing the confirmation code',
      () async {
    final id = await seed(google: true);
    await http.runWithClient(
        () => api.changeCredentials(
              scope: currentSessionReadScope(),
              code: '401234',
              phone: '901112235',
            ),
        () => MockClient((r) async {
              expect(jsonDecode(r.body),
                  {'code': '401234', 'phone': '+998901112235'});
              return success();
            }));
    final saved = (await runtime.store.sessionFor(id))!;
    expect(saved.googleLinkId, 'link');
    expect(saved.code, isEmpty);
    expect(saved.phone, '+998901112235');
  });

  test(
      'denial, timeout and wrong identity never overwrite active credentials or retry',
      () async {
    final id = await seed();
    for (final outcome in ['wrong', 'duplicate', 'lost', 'other', 'switched']) {
      var requests = 0;
      await http.runWithClient(() async {
        await expectLater(
            api.changeCredentials(
                scope: currentSessionReadScope(),
                code: '401234',
                phone: '901112235'),
            throwsA(isA<MobileApiException>()));
      },
          () => MockClient((r) async {
                requests++;
                if (outcome == 'wrong') {
                  return http.Response('{"error":"current_code_invalid"}', 403);
                }
                if (outcome == 'duplicate') {
                  return http.Response('{"error":"phone_in_use"}', 409);
                }
                if (outcome == 'lost') throw http.ClientException('closed');
                if (outcome == 'switched') AppSession.instance.token = 'other';
                return success(ref: outcome == 'other' ? 'other' : 'worker');
              }));
      expect(requests, 1);
      expect((await runtime.store.sessionFor(id))!.code, '401234');
      expect(
          AppSession.instance.token, outcome == 'switched' ? 'other' : 'old');
    }
  });

  test('stale profile, test mode and invalid fields never send a write',
      () async {
    await seed();
    var requests = 0;
    await http.runWithClient(() async {
      final scope = currentSessionReadScope();
      for (final phone in ['++123456789', '123', 'abc', '901112233']) {
        await expectLater(
            api.changeCredentials(scope: scope, code: '401234', phone: phone),
            throwsA(isA<MobileApiException>()));
      }
      await TestModeController.instance.setEnabled(true);
      await expectLater(
          api.changeCredentials(
              scope: scope, code: '401234', phone: '901112235'),
          throwsA(isA<MobileApiException>()));
      await TestModeController.instance.setEnabled(false);
      AppSession.instance.profile = worker.copyWith(ref: 'different');
      await expectLater(
          api.changeCredentials(
              scope: scope, code: '401234', phone: '901112235'),
          throwsA(isA<MobileApiException>()));
    },
        () => MockClient((_) async {
              requests++;
              return success();
            }));
    expect(requests, 0);
  });

  testWidgets('worker can edit the password alone and confirmation must match',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final id = await seed();
    var writes = 0;
    await http.runWithClient(() async {
      await tester.pumpWidget(app(const ProfileScreen()));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      final row = find.text('Telefon va parol');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      Future<void> enter(String name, String value) async {
        final field = find.byKey(ValueKey('credentials-$name'));
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      await enter('current', '401234');
      await enter('new', '123456');
      await enter('confirm', '123457');
      await tester.tap(find.byKey(const ValueKey('credentials-save')));
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(find.text('Parollar mos kelmadi.'), findsOneWidget);
      await enter('confirm', '123456');
      await tester.tap(find.byKey(const ValueKey('credentials-save')));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect((await runtime.store.sessionFor(id))!.code, '40123456');
      expect(find.byType(AlertDialog), findsNothing);
    },
        () => MockClient((r) async {
              if (r.url.path != '/v1/mobile/profile/credentials') {
                return http.Response('{}', 404);
              }
              writes++;
              expect(jsonDecode(r.body),
                  {'code': '401234', 'new_code': '40123456'});
              return success(phone: worker.phone);
            }));
  });
}
