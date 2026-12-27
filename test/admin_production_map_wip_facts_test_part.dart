part of 'admin_production_map_test_screen_test.dart';

void _registerAdminMapWipFactsTests() {
  for (final scenario in [
    'pending',
    'missing',
    'completed',
    'retry',
    'refresh',
    'empty',
    'active_alternative',
    'active_alternative_pending_stage',
    'producer_first',
    'producer_second',
    'producer_idle',
    'producer_both',
    'producer_completed',
    'producer_paged',
  ]) {
    testWidgets('admin order bottom sheet map uses WIP facts: $scenario',
        (tester) async {
      await TestModeController.instance.setEnabled(true);
      SequenceApparatusStore.instance.clearCache();
      addTearDown(SequenceApparatusStore.instance.clearCache);
      const orderId = 'zakaz-map-wip-facts';
      const cut5 = 'apparatus:default:asset-014';
      final producerCase = scenario.startsWith('producer_');
      final split = scenario == 'producer_both';
      final firstOnly = scenario == 'producer_first';
      final idle = scenario == 'producer_idle';
      bool fromFirst(int i) => firstOnly || (split && i < 10);
      final paged = scenario == 'producer_paged';
      final closed = scenario == 'producer_completed';
      final alternative = producerCase || scenario.startsWith('active_alternative');
      final cutState = closed ? 'completed' : 'pending';
      final missingState = scenario == 'missing' || scenario == 'empty';
      final outputConsumer = alternative ? cut5 : _rezkaId;
      final saved = await MobileApi.instance.adminSaveProductionMap(
        ProductionMapDefinition(
          id: orderId,
          orderNumber: '0063',
          title: 'Kreko kuritsa 50 gr',
          productCode: 'KREKO',
          baseLength: 1000,
          nodes: [
            const ProductionMapNode(id: 'start', kind: 'start', title: 'Start'),
            const ProductionMapNode(
                id: 'product', kind: 'task', title: 'Kreko kuritsa 50 gr'),
            const ProductionMapNode(
                id: 'print',
                kind: 'apparatus',
                title: 'Bosma',
                apparatusId: _print9Id),
            const ProductionMapNode(
                id: 'lam',
                kind: 'apparatus',
                title: 'Laminatsiya 1',
                apparatusId: _lamination1Id),
            ProductionMapNode(
                id: 'cut',
                kind: 'apparatus',
                title: 'Rezka',
                apparatusId: _rezkaId,
                alternativeGroupLabel: alternative ? 'Kesish' : '',
                alternativeGroupId: alternative ? 'cut-group' : ''),
            if (alternative)
              const ProductionMapNode(
                  id: 'cut5',
                  kind: 'apparatus',
                  title: 'Rezka 5',
                  apparatusId: cut5,
                  alternativeGroupLabel: 'Kesish',
                  alternativeGroupId: 'cut-group'),
            const ProductionMapNode(id: 'end', kind: 'end', title: 'Yakun'),
          ],
          edges: [
            const ProductionMapEdge(from: 'start', to: 'product'),
            const ProductionMapEdge(from: 'product', to: 'print'),
            const ProductionMapEdge(from: 'print', to: 'lam'),
            const ProductionMapEdge(from: 'lam', to: 'cut'),
            const ProductionMapEdge(from: 'cut', to: 'end'),
            if (alternative) const ProductionMapEdge(from: 'lam', to: 'cut5'),
            if (alternative) const ProductionMapEdge(from: 'cut5', to: 'end'),
          ],
        ),
      );
      final apparatus = await MobileApi.instance.adminApparatus(limit: 200);
      final initial = AdminProductionMapLiveSnapshot(
        maps: [saved],
        sequences: const {},
        visibleOrderIds: const {},
        queueStates: {
          _print9Id: {orderId: 'completed'},
          if (!missingState)
            _lamination1Id: {
              orderId: scenario == 'completed' ? 'completed' : 'pending',
            },
          _rezkaId: {orderId: cutState},
          if (alternative) cut5: {orderId: producerCase ? cutState : 'in_progress'},
        },
        stageStates: {
          orderId: {
            'print': 'completed',
            if (!missingState)
              'lam': scenario == 'completed' ? 'completed' : 'pending',
            'cut': cutState,
            if (producerCase) 'cut5': cutState,
            if (scenario == 'active_alternative') 'cut5': 'in_progress',
          },
        },
        queuePolicies: const {},
        orderControls: const {},
        orderStatuses: const {},
        completedOrders: const [],
        completionRequests: const [],
        completionRequestDecisions: const [],
        epoch: 'map-facts',
        revision: 1,
      );
      await _usePhoneViewport(tester);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('uz'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: ProductionOrdersScreen(
          apparatusLoader: () async => apparatus,
          queueSnapshotLoader: () async => initial,
          liveEventsLoader: _idleProductionLiveLoader(),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buyurtmalar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('opened-order-$orderId')));
      await tester.pumpAndSettle();
      await TestModeController.instance.setEnabled(false);
      var wipLoads = 0;
      var rollCount = scenario == 'empty' ? 0 : 8;
      final requests = <http.Request>[];
      await http.runWithClient(() async {
        final mapToggle = find.text('Mahsulot ishlab chiqarish xaritasi');
        await tester.ensureVisible(mapToggle);
        await tester.tap(mapToggle);
        await tester.pumpAndSettle();
        if (scenario == 'retry') {
          expect(find.text('Xarita holati va WIP ma’lumotlari yuklanmadi'),
              findsOneWidget);
          expect(find.text('Navbat kutmoqda'), findsNothing);
          await tester.tap(find.text('Qayta urinish').last);
          await tester.pumpAndSettle();
        }
        final lam = find
            .byKey(const ValueKey('production-map-apparatus-$_lamination1Id'));
        final cut = find.byKey(ValueKey(
            'production-map-apparatus-${alternative ? cut5 : _rezkaId}'));
        if (producerCase) {
          final first = find.byKey(const ValueKey('production-map-apparatus-$_rezkaId'));
          expect(cut, idle || firstOnly ? findsNothing : findsOneWidget);
          expect(first, split || firstOnly ? findsOneWidget : findsNothing);
          expect(find.text('Kesish'), split || idle ? findsOneWidget : findsNothing);
          expect(find.textContaining('/ 6 bosqich'), findsOneWidget);
          expect(find.text('Kirish WIP: 6 kutmoqda · 1 ishlatilmoqda · 1 ishlatilgan'),
              findsOneWidget);
          if (split) expect(find.text('Chiqarilgan WIP: 30 ta'), findsOneWidget);
          Future<void> checkMachine(Finder row, String id, int count) async {
            expect(find.descendant(of: row,
                matching: find.text('Chiqarilgan WIP: $count ta')), findsOneWidget);
            await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
            await tester.pumpAndSettle();
            await tester.tap(row);
            await tester.pumpAndSettle();
            expect(find.text('$count ta WIP yaratilgan'), findsOneWidget);
            expect(requests.lastWhere((r) => r.url.path.endsWith('/wip-batches'))
                .url.queryParameters['producer_apparatus'], id);
            Navigator.of(tester.element(find.byKey(
                const ValueKey('apparatus-wip-history-sheet')))).pop();
            await tester.pumpAndSettle();
          }
          if (!idle && !firstOnly) await checkMachine(cut, cut5, split ? 20 : 30);
          if (firstOnly || split) await checkMachine(first, _rezkaId, split ? 10 : 30);
          if (split) {
            await Scrollable.ensureVisible(tester.element(cut), alignment: 0.5);
            await tester.pumpAndSettle();
            await tester.longPress(cut);
            await tester.pumpAndSettle();
            expect(requests.lastWhere((r) => r.url.path.endsWith('/stage-participants'))
                .url.queryParameters, {
              'order_id': orderId, 'apparatus': cut5, 'stage_node_id': 'cut5',
            });
          }
        } else if (scenario == 'empty') {
          expect(
              find.descendant(
                  of: lam, matching: find.text('Holat tasdiqlanmagan')),
              findsOneWidget);
          expect(find.descendant(of: lam, matching: find.text('Navbat kutmoqda')),
              findsNothing);
        } else {
          expect(
              find.descendant(
                  of: lam, matching: find.text('Chiqarilgan WIP: 8 ta')),
              findsOneWidget);
          expect(
              find.descendant(
                  of: lam,
                  matching: find.text(
                      scenario == 'completed' ? 'Tugagan' : 'WIP chiqarilgan')),
              findsOneWidget);
          expect(find.descendant(of: lam, matching: find.text('Ishlayapti')),
              findsNothing);
          expect(
              find.descendant(
                  of: cut,
                  matching: find.text(
                      'Kirish WIP: 6 kutmoqda · 1 ishlatilmoqda · 1 ishlatilgan')),
              findsOneWidget);
          expect(find.text('Navbat kutmoqda'), findsNothing);
          if (alternative) {
            expect(find.descendant(of: cut, matching: find.text('Chiqarilgan WIP: 0 ta')),
                findsOneWidget);
            expect(find.descendant(of: cut, matching: find.text('Ishlayapti')),
                findsOneWidget);
            expect(find.descendant(of: cut, matching: find.text('Rezka 5')),
                findsOneWidget);
            expect(
                find.byKey(
                    const ValueKey('production-map-apparatus-$_rezkaId')),
                findsNothing);
          }
          if (scenario == 'completed') {
            await tester.ensureVisible(lam);
            await tester.tap(lam);
            await tester.pumpAndSettle();
            expect(find.text('8 ta WIP yaratilgan'), findsOneWidget);
            expect(find.text('Jami metraj: 72000 m'), findsOneWidget);
            expect(find.text('Kutmoqda: 6'), findsOneWidget);
            expect(find.text('Ish jarayonida: 1'), findsOneWidget);
            expect(find.text('Ishlatilgan: 1'), findsOneWidget);
            expect(requests.lastWhere((r) => r.url.path.endsWith('/wip-batches'))
                .url.queryParameters['producer_apparatus'], _lamination1Id);
          }
          if (scenario == 'refresh') {
            rollCount = 9;
            await tester.pump(const Duration(seconds: 15));
            await tester.pumpAndSettle();
            expect(wipLoads, 1, reason: 'the open detail waits for live revisions');
            ProductionDataRevision.notify(epoch: 'map-facts', revision: 2);
            await tester.pumpAndSettle();
            expect(find.text('Chiqarilgan WIP: 9 ta'), findsOneWidget);
            expect(wipLoads, 2);
          }
        }
        for (final request
            in requests.where((r) => r.url.path.endsWith('/wip-batches'))) {
          expect(request.url.queryParameters['order_id'], orderId);
          expect(request.url.queryParameters['status'], 'all');
          expect(request.url.queryParameters.containsKey('apparatus'), isFalse);
        }
        expect(requests.where((r) => r.url.path.endsWith('/sequence')), isEmpty,
            reason: 'the detail already carries the stage states');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
          () => MockClient((request) async {
                requests.add(request);
                if (request.url.path.endsWith('/wip-batches')) {
                  if (++wipLoads == 1 && scenario == 'retry') {
                    return http.Response('{}', 503);
                  }
                  final producer = request.url.queryParameters['producer_apparatus'];
                  final truncated = paged && producer == null;
                  final older = request.url.queryParameters.containsKey('before_batch_id');
                  return http.Response(
                      jsonEncode({
                        if (paged && producer == cut5 && !older)
                          'next_before_batch_id': 'cut-15',
                        'batches': [
                          if (producerCase && !idle && !truncated)
                            for (var i = 0; i < 30; i++)
                              if (!paged || (older ? i < 15 : i >= 15))
                                {
                                  'batch_id': 'cut-$i',
                                  'order_id': orderId,
                                  'apparatus': fromFirst(i) ? _rezkaId : cut5,
                                  'wip_status': 'waiting',
                                  'action': 'detach_roll',
                                  'produced_qty': 10,
                                  'uom': 'm',
                                  'qr_payload': 'CUT-$i',
                                  'payload_json': {
                                    'stage_node_id': fromFirst(i) ? 'cut' : 'cut5'
                                  },
                                },
                          if (scenario == 'completed')
                            for (final stage in ['other', 'void'])
                              {
                                'batch_id': 'excluded-$stage',
                                'order_id': orderId,
                                'apparatus': _lamination1Id,
                                'wip_status': stage == 'void' ? 'void' : 'waiting',
                                'produced_qty': 100,
                                'uom': 'm',
                                'payload_json': {
                                  'stage_node_id': stage == 'void' ? 'lam' : stage,
                                },
                              },
                          for (var i = 0; i < (truncated ? 500 : rollCount); i++)
                            {
                              'batch_id': 'roll-$i',
                              'order_id': orderId,
                              'apparatus': _lamination1Id,
                              'next_apparatus': outputConsumer,
                              'current_apparatus':
                                  i < 6 ? _lamination1Id : outputConsumer,
                              'action': i == 0 ? 'complete' : 'detach_roll',
                              'status': 'roll_detached',
                              'wip_status': i == 6
                                  ? 'in_use'
                                  : i == 7
                                      ? 'processed'
                                      : 'waiting',
                              'produced_qty': 9000,
                              'uom': 'm',
                              'qr_payload': 'QR-$i',
                              'payload_json': {
                                'stage_node_id': 'lam',
                                'next_stage_node_id': alternative ? 'cut5' : 'cut'
                              },
                            },
                        ]
                      }),
                      200);
                }
                if (request.url.path.endsWith('/stage-participants')) {
                  return http.Response('{"participants":[]}', 200);
                }
                if (request.url.path.endsWith('/opening-wip')) {
                  return http.Response('{"records":[]}', 200);
                }
                return http.Response('{}', 404);
              }));
    });
  }
}
