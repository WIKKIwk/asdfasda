import 'dart:convert';

import 'package:accord_mobile_v2/src/app/access/route_access.dart';
import 'package:accord_mobile_v2/src/app/app_routes.dart';
import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/localization/app_localizations.dart';
import 'package:accord_mobile_v2/src/core/native_bluetooth_printer.dart';
import 'package:accord_mobile_v2/src/core/navigation/app_root_navigation.dart';
import 'package:accord_mobile_v2/src/core/widgets/forms/app_search_field.dart';
import 'package:accord_mobile_v2/src/core/widgets/lists/history_event_row.dart';
import 'package:accord_mobile_v2/src/core/widgets/navigation/app_navigation_bar.dart';
import 'package:accord_mobile_v2/src/core/widgets/navigation/surface_tab_bar.dart';
import 'package:accord_mobile_v2/src/features/shared/presentation/profile_screen.dart';
import 'package:accord_mobile_v2/src/core/print_service.dart';
import 'package:accord_mobile_v2/src/core/print_transport.dart';
import 'package:accord_mobile_v2/src/core/session/session.dart';
import 'package:flutter/services.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:accord_mobile_v2/src/features/otk/logic/otk_sample_stages.dart';
import 'package:accord_mobile_v2/src/features/otk/presentation/otk_history.dart';
import 'package:accord_mobile_v2/src/features/otk/presentation/otk_screen.dart';
import 'package:accord_mobile_v2/src/features/production/models/production_map_models.dart';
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

const machine = 'apparatus:default:asset-005';
const order = {
  'id': 'zakaz-42',
  'order_number': '0042',
  'title': 'Paket',
  'customer_name': 'Accord',
  'product_code': 'p',
  'nodes': [
    {'id': 'start', 'kind': 'start', 'title': 'Start'},
    {
      'id': 'p1',
      'kind': 'apparatus',
      'title': 'Bosma',
      'apparatus_id': machine
    },
    {'id': 'end', 'kind': 'end', 'title': 'Paket'},
  ],
  'edges': [
    {'from': 'start', 'to': 'p1'},
    {'from': 'p1', 'to': 'end'}
  ],
};
const sample = {
  'id': '7',
  'qr': 'OTK-7',
  'title': 'Paket',
  'order_id': 'zakaz-42',
  'order_number': '0042',
  'stage_node_id': 'p1',
  'stage': 'Bosma',
  'apparatus': machine,
  'apparatus_name': 'Bosma 8',
  'actor': 'Zebo',
  'created_at': 1700000000,
  'source': {'worker': 'Ali'}
};
SessionProfile profile(UserRole role, List<String> rights) => SessionProfile(
    role: role,
    displayName: 'Zebo',
    legalName: '',
    ref: 'otk_1',
    phone: '',
    avatarUrl: '',
    capabilities: rights);
http.Response response(Object data) => http.Response(jsonEncode(data), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppSession.instance.token = 'otk-token';
    AppSession.instance.profile = profile(UserRole.otk, ['otk.access']);
    await TestModeController.instance.setEnabled(false);
  });
  tearDown(() {
    AppSession.instance.token = null;
    AppSession.instance.profile = null;
  });
  test('OTK account has a dedicated home and no operational routes', () {
    expect(AppSession.instance.homeRoute, AppRoutes.otkHome);
    expect(RouteAccess.canOpen(AppRoutes.otkHome), isTrue);
    expect(RouteAccess.canOpen(AppRoutes.apparatusQueue), isFalse);
    expect(RouteAccess.canOpen(AppRoutes.adminProductionMapOrders), isFalse);
    expect(RouteAccess.canOpen(AppRoutes.profile), isTrue);
    expect(RouteAccess.canOpen(AppRoutes.chat), isFalse);
    for (final p in [
      profile(UserRole.otk, []),
      profile(UserRole.admin, ['otk.access']),
      profile(UserRole.aparatchi, ['otk.access'])
    ]) {
      expect(
          RouteAccess.allows(AppRoutes.otkHome, profile: p, isLoggedIn: true),
          isFalse);
    }
    expect(employeeCodePrefix(UserRole.otk), '89');
    expect(
        AdminUserListEntry.fromJson({
          'principal_role': 'otk',
          'source': 'otk',
          'id': 'otk_1',
          'name': 'Zebo',
          'phone': ''
        }).kind,
        AdminUserKind.otk);
  });

  test('OTK reprint keeps the full QR when a row number is reused', () async {
    const token = '23EA1782B7084B41942AD03668677177';
    const qr = 'OTK-7-$token';
    final saved = {...sample, 'qr': qr};
    final api = MobileApi.instance;
    await http.runWithClient(() async {
      final value = (await api.otkLookup(qr)).sample!;
      expect(otkLabel(value, 'bt', 'label').toJson()['epc'], qr);
      await expectLater(api.otkLookup('OTK-7'), throwsFormatException);
      await expectLater(api.otkLookup('OTK-7-23EA1782B7084B41942AD03668677178'),
          throwsFormatException);
    }, () => MockClient((req) async => response({'sample': saved})));
    for (final invalid in ['QA-7-$token', 'OTK-1-$token', 'OTK-7-ABC']) {
      expect(() => OtkSample.fromJson({...saved, 'qr': invalid}),
          throwsFormatException);
    }
  });

  test(
      'sample QR identifies the sample, WIP QR binds the exact source, reprinting preserves both',
      () async {
    final api = MobileApi.instance;
    final requestId = newOtkRequestId();
    await http.runWithClient(() async {
      final lookup = await api.otkLookup('WIP-X');
      final saved = await api.createOtkSample(
          requestId: requestId,
          orderId: lookup.order!.map.id,
          stageId: lookup.stageId,
          apparatus: lookup.apparatus,
          rollQr: 'WIP-X');
      final reread = (await api.otkLookup(saved.qr)).sample!;
      expect(reread.rollQr, 'WIP-X');
      expect(reread.orderId, lookup.order!.map.id);
      final label = otkLabel(reread, 'bt', 'label');
      expect(label.toJson()['epc'], 'OTK-7');
      expect(label.paddonLabelLines.join(' '), contains('0042'));
      expect(label.paddonLabelLines.join(' '), contains('Bosma 8'));
      expect(label.paddonLabelLines.join(' '), contains('Zebo'));
    },
        () => MockClient((req) async {
              expect(req.headers['Authorization'], 'Bearer otk-token');
              final row = {...sample, 'roll_qr': 'WIP-X'};
              if (req.method == 'POST') {
                expect(req.url.path, '/v1/mobile/otk/samples');
                expect(jsonDecode(req.body), {
                  'order_id': 'zakaz-42',
                  'stage_node_id': 'p1',
                  'apparatus': machine,
                  'roll_qr': 'WIP-X',
                  'request_id': requestId
                });
                return response(row);
              }
              expect(req.url.path, '/v1/mobile/otk/lookup');
              return req.url.queryParameters['qr'] == 'OTK-7'
                  ? response({'sample': row})
                  : response({'order': order, 'source': sample});
            }));
  });

  test('OTK sample pages use order offsets and reject invalid groups',
      () async {
    final api = MobileApi.instance;
    await http.runWithClient(() async {
      final page = await api.otkOrders(withSamples: true, offset: 50);
      expect(page.sampleCounts, {'zakaz-42': 99});
      expect(page.orders.single.map.id, 'zakaz-42');
      await expectLater(
          api.otkOrders(withSamples: true), throwsFormatException);
    },
        () => MockClient((req) async {
              expect(req.method, 'GET');
              expect(req.url.path, '/v1/mobile/otk/orders');
              expect(req.url.queryParameters['with_samples'], 'true');
              final nextPage = req.url.queryParameters['offset'] == '50';
              return response({
                'orders': [
                  {...order, 'sample_count': nextPage ? 99 : 0}
                ],
                'machines': <String, String>{}
              });
            }));
  });

  test('reject wrong order history and account changes before write', () async {
    await http.runWithClient(() async {
      await expectLater(MobileApi.instance.otkSamples(orderId: 'zakaz-99'),
          throwsFormatException);
      final write = MobileApi.instance.createOtkSample(
          requestId: newOtkRequestId(),
          orderId: 'zakaz-42',
          stageId: 'p1',
          apparatus: machine);
      AppSession.instance.profile = profile(UserRole.admin, ['admin.access']);
      await expectLater(write, throwsStateError);
    },
        () => MockClient((req) async {
              expect(req.method, 'GET');
              return response({
                'samples': [sample]
              });
            }));
  });

  test('Bluetooth label sends a sample QR and the original order details',
      () async {
    const channel = MethodChannel('accord/bluetooth_printer');
    const printer = BluetoothPrinterProfile(name: 'XP-P323B', address: 'test');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {'ok': true};
    });
    final result = await PrintService.printRps(
      otkLabel(OtkSample.fromJson(sample), printer.printer, printer.printMode),
      bluetoothPrinter: printer,
      transport: PrintTransport.bluetooth,
      bluetoothQrCode: true,
    );
    expect(result.ok, isTrue);
    final payload = calls.single.arguments as Map;
    expect(calls.single.method, 'printLabel');
    expect(payload['epc'], 'OTK-7');
    expect(payload.containsKey('material_data_matrix'), isFalse);
    expect((payload['paddon_label_lines'] as List).join(' '), contains('0042'));
  });

  Future<void> openOtk(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('uz'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: [AppRootNavigation.navigatorObserver],
        initialRoute: AppRoutes.otkHome,
        routes: {
          AppRoutes.otkHome: (_) => const OtkScreen(),
          AppRoutes.profile: (_) => const ProfileScreen(),
        }));
    await tester.pumpAndSettle();
  }

  testWidgets('OTK app bar search, machine filter, tabs, card gaps and dock',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final queries = <Map<String, String>>[];
    await http.runWithClient(() async {
      await openOtk(tester);
      final search = find.descendant(
          of: find.byType(AppBar), matching: find.byType(AppSearchField));
      expect(search, findsOneWidget);
      expect(find.byType(SurfaceTabBar), findsOneWidget);
      expect(find.byTooltip('QR skaner'), findsOneWidget);
      final dock = find.byType(AppNavigationBar);
      expect(
          tester
              .widget<AppNavigationBar>(dock)
              .destinations
              .map((d) => d.label),
          ['OTK', 'Profil']);
      expect(tester.widget<AppNavigationBar>(dock).selectedIndex, 0);

      void checkGaps(Finder first, Finder second) {
        final panel = tester.getRect(find.byType(SurfaceTabBar));
        expect(panel.left, 6);
        expect(390 - panel.right, 6);
        final card = tester.getRect(first);
        expect(card.left - panel.left, 2);
        expect(panel.right - card.right, 2);
        expect(tester.getRect(second).top - card.bottom, 2);
      }

      checkGaps(find.byKey(const ValueKey('opened-order-zakaz-42')),
          find.byKey(const ValueKey('opened-order-zakaz-43')));
      await tester.tap(find.text('Uskuna: Barchasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bosma 8'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'Paket');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pumpAndSettle();
      expect(queries.last['q'], 'Paket');
      expect(queries.last['apparatus'], machine);
      await tester.tap(find.text('Andozalar'));
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(queries.last['with_samples'], 'true');
      expect(tester.widget<AppSearchField>(search).controller.text, isEmpty);
      expect(find.byType(HistoryEventRow), findsNothing);
      final group = find.byKey(const ValueKey('opened-order-zakaz-42'));
      expect(group, findsOneWidget);
      expect(find.text('Accord · 2 ta andoza'), findsOneWidget);
      checkGaps(group, find.byKey(const ValueKey('opened-order-zakaz-43')));
      await tester.tap(find.text('Uskuna: Barchasi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bosma 8'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), '0042');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pumpAndSettle();
      expect(queries.last, containsPair('with_samples', 'true'));
      expect(queries.last['q'], '0042');
      expect(queries.last['apparatus'], machine);
      expect(find.byKey(const ValueKey('opened-order-zakaz-43')), findsNothing);
      await tester.tap(group);
      await tester.pumpAndSettle();
      expect(find.text('Andoza olish'), findsNothing);
      expect(tester.widget<AppNavigationBar>(dock).selectedIndex, 0);
      final samples = find.byType(HistoryEventRow);
      expect(samples, findsNWidgets(2));
      expect(find.text('1. Bosma · 2 ta andoza'), findsOneWidget);
      expect(find.text('Bosma 8'), findsNWidgets(2));
      expect(find.textContaining('OTK-7'), findsOneWidget);
      expect(find.textContaining('OTK-6'), findsOneWidget);
      await tester.tap(samples.first);
      await tester.pumpAndSettle();
      expect(find.text('Andoza №7'), findsOneWidget);
      expect(find.text('Qayta chop etish'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: dock, matching: find.text('OTK')));
      await tester.pumpAndSettle();
      expect(tester.widget<AppSearchField>(search).controller.text, '0042');
      await tester.drag(find.byType(TabBarView), const Offset(330, 0));
      await tester.pumpAndSettle();
      expect(tester.widget<AppSearchField>(search).controller.text, 'Paket');
      expect(find.text('Uskuna: Bosma 8'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pumpAndSettle();
      expect(queries.last['q'] ?? '', isEmpty);
      expect(queries.last['apparatus'], machine);
      await tester
          .tap(find.descendant(of: dock, matching: find.text('Profil')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(tester.widget<AppNavigationBar>(dock).selectedIndex, 1);
      await tester.tap(find.descendant(of: dock, matching: find.text('OTK')));
      await tester.pumpAndSettle();
      expect(find.text('Uskuna: Bosma 8'), findsOneWidget);
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/orders')) {
                queries.add(req.url.queryParameters);
                if (queries.last['with_samples'] == 'true') {
                  return response({
                    'orders': [
                      {...order, 'sample_count': 2},
                      if (queries.last['q'] == '')
                        {
                          ...order,
                          'id': 'zakaz-43',
                          'order_number': '0043',
                          'sample_count': 1
                        },
                    ],
                    'machines': {machine: 'Bosma 8'}
                  });
                }
                return response({
                  'orders': [
                    order,
                    {...order, 'id': 'zakaz-43', 'order_number': '0043'}
                  ],
                  'machines': {machine: 'Bosma 8'}
                });
              }
              expect(req.url.queryParameters['order_id'], 'zakaz-42');
              return response({
                'samples': [
                  sample,
                  {...sample, 'id': '6', 'qr': 'OTK-6'}
                ]
              });
            }));
  });

  test('OTK keeps archived samples separate after a machine is replaced', () {
    final map = ProductionMapDefinition.fromJson(order);
    final saved = OtkSample.fromJson({
      ...sample,
      'id': '6',
      'qr': 'OTK-6',
      'apparatus': 'apparatus:default:asset-009',
    });
    final stages = otkSampleStages(map, [saved, OtkSample.fromJson(sample)]);
    expect(stages.map((s) => s.samples.single.qr), ['OTK-7', 'OTK-6']);
  });

  testWidgets(
      'OTK follows map stages, groups alternatives across pages and keeps repeated visits separate',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const lam1 = 'apparatus:default:asset-006';
    const lam2 = 'apparatus:default:asset-007';
    Map<String, dynamic> node(String id, String apparatus,
            [String group = '']) =>
        {
          'id': id,
          'kind': 'apparatus',
          'apparatus_id': apparatus,
          'alternative_group_id': group,
          'title': id
        };
    final map = ProductionMapDefinition.fromJson({
      ...order,
      'nodes': [
        {'id': 'start', 'kind': 'start'},
        node('again', lam1),
        node('lam1', lam1, 'pair'),
        node('lam2', lam2, 'pair'),
        node('p1', machine),
        node('empty', machine),
      ],
      'edges': [
        {'from': 'start', 'to': 'p1'},
        for (final id in ['lam1', 'lam2']) ...[
          {'from': 'p1', 'to': id},
          {'from': id, 'to': 'again'},
        ],
        {'from': 'again', 'to': 'empty'},
      ],
    });
    Map<String, dynamic> row(int id, String stage, String apparatus) => {
          ...sample,
          'id': '$id',
          'qr': 'OTK-$id',
          'stage_node_id': stage,
          'apparatus': apparatus,
          'operation': 'laminate',
          'apparatus_name':
              apparatus == lam1 ? 'Laminatsiya 1' : 'Laminatsiya 2',
        };
    await http.runWithClient(() async {
      await openOtk(tester);
      showOtkHistory(tester.element(find.byType(OtkScreen)), map.id,
          map: map, canPrint: true);
      await tester.pumpAndSettle();
      final titles = tester
          .widgetList<HistoryEventRow>(find.byType(HistoryEventRow))
          .map((w) => w.title);
      expect(titles, [
        'Bosma 8',
        'Laminatsiya 1',
        'Laminatsiya 1',
        'Laminatsiya 2',
        'Laminatsiya 1'
      ]);
      expect(find.text('1. Bosma aparat · 1 ta andoza'), findsOneWidget);
      final pair = find.text('2. Laminatsiya · 3 ta andoza');
      expect(pair, findsOneWidget);
      expect(find.text('3. Laminatsiya · 1 ta andoza'), findsOneWidget);
      await tester.tap(pair);
      await tester.pumpAndSettle();
      expect(find.byType(HistoryEventRow), findsNWidgets(2));
      expect(find.textContaining('OTK-11'), findsOneWidget);
      await tester.tap(pair);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Laminatsiya 2'));
      await tester.pumpAndSettle();
      expect(find.text('Andoza №10'), findsOneWidget);
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/orders')) {
                return response({
                  'orders': [order],
                  'machines': {machine: 'Bosma 8'}
                });
              }
              expect(req.url.queryParameters['order_id'], map.id);
              if (req.url.queryParameters['before'] == '0') {
                return response({
                  'samples': [row(11, 'again', lam1), row(10, 'lam2', lam2)],
                  'more': true
                });
              }
              expect(req.url.queryParameters['before'], '10');
              return response({
                'samples': [
                  row(9, 'lam1', lam1),
                  row(8, 'lam1', lam1),
                  {...sample, 'operation': 'print'}
                ]
              });
            }));
  });

  testWidgets(
      'OTK stage picker has a transparent background and hides repeated names',
      (tester) async {
    await http.runWithClient(() async {
      await openOtk(tester);
      await tester.tap(find.byKey(const ValueKey('opened-order-zakaz-42')));
      await tester.pumpAndSettle();
      final dock = find.byType(AppNavigationBar);
      expect(tester.widget<AppNavigationBar>(dock).selectedIndex, 0);
      await tester
          .tap(find.descendant(of: dock, matching: find.text('Profil')));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bosqichni tanlang'));
      await tester.pumpAndSettle();
      final title = find.text('1. Bosma');
      final route =
          ModalRoute.of(tester.element(title)) as ModalBottomSheetRoute;
      expect(route.backgroundColor, Colors.transparent);
      expect(route.barrierColor, Colors.black.withValues(alpha: 0.32));
      expect(find.text('Bosma'), findsNothing);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
      expect(find.text('Bosma'), findsNothing);
      await tester.tap(find.text('Andoza olish'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Paket\n1. Bosma'), findsOneWidget);
      expect(find.textContaining('1. Bosma ·'), findsNothing);
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/orders')) {
                return response({
                  'orders': [order],
                  'machines': {machine: 'Bosma'}
                });
              }
              return response({'samples': []});
            }));
  });

  testWidgets(
      'order list → stage → sample QR → order history, retry uses same id',
      (tester) async {
    final writes = <String>[];
    await http.runWithClient(() async {
      await openOtk(tester);
      await tester.tap(find.byKey(const ValueKey('opened-order-zakaz-42')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bosqichni tanlang'));
      await tester.pumpAndSettle();
      expect(find.text('Bosma 8'), findsOneWidget);
      await tester.tap(find.text('1. Bosma').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Andoza olish'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Andoza olish').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Qayta urinish'));
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(writes.first, writes.last);
      expect(find.text('Andoza №7'), findsOneWidget);
      expect(find.text('Chop etish'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final rows = find.byType(HistoryEventRow);
      expect(rows, findsNWidgets(2));
      final first = tester.widget<HistoryEventRow>(rows.first);
      expect(first.title, 'Bosma 8');
      expect(first.subtitle, startsWith('OTK-7 · Zebo · '));
      expect(first.timeLabel, matches(RegExp(r'^\d{2}:\d{2}$')));
      final card = tester.getRect(rows.first);
      final screen = tester.getRect(find.byType(Scaffold).last);
      expect(card.left - screen.left, 6 + 2);
      expect(screen.right - card.right, 6 + 2);
      expect(tester.getRect(rows.last).top - card.bottom, 2);
      await tester.tap(rows.last);
      await tester.pumpAndSettle();
      expect(find.text('Andoza №6'), findsOneWidget);
      expect(find.text('Qayta chop etish'), findsOneWidget);
    },
        () => MockClient((req) async {
              if (req.url.path.endsWith('/orders')) {
                return response({
                  'orders': [order],
                  'machines': {machine: 'Bosma 8'}
                });
              }
              if (req.method == 'POST') {
                final body = jsonDecode(req.body);
                expect(body['stage_node_id'], 'p1');
                writes.add(body['request_id'] as String);
                if (writes.length == 1) return http.Response('{}', 503);
                return response(sample);
              }
              expect(req.url.queryParameters['order_id'], 'zakaz-42');
              return response({
                'samples': [
                  if (writes.length == 2) ...[
                    sample,
                    {...sample, 'id': '6', 'qr': 'OTK-6'}
                  ]
                ]
              });
            }));
  });
}
