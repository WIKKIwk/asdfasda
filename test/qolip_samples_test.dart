import 'dart:convert';
import 'package:accord_mobile_v2/src/app/access/route_access.dart';
import 'package:accord_mobile_v2/src/app/app_routes.dart';
import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/localization/app_localizations.dart';
import 'package:accord_mobile_v2/src/core/native_bluetooth_printer.dart'
    show SamplePaper;
import 'package:accord_mobile_v2/src/core/navigation/app_root_navigation.dart';
import 'package:accord_mobile_v2/src/core/session/session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:accord_mobile_v2/src/features/qolip/presentation/qolip_samples_screen.dart';
import 'package:accord_mobile_v2/src/features/qolip/presentation/qolip_products_screen.dart';
import 'package:accord_mobile_v2/src/features/qolip/presentation/widgets/qolip_dock.dart';
import 'package:accord_mobile_v2/src/features/shared/models/app_models.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const product = {
  'item_code': 'TM-A',
  'name': 'Bayram',
  'customer': 'Client',
  'sample_count': 0,
  'last_sample_at': 0,
  'can_create': true
};
const row = {
  ...product,
  'id': '14',
  'qr': 'QA-14',
  'warehouse': 'North',
  'actor': 'Akmal',
  'created_at': 1700000000
};

SessionProfile user(UserRole role, List<String> rights) => SessionProfile(
    role: role,
    displayName: 'Akmal',
    legalName: '',
    ref: 'm1',
    phone: '',
    avatarUrl: '',
    capabilities: rights);
http.Response reply(Object data) => http.Response(jsonEncode(data), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.token = 'm-token';
    AppSession.instance.profile = user(UserRole.qolipchi, ['qolip.manage']);
    await TestModeController.instance.setEnabled(false);
  });
  tearDown(() {
    AppSession.instance.token = null;
    AppSession.instance.profile = null;
  });

  test('samples require both the mold keeper role and permission', () {
    expect(RouteAccess.canOpen(AppRoutes.qolipSamples), isTrue);
    expect(RouteAccess.canOpen(AppRoutes.otkHome), isFalse);
    for (final profile in [
      user(UserRole.admin, ['qolip.manage']),
      user(UserRole.otk, ['otk.access']),
      user(UserRole.qolipchi, ['inventory.movement.manage'])
    ]) {
      expect(
          RouteAccess.allows(AppRoutes.qolipSamples,
              profile: profile, isLoggedIn: true),
          isFalse);
    }
  });

  test('qolipchi reprint keeps the full QR when a row number is reused',
      () async {
    const token = '23EA1782B7084B41942AD03668677177';
    const qr = 'QA-14-$token';
    final saved = {...row, 'qr': qr};
    final api = MobileApi.instance;
    await http.runWithClient(() async {
      final value = await api.lookupQolipSample(qr);
      expect(qolipSampleLabel(value, 'bt', 'label').toJson()['epc'], qr);
      await expectLater(api.lookupQolipSample('QA-14'), throwsFormatException);
      await expectLater(
          api.lookupQolipSample('QA-14-23EA1782B7084B41942AD03668677178'),
          throwsFormatException);
    }, () => MockClient((req) async => reply(saved)));
    for (final invalid in ['OTK-14-$token', 'QA-1-$token', 'QA-14-ABC']) {
      expect(() => QolipSample.fromJson({...saved, 'qr': invalid}),
          throwsFormatException);
    }
  });

  test('lookup and reprint keep the original sample and never create a new one',
      () async {
    var reads = 0;
    await http.runWithClient(() async {
      final sample = await MobileApi.instance.lookupQolipSample('QA-14');
      final label = qolipSampleLabel(sample, 'printer', 'label');
      expect(label.toJson()['epc'], 'QA-14');
      expect(label.paddonLabelLines.join(' '), contains('TM-A'));
      expect(label.paddonLabelLines.join(' '), contains('Akmal'));
      expect(reads, 1);
    },
        () => MockClient((req) async {
              expect(req.method, 'GET');
              expect(req.url.path, '/v1/mobile/qolip/samples/lookup');
              expect(req.url.queryParameters['qr'], 'QA-14');
              reads++;
              return reply(row);
            }));
    expect(() => QolipSample.fromJson({...row, 'qr': 'OTK-14'}),
        throwsFormatException);
  });

  test('wrong product history and changed session results are rejected',
      () async {
    await http.runWithClient(() async {
      await expectLater(
          MobileApi.instance.qolipSamples('other'), throwsFormatException);
      await expectLater(
          MobileApi.instance.lookupQolipSample('QA-14'), throwsStateError);
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/lookup')) {
                AppSession.instance.profile =
                    AppSession.instance.profile!.copyWith(ref: 'new');
                return reply(row);
              }
              return reply({
                'samples': [row],
                'more': false
              });
            }));
  });

  testWidgets(
      'shared product list creates without an order and reopens the same label from history',
      (tester) async {
    var writes = 0;
    var history = false;
    String? attempt;
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
          locale: const Locale('uz'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [AppRootNavigation.navigatorObserver],
          home: const QolipSamplesScreen()));
      await tester.pumpAndSettle();
      expect(find.byType(QolipDock), findsOneWidget);
      expect(find.byType(QolipProductList), findsOneWidget);
      expect(find.byType(QolipProductContainerCard), findsOneWidget);
      await tester.tap(find.text('Bayram').first);
      await tester.pumpAndSettle();
      expect(find.text('Hali andoza olinmagan'), findsOneWidget);
      await tester.tap(find.text('Andoza olish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Andoza olish').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(find.text('Andoza №14'), findsOneWidget);
      final sizes = find.byType(SegmentedButton<SamplePaper>);
      SamplePaper selected() =>
          tester.widget<SegmentedButton<SamplePaper>>(sizes).selected.single;
      expect(selected(), SamplePaper.standard);
      await tester.ensureVisible(find.text('70 × 50 mm'));
      await tester.tap(find.text('70 × 50 mm'));
      await tester.pumpAndSettle();
      expect(selected(), SamplePaper.compact);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('QA-14')));
      await tester.pumpAndSettle();
      expect(find.text('Qayta chop etish'), findsOneWidget);
      expect(selected(), SamplePaper.compact);
      expect(writes, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Andozalar'));
      await tester.pumpAndSettle();
      expect(history, isTrue);
      expect(find.textContaining('1 ta andoza'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/samples/products')) {
                history = req.url.queryParameters['with_samples'] == 'true';
                return reply({
                  'items': [
                    {...product, 'sample_count': writes}
                  ],
                  'warehouses': ['North'],
                  'more': false
                });
              }
              if (req.url.path.endsWith('/qolip/samples')) {
                if (req.method == 'POST') {
                  final body = jsonDecode(req.body) as Map;
                  expect(body, {
                    'item_code': 'TM-A',
                    'warehouse': 'North',
                    'request_id': isNotEmpty
                  });
                  expect(req.headers['authorization'], 'Bearer m-token');
                  if (attempt == null) {
                    attempt = body['request_id'] as String;
                    return http.Response('{}', 503);
                  }
                  expect(body['request_id'], attempt);
                  writes++;
                  return reply(row);
                }
                return reply({
                  'samples': [if (writes > 0) row],
                  'more': false
                });
              }
              return reply({});
            }));
  });
}
