part of 'admin_production_map_test_screen_test.dart';

void _registerWorkerCompletedWipTests() {
  const orderId = 'zakaz-worker-completed-wip';
  const workerRef = 'worker-completed-wip';
  final l10n = AppLocalizations(const Locale('uz'));

  for (final station in [_print8Id, _lamination1Id, _rezkaId]) {
    testWidgets(
        'completed history shows newest first with chronological numbers on $station',
        (tester) async {
      final fixture = _ReactivationFixture(station);
      final requests = <http.Request>[];
      Map<String, dynamic>? output;
      int finishedAt(int hour, int minute) =>
          DateTime.utc(2026, 12, 15, hour - 5, minute).millisecondsSinceEpoch ~/
          1000;
      await http.runWithClient(() async {
        await fixture.open(tester,
            progressDriverUrlPicker: (_) async => 'http://printer.test');
        await tester.tap(find
            .ancestor(
              of: find.textContaining('Reactivation order'),
              matching: find.byType(InkWell),
            )
            .first);
        await _pumpCompletedWorkFrames(tester);

        expect(find.text('3 ta WIP yaratilgan'), findsOneWidget);
        final historyScrollable = find.descendant(
          of: find.byKey(const ValueKey('worker-wip-history-sheet')),
          matching: find.byType(Scrollable),
        );
        const quantities = ['121 m', '999 m', '5 m'];
        final cardPositions = <double>[];
        for (var index = 0; index < quantities.length; index++) {
          final quantity = find.text(quantities[index]);
          final card = find.byKey(ValueKey('worker-wip-item-$index'));
          await tester.scrollUntilVisible(card, 150,
              scrollable: historyScrollable);
          expect(find.descendant(of: card, matching: quantity), findsOneWidget);
          expect(find.descendant(of: card, matching: find.text('${index + 1}')),
              findsOneWidget);
        }
        for (var index = 2; index >= 0; index--) {
          final card = find.byKey(ValueKey('worker-wip-item-$index'));
          await tester.scrollUntilVisible(card, index == 2 ? -150 : 150,
              scrollable: historyScrollable);
          final scrollable = tester.state<ScrollableState>(historyScrollable);
          cardPositions.add(tester.getTopLeft(card).dy + scrollable.position.pixels);
        }
        expect(cardPositions[0], lessThan(cardPositions[1]));
        expect(cardPositions[1], lessThan(cardPositions[2]));
        expect(find.text('Rulonni yechish'), findsNothing);
        expect(find.text('Tugatish'), findsNothing);
        expect(find.text('Boshlash'), findsNothing);
        expect(find.text('Davom ettirish'), findsNothing);
        expect(
            find.byKey(
                const ValueKey('production-order-pause-complete-visible')),
            findsNothing);
        expect(requests.every((request) => request.method == 'GET'), isTrue);

        // A short tap keeps details/reprint separate from reactivation actions.
        await tester.tap(find.byKey(const ValueKey('worker-wip-item-2')));
        await _pumpCompletedWorkFrames(tester);
        expect(find.text('Qayta chop etish'), findsOneWidget);
        expect(find.byKey(const ValueKey('worker-reactivate-completed-work')),
            findsNothing);
        expect(requests.every((request) => request.method == 'GET'), isTrue);
        await tester.tap(find.text('Qayta chop etish'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        final writes = requests.where((request) => request.method != 'GET');
        expect(writes, hasLength(1));
        expect(find.text('WIP QR qayta chop etildi'), findsOneWidget);
        final reprint = writes.single;
        expect(reprint.url.path.endsWith('/progress-qr/reprint'), isTrue);
        final body = jsonDecode(reprint.body) as Map;
        expect(body['progress_batch_id'], _ReactivationFixture.batchId);
        expect(body['qr_payload'], output!['qr_payload']);
        expect(body['print_count'], 1);
        expect(fixture.writes, isEmpty);
        expect(tester.takeException(), isNull);
        dismissTopNotice();
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpCompletedWorkFrames(tester);
      },
          () => MockClient((request) async {
                requests.add(request);
                if (request.url.path.endsWith('/progress-qr/reprint')) {
                  return http.Response(
                      jsonEncode({'ok': true, 'batch': output}), 200);
                }
                final response = await fixture.respond(request);
                if (!request.url.path.endsWith('/wip-batches')) return response;
                expect(request.url.queryParameters['order_id'],
                    _ReactivationFixture.orderId);
                expect(request.url.queryParameters['status'], 'all');
                expect(
                    request.url.queryParameters['producer_apparatus'], station);
                expect(request.url.queryParameters.containsKey('own_worker'),
                    isFalse);
                output = ((jsonDecode(response.body) as Map)['batches'] as List)
                    .single
                    .cast<String, dynamic>();
                // Its location has changed; the output must remain in producer history.
                output!['current_apparatus'] = _lamination2Id;
                output!['wip_status'] = 'processed';
                output!['produced_qty'] = 5;
                output!['started_at_unix'] = finishedAt(12, 23);
                output!['completed_at_unix'] = finishedAt(13, 24);
                final batches = <Map<String, dynamic>>[
                  output!,
                  {
                    ...output!,
                    'batch_id': 'other-worker',
                    'worker_ref': 'another-worker',
                    'produced_qty': 999,
                    'started_at_unix': finishedAt(11, 17),
                    'completed_at_unix': finishedAt(12, 23),
                  },
                  {
                    ...output!,
                    'batch_id': 'earlier-output',
                    'produced_qty': 121,
                    'started_at_unix': finishedAt(10, 21),
                    'completed_at_unix': finishedAt(11, 17),
                    'qr_payload': '400000000000000000000002',
                  },
                  {
                    ...output!,
                    'batch_id': 'other-stage',
                    'apparatus': _lamination2Id,
                    'produced_qty': 999,
                  },
                  {
                    ...output!,
                    'batch_id': 'other-order',
                    'order_id': 'another-order',
                    'produced_qty': 999,
                  },
                ];
                final currentApparatus =
                    request.url.queryParameters['apparatus'] ?? '';
                return http.Response(
                    jsonEncode({
                      // Match PostgreSQL: `apparatus` filters the current
                      // location, even when status=all includes processed WIP.
                      'batches': batches
                          .where((batch) =>
                              batch['order_id'] ==
                                  request.url.queryParameters['order_id'] &&
                              (currentApparatus.isEmpty ||
                                  batch['current_apparatus'] ==
                                      currentApparatus))
                          .toList(),
                    }),
                    200);
              }));
    });
  }

  testWidgets(
      'completed WIP reprint stops after account changes in printer picker',
      (tester) async {
    final fixture = _ReactivationFixture(_lamination1Id);
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      await fixture.open(tester, progressDriverUrlPicker: (_) async {
        AppSession.instance.profile = const SessionProfile(
          role: UserRole.aparatchi,
          displayName: 'Other worker',
          legalName: '',
          ref: 'another-worker',
          phone: '',
          avatarUrl: '',
          capabilities: ['apparatus.queue.read', 'apparatus.queue.manage'],
          assignedApparatus: [_lamination1Id],
        );
        return 'http://printer.test';
      });
      await tester.tap(find
          .ancestor(
            of: find.textContaining('Reactivation order'),
            matching: find.byType(InkWell),
          )
          .first);
      await _pumpCompletedWorkFrames(tester);
      await tester.tap(find.byKey(const ValueKey('worker-wip-item-0')));
      await _pumpCompletedWorkFrames(tester);
      await tester.tap(find.text('Qayta chop etish'));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(requests.every((request) => request.method == 'GET'), isTrue);
      expect(find.text('WIP QR qayta chop etildi'), findsNothing);
      expect(tester.takeException(), isNull);
    },
        () => MockClient((request) async {
              requests.add(request);
              return fixture.respond(request);
            }));
  });

  Future<void> openCompletedTab(WidgetTester tester,
      {bool bothApparatus = false}) async {
    await TestModeController.instance.setEnabled(true);
    await MobileApi.instance.adminSaveProductionMap(_twoStageProductionOrderMap(
      id: orderId,
      title: 'Worker completed WIP',
      productCode: 'COMPLETED-WIP',
      product: 'completed WIP product',
      firstApparatusId: _print7Id,
      secondApparatusId: _lamination1Id,
    ).copyWith(orderNumber: '0004'));
    for (final apparatus in [_print7Id, _lamination1Id]) {
      await MobileApi.instance.adminSaveProductionMapSequence(
        apparatus: apparatus,
        orderIds: const [orderId],
      );
    }
    if (bothApparatus) {
      AppSession.instance.profile = const SessionProfile(
        role: UserRole.aparatchi,
        displayName: 'Worker',
        legalName: '',
        ref: workerRef,
        phone: '',
        avatarUrl: '',
        capabilities: ['apparatus.queue.read', 'apparatus.queue.manage'],
        assignedApparatus: [_print7Id, _lamination1Id],
      );
    }
    await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _print7Id,
      orderId: orderId,
      action: 'start',
    );
    final firstInput =
        (await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _print7Id,
      orderId: orderId,
      action: 'detach_roll',
      producedQty: 12,
      uom: 'm',
    ))
            .progressBatch!;
    await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _print7Id,
      orderId: orderId,
      action: 'resume',
    );
    await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _print7Id,
      orderId: orderId,
      action: 'complete',
      producedQty: 15,
      grossQty: 9,
      uom: 'm',
    );
    AppSession.instance.profile = SessionProfile(
      role: UserRole.aparatchi,
      displayName: 'Worker',
      legalName: '',
      ref: workerRef,
      phone: '',
      avatarUrl: '',
      capabilities: ['apparatus.queue.read', 'apparatus.queue.manage'],
      assignedApparatus: [if (bothApparatus) _print7Id, _lamination1Id],
    );
    await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _lamination1Id,
      orderId: orderId,
      action: 'start',
      qrPayload: firstInput.qrPayload,
    );
    await MobileApi.instance.adminApparatusQueueActionResult(
      apparatus: _lamination1Id,
      orderId: orderId,
      action: 'complete',
      producedQty: 12,
      grossQty: 8,
      finishedGoodsMeter: 12,
      finishedGoodsKg: 8,
      totalWaste: 1,
      laminationFilmLeftoverRolls: 1,
      uom: 'm',
    );
    // The worker finished a batch, but another upstream roll is still waiting.
    final completed =
        await MobileApi.instance.adminCompletedProductionMapOrders();
    expect(completed, hasLength(bothApparatus ? 2 : 1));
    expect(completed.every((entry) => entry.orderId == orderId), isTrue);
    expect(
        completed
            .firstWhere((entry) => entry.apparatus == _lamination1Id)
            .status,
        'in_progress');

    await _usePhoneViewport(tester);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('uz'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: ProductionOrdersScreen(
        readOnly: true,
        workerMode: true,
        liveEventsLoader: _idleProductionLiveLoader(),
      ),
    ));
    await _pumpCompletedWorkFrames(tester);
    await tester.ensureVisible(find.text('Tugallangan'));
    await tester.tap(find.text('Tugallangan'));
    await _pumpCompletedWorkFrames(tester);
    expect(find.text('Tugallanmoqda'), findsOneWidget);
    // Exercise the real HTTP loader, not the authorization-free TestMode API.
    await TestModeController.instance.setEnabled(false);
  }

  for (final scenario in ['success', 'empty', 'retry', 'qr-search']) {
    testWidgets(
        'worker completed WIP loads exact order and producer without admin access: $scenario',
        (tester) async {
      if (scenario == 'qr-search') {
        final scannerPlatform = MobileScannerPlatform.instance;
        MobileScannerPlatform.instance = _WorkerWipQrScannerPlatform();
        addTearDown(() {
          MobileScannerPlatform.instance = scannerPlatform;
        });
      }
      final requests = <http.Request>[];
      var historyAttempts = 0;
      await http.runWithClient(() async {
        await openCompletedTab(tester);
        await tester.tap(find
            .ancestor(
              of: find.textContaining('Worker completed WIP'),
              matching: find.byType(InkWell),
            )
            .first);
        await _pumpCompletedWorkFrames(tester);

        final error =
            find.text(l10n.productionText('worker.wip.history.error'));
        final empty =
            find.text(l10n.productionText('worker.wip.history.empty'));
        if (scenario == 'retry') {
          expect(error, findsOneWidget);
          expect(empty, findsNothing);
          await tester.tap(find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Qayta urinish'),
          ));
          await _pumpCompletedWorkFrames(tester);
        }
        expect(error, findsNothing);
        final searchButton = find.byKey(const ValueKey('worker-wip-search-qr'));
        expect(searchButton, findsOneWidget);
        if (scenario == 'empty') {
          expect(empty, findsOneWidget);
          expect(tester.widget<FilledButton>(searchButton).onPressed, isNull);
        } else {
          expect(empty, findsNothing);
          expect(
              find.text('${scenario == 'qr-search' ? 2 : 1} ta WIP yaratilgan'),
              findsOneWidget);
          expect(find.text('12 m'), findsOneWidget);
          expect(find.text('999 m'), findsNothing);
          expect(find.text('Qayta chop etish'), findsNothing);
          if (scenario == 'qr-search') {
            Future<void> scan(String qr) async {
              await tester.tap(searchButton);
              await _pumpCompletedWorkFrames(tester);
              expect(find.byType(RawMaterialScanDialog), findsOneWidget);
              final scanner =
                  tester.widget<MobileScanner>(find.byType(MobileScanner));
              scanner.onDetect!(BarcodeCapture(
                barcodes: [Barcode(rawValue: qr, format: BarcodeFormat.qrCode)],
              ));
              await _pumpCompletedWorkFrames(tester);
              expect(find.byType(RawMaterialScanDialog), findsNothing);
            }

            expect(find.text('34 m'), findsOneWidget);
            await scan('https://accord.test/wip?qr=40000000000000000000000a');
            expect(find.text('34 m'), findsOneWidget);
            expect(find.text('12 m'), findsNothing);
            expect(find.byKey(const ValueKey('worker-wip-item-0')),
                findsOneWidget);
            await tester.tap(find.byKey(const ValueKey('worker-wip-show-all')));
            await _pumpCompletedWorkFrames(tester);
            expect(find.text('12 m'), findsOneWidget);
            expect(find.text('34 m'), findsOneWidget);

            // A QR for another order must never escape this sheet's scope.
            await scan('400000000000000000000003');
            expect(
                find.text(
                    l10n.productionText('worker.wip.history.qr_not_found')),
                findsOneWidget);
            expect(find.text('12 m'), findsOneWidget);
            expect(find.text('34 m'), findsOneWidget);
            expect(find.byKey(const ValueKey('worker-wip-show-all')),
                findsNothing);

            await tester.tap(searchButton);
            await _pumpCompletedWorkFrames(tester);
            Navigator.of(tester.element(find.byType(RawMaterialScanDialog)))
                .pop();
            await _pumpCompletedWorkFrames(tester);
            expect(find.text('12 m'), findsOneWidget);
            expect(find.text('34 m'), findsOneWidget);
            expect(
                tester.widget<FilledButton>(searchButton).onPressed, isNotNull);
          }
          final outputQuantity = find.text('12 m');
          await tester.ensureVisible(outputQuantity);
          await tester.tap(outputQuantity);
          await _pumpCompletedWorkFrames(tester);
          expect(
              find.byKey(
                  const ValueKey('worker-wip-history-reprint-output-$orderId')),
              findsOneWidget);
          expect(
              find.descendant(
                  of: find.byType(BottomSheet).last,
                  matching: find.text('WIP ID')),
              findsNothing);
        }
        expect(historyAttempts, scenario == 'retry' ? 2 : 1);
        expect(
          requests.where((r) => r.url.path.endsWith('/wip-batches')),
          hasLength(historyAttempts),
        );
        expect(
          requests.where((r) =>
              r.url.path.endsWith('/opening-wip') ||
              r.url.path.endsWith('/progress-qr/history')),
          isEmpty,
        );
        expect(requests.every((r) => r.method == 'GET'), isTrue);
        expect(
            requests.every((r) => r.headers['authorization'] == 'Bearer token'),
            isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
          () => MockClient((request) async {
                requests.add(request);
                if (!request.url.path.endsWith('/wip-batches')) {
                  // Assigned apparatus history uses the exact order and producer.
                  return http.Response('{"error":"forbidden"}', 403);
                }
                expect(request.url.queryParameters['order_id'], orderId);
                expect(request.url.queryParameters['producer_apparatus'],
                    _lamination1Id);
                expect(request.url.queryParameters.containsKey('own_worker'),
                    isFalse);
                expect(request.url.queryParameters.containsKey('apparatus'),
                    isFalse);
                historyAttempts++;
                if (scenario == 'retry' && historyAttempts == 1) {
                  return http.Response('{"error":"store_failed"}', 503);
                }
                return http.Response(
                    jsonEncode({
                      'batches': [
                        if (scenario != 'empty')
                          for (final id in [orderId, 'zakaz-another-order'])
                            {
                              'batch_id': 'output-$id',
                              'order_id': id,
                              'apparatus': _lamination1Id,
                              'current_apparatus': _lamination1Id,
                              'worker_ref': workerRef,
                              'action': 'complete',
                              'status': 'completed',
                              'wip_status': 'waiting',
                              'produced_qty': id == orderId ? 12 : 999,
                              'uom': 'm',
                              'completed_at_unix': 100,
                              'qr_payload': id == orderId
                                  ? '400000000000000000000001'
                                  : '400000000000000000000003',
                            },
                        if (scenario == 'qr-search')
                          {
                            'batch_id': 'second-output-$orderId',
                            'order_id': orderId,
                            'apparatus': _lamination1Id,
                            'current_apparatus': _lamination1Id,
                            'worker_ref': workerRef,
                            'action': 'complete',
                            'status': 'completed',
                            'wip_status': 'waiting',
                            'produced_qty': 34,
                            'uom': 'm',
                            'completed_at_unix': 90,
                            'qr_payload': '40000000000000000000000A',
                          },
                      ],
                    }),
                    200);
              }));
    });
  }

  testWidgets(
      'completed history keeps both producing apparatuses for one order',
      (tester) async {
    final producers = <String>[];
    await http.runWithClient(() async {
      await openCompletedTab(tester, bothApparatus: true);
      for (final apparatus in [_print7Id, _lamination1Id]) {
        final row = find.byKey(ValueKey((
          'worker-completed-order',
          orderId,
          apparatus,
        )));
        expect(row, findsOneWidget);
        expect(
            find.descendant(
                of: row, matching: find.textContaining('Worker completed WIP')),
            findsOneWidget);
        // The display also identifies which apparatus this history belongs to.
        expect(
            find.descendant(
                of: row,
                matching: find.textContaining(
                    apparatus == _print7Id ? '7 ta' : 'Laminatsiya')),
            findsWidgets);
        await tester.tap(row);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('1 ta WIP yaratilgan'), findsOneWidget);
        Navigator.of(tester.element(
                find.byKey(const ValueKey('apparatus-wip-history-sheet'))))
            .pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(producers, [_print7Id, _lamination1Id]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    },
        () => MockClient((request) async {
              expect(request.url.path.endsWith('/wip-batches'), isTrue);
              final producer =
                  request.url.queryParameters['producer_apparatus']!;
              producers.add(producer);
              return http.Response(
                  jsonEncode({
                    'batches': [
                      {
                        'batch_id': 'output-$producer',
                        'order_id': orderId,
                        'apparatus': producer,
                        'current_apparatus': _lamination1Id,
                        'worker_ref': workerRef,
                        'action': 'complete',
                        'status': 'completed',
                        'wip_status': 'waiting',
                        'produced_qty': 12,
                        'uom': 'm',
                        'completed_at_unix': 100,
                        'qr_payload': '400000000000000000000001',
                      }
                    ]
                  }),
                  200);
            }));
  });

  test('producer history follows server cursor beyond 500 own WIPs', () async {
    await TestModeController.instance.setEnabled(false);
    final pages = <String>[];
    await http.runWithClient(() async {
      final batches = await MobileApi.instance.adminWipBatches(
        status: 'all',
        orderId: orderId,
        producerApparatus: _lamination1Id,
        ownWorkerOnly: true,
        limit: 500,
      );
      expect(batches, hasLength(505));
      expect(batches.last.batchId, 'output-0000');
      expect(pages, ['', 'output-0005']);
    },
        () => MockClient((request) async {
              final cursor =
                  request.url.queryParameters['before_batch_id'] ?? '';
              pages.add(cursor);
              expect(request.url.queryParameters['producer_apparatus'],
                  _lamination1Id);
              expect(request.url.queryParameters['own_worker'], 'true');
              return http.Response(
                  jsonEncode({
                    'batches': [
                      for (var i = cursor.isEmpty ? 504 : 4;
                          i >= (cursor.isEmpty ? 5 : 0);
                          i--)
                        {
                          'batch_id': 'output-${i.toString().padLeft(4, '0')}',
                          'apparatus': _lamination1Id,
                          'order_id': orderId,
                          'worker_ref': workerRef,
                          'produced_qty': 1,
                          'uom': 'm',
                        }
                    ],
                    'next_before_batch_id':
                        cursor.isEmpty ? 'output-0005' : null,
                  }),
                  200);
            }));
  });

  test('producer history stops pagination when the account changes', () async {
    await TestModeController.instance.setEnabled(false);
    var requests = 0;
    await http.runWithClient(() async {
      await expectLater(
        MobileApi.instance.adminWipBatches(
          status: 'all',
          orderId: orderId,
          producerApparatus: _lamination1Id,
          ownWorkerOnly: true,
        ),
        throwsA(isA<MobileApiException>()
            .having((error) => error.code, 'code', 'session_scope_changed')),
      );
      expect(requests, 1);
    },
        () => MockClient((request) async {
              requests++;
              AppSession.instance.profile = const SessionProfile(
                role: UserRole.aparatchi,
                displayName: 'Another worker',
                legalName: '',
                ref: 'another-worker',
                phone: '',
                avatarUrl: '',
                capabilities: ['apparatus.queue.read'],
                assignedApparatus: [_lamination1Id],
              );
              return http.Response(
                  jsonEncode({
                    'batches': [],
                    'next_before_batch_id': 'older-output',
                  }),
                  200);
            }));
  });

  testWidgets(
      'completed history QR search reaches an older free WIP on next page',
      (tester) async {
    final platform = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = _WorkerWipQrScannerPlatform();
    addTearDown(() => MobileScannerPlatform.instance = platform);
    final cursors = <String>[];
    await http.runWithClient(() async {
      await openCompletedTab(tester);
      await tester.tap(find.byKey(const ValueKey((
        'worker-completed-order',
        orderId,
        _lamination1Id,
      ))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('2 ta WIP yaratilgan'), findsOneWidget);
      expect(find.text('Jami brutto: 31 kg'), findsOneWidget);
      expect(find.text('Jami netto: 29 kg'), findsOneWidget);
      expect(find.text('Jami metraj: 18 m'), findsOneWidget);
      expect(find.byKey(const ValueKey('worker-wip-group-paged-input')),
          findsOneWidget);
      expect(find.text('7 METR'), findsNothing);
      expect(find.textContaining('Farq '), findsNothing);
      await tester.tap(find.byKey(const ValueKey('worker-wip-search-qr')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));
      scanner.onDetect!(const BarcodeCapture(barcodes: [
        Barcode(
            rawValue: '400000000000000000000002', format: BarcodeFormat.qrCode),
      ]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('7 METR'), findsOneWidget);
      expect(find.text('12 m'), findsNothing);
      expect(find.text('Jami brutto: 31 kg'), findsOneWidget);
      expect(find.text('Jami netto: 29 kg'), findsOneWidget);
      expect(find.text('Jami metraj: 18 m'), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('worker-wip-item-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('worker-reactivate-completed-work')),
          findsOneWidget);
      expect(cursors, ['', 'newer-output']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    },
        () => MockClient((request) async {
              if (request.url.path.endsWith('/reactivation/preview')) {
                expect(request.url.queryParameters['batch_id'], 'older-output');
                return http.Response(
                    jsonEncode({
                      'available': true,
                      'target': {
                        'apparatus': _lamination1Id,
                        'order_id': orderId,
                        'batch_id': 'older-output',
                        'session_id': 'finished',
                        'stage_node_id': 'second-apparatus',
                        'token': 'fingerprint',
                      }
                    }),
                    200);
              }
              expect(request.method, 'GET');
              expect(request.url.path.endsWith('/wip-batches'), isTrue);
              final cursor =
                  request.url.queryParameters['before_batch_id'] ?? '';
              cursors.add(cursor);
              return http.Response(
                  jsonEncode({
                    'batches': [
                      {
                        'batch_id':
                            cursor.isEmpty ? 'newer-output' : 'older-output',
                        'order_id': orderId,
                        'apparatus': _lamination1Id,
                        'current_apparatus': _lamination1Id,
                        'worker_ref': workerRef,
                        'parent_batch_id': 'paged-input',
                        'action': 'complete',
                        'status': 'completed',
                        'wip_status': 'waiting',
                        'produced_qty': cursor.isEmpty ? 12 : 7,
                        'uom': cursor.isEmpty ? 'm' : 'METR',
                        if (cursor.isEmpty) 'finished_goods_meter': 11,
                        'finished_goods_kg': cursor.isEmpty ? 14 : 16,
                        'bobina_kg': cursor.isEmpty ? 1.5 : 0.5,
                        if (cursor.isEmpty) 'payload_json': {'gross_qty': 15},
                        'completed_at_unix': cursor.isEmpty ? 100 : 90,
                        'qr_payload': cursor.isEmpty
                            ? '400000000000000000000001'
                            : '400000000000000000000002',
                      }
                    ],
                    'next_before_batch_id':
                        cursor.isEmpty ? 'newer-output' : null,
                  }),
                  200);
            }));
  });

  for (final (station, role) in [
    (_print8Id, UserRole.aparatchi),
    (_lamination1Id, UserRole.aparatchi),
    (_rezkaId, UserRole.aparatchi),
    (_rezkaId, UserRole.rezkaMaster),
  ]) {
    testWidgets('completed WIP groups follow actual inputs and splices on $station for $role',
        (tester) async {
      final fixture = _ReactivationFixture(station, viewerRole: role);
      await http.runWithClient(() async {
        await fixture.open(tester);
        await tester.tap(find.ancestor(
          of: find.textContaining('Reactivation order'),
          matching: find.byType(InkWell),
        ).first);
        await _pumpCompletedWorkFrames(tester);
        expect(find.text('4 ta WIP yaratilgan'), findsOneWidget);
        Future<void> checkSingleWorker(String scope) async {
          final filter = find.byKey(ValueKey('wip-worker-$scope'));
          expect(filter, findsOneWidget);
          await tester.ensureVisible(filter);
          await tester.tap(filter);
          await _pumpCompletedWorkFrames(tester);
          for (final (id, label) in [
            ('all', 'Barchasi'),
            ('otabek', 'Raimjonov Otabek'),
          ]) {
            expect(
              find.descendant(
                of: find.byKey(ValueKey('wip-worker-$scope-$id')),
                matching: find.text(label),
              ),
              findsOneWidget,
            );
          }
          await tester.tap(filter);
          await _pumpCompletedWorkFrames(tester);
        }

        await checkSingleWorker('all');
        expect(find.text('Jami netto: 40 kg'), findsOneWidget);
        expect(find.textContaining('3 ta kirim rulon'), findsOneWidget);
        final group = find.byKey(const ValueKey('worker-wip-group-A'));
        expect(group, findsOneWidget);
        expect(find.byKey(const ValueKey('worker-wip-group-progress-batch:1234567890123:cut:complete')),
            findsOneWidget);
        expect(find.textContaining('…67890123'), findsOneWidget);
        expect(find.byKey(const ValueKey('worker-wip-group-B')), findsNothing);
        expect(find.textContaining('Farq 20 kg'), findsOneWidget);
        Finder item(int index) => find.byKey(ValueKey('worker-wip-item-$index'));
        expect(item(2), findsNothing);
        await tester.ensureVisible(group);
        await tester.tap(group);
        await _pumpCompletedWorkFrames(tester);
        expect(item(2), findsOneWidget);
        expect(item(3), findsNothing);
        expect(find.textContaining('400118F2738602CD3643EACA'), findsNothing);
        expect(find.textContaining('…3643EACA'), findsOneWidget);
        expect(find.textContaining('Laminatsiya 2'), findsNothing);
        expect(find.textContaining('apparatus:default:asset-008'), findsNothing);
        expect(find.descendant(of: item(2), matching: find.text('Hozirgi joyi')),
            findsOneWidget);
        expect(find.descendant(of: item(2), matching: find.textContaining('apparatus:')),
            findsNothing);
        if (station == _rezkaId) {
          expect(find.descendant(of: item(2), matching: find.text('Rezka chiqim')),
              findsOneWidget);
        } else {
          expect(find.descendant(of: item(2), matching: find.text('Ombor 2')),
              findsOneWidget);
        }
        await checkSingleWorker('A');
        await tester.ensureVisible(item(2));
        await tester.tap(item(2));
        await _pumpCompletedWorkFrames(tester);
        expect(find.byKey(const ValueKey('worker-wip-history-preview-roll-2')),
            findsOneWidget);
        expect(fixture.writes, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await _pumpCompletedWorkFrames(tester);
      }, () => MockClient((request) async {
        final response = await fixture.respond(request);
        if (!request.url.path.endsWith('/wip-batches')) return response;
        final output = (jsonDecode(response.body)['batches'] as List).single as Map;
        Map roll(int i, String parent, Map<String, int> weights) => {
          ...output,
          'batch_id': 'roll-$i',
          'worker_ref': 'otabek',
          'worker_display_name': 'Raimjonov Otabek',
          'current_location': station == _rezkaId ? '$station chiqim' : 'Ombor 2',
          'qr_payload': '40000000000000000000000$i',
          'parent_batch_id': parent,
          'completed_at_unix': 100 + i,
          'started_at_unix': 90 + i,
          'finished_goods_kg': 11,
          'bobina_kg': 1,
          'payload_json': {
            'history_input_net_kg': weights,
            if (i != 3)
              'source_input_links': [
                for (final id in weights.keys)
                  {
                    'input_batch_id': id,
                    'input_qr_payload': id == 'A' ? '400118F2738602CD3643EACA' : 'QR-$id',
                    'source_apparatus': 'apparatus:default:asset-008',
                  },
              ],
          },
        };
        return http.Response(jsonEncode({'batches': [
          roll(3, 'progress-batch:1234567890123:cut:complete',
              {'progress-batch:1234567890123:cut:complete': 10}),
          roll(2, 'B', {'B': 20}),
          roll(1, 'B', {'A': 30, 'B': 20}),
          roll(0, 'A', {'A': 30}),
        ]}), 200);
      }));
    });
  }

  testWidgets('completed WIP worker filters scope groups, totals and QR search',
      (tester) async {
    final platform = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = _WorkerWipQrScannerPlatform();
    addTearDown(() => MobileScannerPlatform.instance = platform);
    var reads = 0;
    await http.runWithClient(() async {
      await openCompletedTab(tester);
      await tester.tap(find.byKey(const ValueKey((
        'worker-completed-order', orderId, _lamination1Id,
      ))));
      await _pumpCompletedWorkFrames(tester);

      Finder key(String text) => find.byKey(ValueKey(text));
      Future<void> tap(String text) async {
        await tester.ensureVisible(key(text));
        await tester.tap(key(text));
        await _pumpCompletedWorkFrames(tester);
      }

      const top = 'wip-worker-all';
      const local = 'wip-worker-A';
      expect(key(top), findsOneWidget);
      expect(find.text('4 ta WIP yaratilgan'), findsOneWidget);
      await tap('worker-wip-group-C');
      expect(key('wip-worker-C'), findsOneWidget);
      await tap('worker-wip-group-C');
      await tap('worker-wip-group-A');
      await tap(local);
      expect(find.text('Umar'), findsWidgets);
      await tap('$local-u');
      expect(key('worker-wip-item-3'), findsOneWidget);
      expect(key('worker-wip-item-1'), findsNothing);
      await tap('worker-wip-group-A');
      await tester.ensureVisible(key(top));
      await _pumpCompletedWorkFrames(tester);
      expect(find.text('3 ta WIP yaratilgan'), findsOneWidget);
      expect(find.text('Jami netto: 30 kg'), findsOneWidget);
      expect(key('worker-wip-group-C'), findsOneWidget);
      expect(find.textContaining('Farq 20 kg'), findsNothing);
      await tap(top);
      await tap('$top-l');
      expect(find.text('1 ta WIP yaratilgan'), findsOneWidget);
      expect(find.text('Jami brutto: 11 kg'), findsOneWidget);
      expect(find.text('Jami netto: 10 kg'), findsOneWidget);
      expect(find.text('Jami metraj: 101 m'), findsOneWidget);
      expect(key('worker-wip-group-C'), findsNothing);
      await tap('worker-wip-group-A');
      expect(key('worker-wip-item-1'), findsOneWidget);
      expect(find.textContaining('Farq '), findsNothing);
      await tap('worker-wip-search-qr');
      tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
        const BarcodeCapture(barcodes: [
          Barcode(rawValue: '400000000000000000000002', format: BarcodeFormat.qrCode),
        ]),
      );
      await _pumpCompletedWorkFrames(tester);
      expect(find.text(l10n.productionText('worker.wip.history.qr_not_found')),
          findsOneWidget);
      await tap(top);
      await tap('$top-all');
      expect(find.text('4 ta WIP yaratilgan'), findsOneWidget);
      expect(find.textContaining('Farq 20 kg'), findsOneWidget);
      expect(reads, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpCompletedWorkFrames(tester);
    }, () => MockClient((request) async {
      expect(request.url.path.endsWith('/wip-batches'), isTrue);
      reads++;
      return http.Response(jsonEncode({
        'batches': [
          for (var i = 0; i < 4; i++)
            {
              'batch_id': 'out-$i',
              'order_id': orderId,
              'apparatus': _lamination1Id,
              'worker_ref': i == 1 ? 'l' : 'u',
              'worker_display_name': i == 1 ? 'Lutfulla' : 'Umar',
              'parent_batch_id': i == 0 ? 'C' : 'A',
              'action': 'complete',
              'status': 'completed',
              'wip_status': 'waiting',
              'completed_at_unix': 100 + i,
              'produced_qty': 100 + i,
              'uom': 'm',
              'finished_goods_kg': 11,
              'bobina_kg': 1,
              'qr_payload': '40000000000000000000000$i',
              'payload_json': {
                'history_input_net_kg': {'A': 50, 'C': 10},
              },
            },
        ],
      }), 200);
    }));
  });

  testWidgets('completed history marks missing output measurements',
      (tester) async {
    await http.runWithClient(() async {
      await openCompletedTab(tester);
      await tester.tap(find.byKey(const ValueKey((
        'worker-completed-order',
        orderId,
        _lamination1Id,
      ))));
      await _pumpCompletedWorkFrames(tester);

      expect(find.text('3 ta WIP yaratilgan'), findsOneWidget);
      expect(find.text('Jami brutto: 13.123456 kg'), findsOneWidget);
      expect(find.text('Jami netto: 9 kg'), findsOneWidget);
      expect(find.text('Jami metraj: 12.25 m'), findsOneWidget);
      expect(find.text('Qisman: 1 ta WIPda kiritilmagan'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpCompletedWorkFrames(tester);
    },
        () => MockClient((request) async {
              expect(request.url.path.endsWith('/wip-batches'), isTrue);
              final common = <String, Object?>{
                'order_id': orderId,
                'apparatus': _lamination1Id,
                'current_apparatus': _lamination1Id,
                'action': 'complete',
                'status': 'completed',
                'wip_status': 'waiting',
                'uom': 'm',
              };
              return http.Response(
                  jsonEncode({
                    'batches': [
                      {
                        ...common,
                        'batch_id': 'known',
                        'produced_qty': 12,
                        'finished_goods_meter': 12.25,
                        'finished_goods_kg': 10.123456,
                        'bobina_kg': 1.123456,
                      },
                      {
                        ...common,
                        'batch_id': 'missing',
                        'produced_qty': 20,
                        'uom': 'kg',
                      },
                      {
                        ...common,
                        'batch_id': 'zero-net',
                        'produced_qty': 5,
                        'finished_goods_meter': 0,
                        'finished_goods_kg': 3,
                        'bobina_kg': 3,
                      },
                      {
                        ...common,
                        'batch_id': 'other-order',
                        'order_id': 'another-order',
                        'produced_qty': 999,
                        'finished_goods_kg': 999,
                        'bobina_kg': 0,
                      },
                      {
                        ...common,
                        'batch_id': 'other-stage',
                        'apparatus': _print7Id,
                        'produced_qty': 999,
                        'finished_goods_kg': 999,
                        'bobina_kg': 0,
                      },
                    ],
                  }),
                  200);
            }));
  });
}

class _WorkerWipQrScannerPlatform extends _TestMobileScannerPlatform {
  @override
  Future<void> updateScanWindow(Rect? window) async {}
}
