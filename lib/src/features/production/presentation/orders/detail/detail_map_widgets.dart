part of '../production_orders_screen.dart';

class _OrderMapProgressCard extends StatefulWidget {
  const _OrderMapProgressCard({
    this.detailPending = false,
    required this.order,
    required this.map,
    required this.orderControlState,
    required this.workerMode,
    required this.steps,
    required this.apparatusCatalog,
    required this.orderId,
    required this.currentStation,
    required this.queueStates,
    required this.queueStatesByApparatus,
    required this.queueActionControlsByApparatus,
    required this.stageStates,
    required this.currentStageNodeId,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onTapApparatus,
  });
  final bool workerMode;
  final bool detailPending;
  final ProductionMapSaved order;
  final ProductionMapDefinition map;
  final AdminOrderControlState orderControlState;
  final List<ProductionMapNode> steps;
  final List<AdminApparatus> apparatusCatalog;
  final String orderId;
  final String currentStation;
  final Map<String, String> queueStates;
  final Map<String, Map<String, String>> queueStatesByApparatus;
  final Map<String, Map<String, AdminApparatusQueueOrderActionControl>>
      queueActionControlsByApparatus;
  final Map<String, String> stageStates;
  final String currentStageNodeId;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<ProductionMapNode> onTapApparatus;

  @override
  State<_OrderMapProgressCard> createState() => _OrderMapProgressCardState();
}

class _OrderMapProgressCardState extends State<_OrderMapProgressCard> {
  Map<String, ProductionMapStageWipFacts> _facts = const {};
  bool _loading = false;
  bool _loadError = false;
  bool _factsLoaded = false;
  bool _reloadPending = false;
  int _generation = 0;

  ProductionMapDefinition get map => widget.map;
  String get orderId => widget.orderId;
  String get currentStation => widget.currentStation;
  String get currentStageNodeId => widget.currentStageNodeId;
  List<ProductionMapNode> get steps => [
        for (final node in widget.steps)
          productionMapLiveStageNode(
            map: map,
            node: node,
            orderId: orderId,
            queueStates: queueStatesByApparatus,
            stageStates: _rawStageStates,
            controls: queueActionControlsByApparatus,
          ),
      ];
  List<AdminApparatus> get apparatusCatalog => widget.apparatusCatalog;
  bool get expanded => widget.expanded;
  bool get workerMode => widget.workerMode;
  VoidCallback get onToggleExpanded => widget.onToggleExpanded;
  ValueChanged<ProductionMapNode> get onTapApparatus => widget.onTapApparatus;
  Map<String, Map<String, String>> get queueStatesByApparatus =>
      widget.queueStatesByApparatus;
  Map<String, String> get queueStates => widget.queueStates;
  Map<String, String> get _rawStageStates => widget.stageStates;
  Map<String, String> get stageStates => {
        ..._rawStageStates,
        for (final node in map.nodes.where((node) => node.kind == 'apparatus'))
          node.id: switch (productionMapStageQueueState(
            map: map,
            node: node,
            orderId: orderId,
            queueStates: {
              ...queueStatesByApparatus,
              if (currentStation.isNotEmpty) currentStation: queueStates,
            },
            stageStates: _rawStageStates,
            controls: queueActionControlsByApparatus,
          )) {
            ApparatusQueueOrderState.inProgress => 'in_progress',
            ApparatusQueueOrderState.printPreflight => 'print_preflight',
            final state? => state.name,
            null => 'unknown',
          },
      };
  Map<String, Map<String, AdminApparatusQueueOrderActionControl>>
      get queueActionControlsByApparatus =>
          widget.queueActionControlsByApparatus;
  AdminOrderControlState get orderControlState => widget.orderControlState;
  bool get _canViewParticipants =>
      !workerMode &&
      !widget.detailPending &&
      AppSession.instance.canUseAdminComponents;

  void _showParticipants(ProductionMapNode node) {
    final apparatus = _orderMapNodeStationId(node);
    if (!_canViewParticipants || apparatus.isEmpty || node.id.trim().isEmpty) {
      return;
    }
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _StageParticipantsSheet(
          orderId: orderId,
          stageNodeId: node.id,
          apparatus: apparatus,
          apparatusTitle: node.title,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    ProductionDataRevision.revision.addListener(_productionChanged);
    if (expanded) unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _OrderMapProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != orderId || oldWidget.expanded != expanded) {
      _generation++;
      _loading = false;
      _reloadPending = false;
      if (oldWidget.orderId != orderId) {
        _facts = const {};
        _factsLoaded = false;
      }
      if (expanded) unawaited(_load());
    }
  }

  void _productionChanged() {
    if (ProductionDataRevision.isCurrentScope && expanded) {
      unawaited(_load());
    }
  }

  Future<List<AdminProgressBatch>> _mapBatches(
      ProductionMapDefinition definition) async {
    const limit = 500;
    final api = MobileApi.instance;
    final scope = currentSessionReadScope();
    final first = await api.adminWipBatches(
        status: 'all', orderId: definition.id, limit: limit);
    if (first.length < limit) return first;

    // Only producer history supports cursors. A full order page may have
    // omitted every roll from an earlier machine.
    if (scope != currentSessionReadScope()) {
      throw const MobileApiException(code: 'session_scope_changed', message: '');
    }
    final ids = definition.nodes
        .where((n) => n.kind == 'apparatus')
        .map(_orderMapNodeStationId)
        .where((id) => id.isNotEmpty)
        .toSet();
    final histories = await Future.wait(ids.map((id) async {
      final rows = await api.adminWipBatches(
          status: 'all',
          orderId: definition.id,
          producerApparatus: id,
          limit: limit);
      return _wipBatchesProducedByApparatus(rows,
          orderId: definition.id, apparatusId: id);
    }));
    return histories.expand((rows) => rows).toList(growable: false);
  }

  Future<void> _load() async {
    if (!expanded) return;
    if (_loading) {
      _reloadPending = true;
      return;
    }
    _reloadPending = false;
    final generation = ++_generation;
    final scope = currentSessionReadScope();
    final requestedOrder = widget.order;
    final training = orderId.startsWith('training-');
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      final results = await Future.wait<Object>([
        training
            ? Future.value(const <AdminProgressBatch>[])
            : _mapBatches(requestedOrder.map),
        training
            ? Future.value(const <AdminOpeningWipRecord>[])
            : MobileApi.instance.adminOpeningWipRecords(
                status: 'all', orderId: orderId, limit: 500),
      ]).timeout(const Duration(seconds: 12));
      if (!mounted ||
          generation != _generation ||
          scope != currentSessionReadScope()) {
        return;
      }
      final batches = _mergeWorkerWipBatches(
        results[0] as List<AdminProgressBatch>,
        _openingWipBatchesProducedByApparatus(
            results[1] as List<AdminOpeningWipRecord>,
            order: requestedOrder),
      );
      setState(() {
        _facts = {
          for (final node
              in map.nodes.where((node) => node.kind == 'apparatus'))
            node.id: productionMapStageWipFacts(
                map: map, node: node, batches: batches),
        };
        _factsLoaded = true;
        _loading = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _generation ||
          scope != currentSessionReadScope()) {
        return;
      }
      setState(() {
        _loading = false;
        _loadError = true;
      });
    } finally {
      if (mounted && generation == _generation && _reloadPending && expanded) {
        _loading = false;
        unawaited(_load());
      }
    }
  }

  @override
  void dispose() {
    ProductionDataRevision.revision.removeListener(_productionChanged);
    _generation++;
    super.dispose();
  }

  Widget _stageTile(List<ProductionMapNode> path, int index,
      Map<String, String> states) {
    final stage = path[index];
    final facts = _facts[stage.id];
    final machines = productionMapWorkedApparatuses(
      map: map,
      node: stage,
      stageStates: states,
      producedByApparatus: facts?.producedByApparatus ?? const {},
      controls: queueActionControlsByApparatus,
    );

    Widget tile(ProductionMapNode node, ProductionMapStageWipFacts? counts,
        {bool group = false, bool child = false}) {
      final station = _orderMapNodeStationId(node);
      final machine = node.kind == 'apparatus';
      final interactive = machine && !group && station.isNotEmpty;
      final control = queueActionControlsByApparatus[station]?[orderId];
      final completedHere =
          interactive && _apparatusStageCompleted(node.id, states, control);
      final status = completedHere
          ? ApparatusQueueOrderState.completed
          : _orderMapNodeStatus(
              node,
              orderId: orderId,
              currentStation: currentStation,
              queueStates: queueStates,
              queueStatesByApparatus: queueStatesByApparatus,
              stageStates: states,
            );
      final display = machine
          ? productionMapStageDisplayStatus(
              map: map,
              node: node,
              queueState: status,
              control: control,
              orderControl: orderControlState,
              wip: counts ?? const ProductionMapStageWipFacts(),
            )
          : null;
      return _SequenceStepTile(
        node: node,
        group: group,
        childMachine: child,
        wipFacts: counts,
        displayStatus: display,
        printPreflightPassed: orderPrintPreflightPassed(
          orderId: orderId,
          apparatusId: node.apparatusId,
          stageNodeId: node.id,
          queueStates: {
            ...queueStatesByApparatus,
            if (currentStation.isNotEmpty) currentStation: queueStates,
          },
          controls: queueActionControlsByApparatus,
        ),
        operation: _canonicalNodeOperation(node, apparatusCatalog),
        index: index,
        isLast: index == path.length - 1,
        status: status,
        current: !group &&
            (display == FactoryMapStatus.inProgress ||
                productionMapNodeIsCurrentOccurrence(
                  node: node,
                  currentStation: currentStation,
                  currentStageNodeId: currentStageNodeId,
                )),
        isDone: machine
            ? display == FactoryMapStatus.completed
            : _orderMapStepIsDone(
                steps: path,
                index: index,
                orderId: orderId,
                currentStation: currentStation,
                queueStates: queueStates,
                queueStatesByApparatus: queueStatesByApparatus,
                stageStates: states,
              ),
        onTap: interactive ? () => onTapApparatus(node) : null,
        onLongPress: interactive && _canViewParticipants
            ? () => _showParticipants(node)
            : null,
      );
    }

    if (machines.length == 1) return tile(machines.single, facts);
    // Input counts and the overall total belong to the operation only.
    return Column(
      children: [
        tile(stage, facts, group: true),
        for (final machine in machines)
          tile(
            machine,
            ProductionMapStageWipFacts(
              produced: facts?.producedByApparatus[machine.apparatusId.trim()] ?? 0,
            ),
            child: true,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final path = steps;
    final states = stageStates;
    final mapContent = AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: expanded
          ? Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    children: [
                      if (_canViewParticipants &&
                          AppSession.instance.profile?.role == UserRole.admin &&
                          orderId.startsWith('zakaz-'))
                        TextButton.icon(
                          onPressed: () => showOtkHistory(context, orderId),
                          icon: const Icon(Icons.qr_code_rounded),
                          label: const Text('OTK andozalari'),
                        ),
                      if (_loading && !_factsLoaded)
                        const Padding(
                            padding: EdgeInsets.all(16),
                            child: LinearProgressIndicator())
                      else if (_loadError)
                        Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(children: [
                              Text(context.l10n
                                  .adminText('factory_map.wip.load_error')),
                              TextButton(
                                  onPressed: () => unawaited(_load()),
                                  child: Text(context.l10n
                                      .productionText('worker.action.retry'))),
                            ]))
                      else ...[
                        if (_loading) const LinearProgressIndicator(),
                        if (_canViewParticipants)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                            child: Row(
                              children: [
                                Icon(Icons.touch_app_outlined,
                                    size: 16, color: scheme.onSurfaceVariant),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    context.l10n.stageParticipantsText('hint'),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        for (var index = 0; index < path.length; index++)
                          _stageTile(path, index, states),
                      ],
                    ],
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
    if (workerMode) {
      return mapContent;
    }
    return _orderDetailSurfaceCard(
      context: context,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExpandableSectionHeader(
            expanded: expanded,
            onTap: widget.detailPending ? null : onToggleExpanded,
            title: context.l10n.productionText('worker.action.view_map'),
            subtitle: widget.detailPending
                ? '\u00a0'
                : _orderMapProgressSummary(
                    l10n: context.l10n,
                    steps: path,
                    orderId: orderId,
                    currentStation: currentStation,
                    queueStates: queueStates,
                    queueStatesByApparatus: queueStatesByApparatus,
                    stageStates: states,
                  ),
            subtitleStyle: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          mapContent,
        ],
      ),
    );
  }
}

ApparatusQueueOrderState? _orderMapNodeStatus(
  ProductionMapNode node, {
  required String orderId,
  required String currentStation,
  required Map<String, String> queueStates,
  required Map<String, Map<String, String>> queueStatesByApparatus,
  required Map<String, String> stageStates,
}) {
  final station = _orderMapNodeStationId(node);
  final raw = stageStates[node.id.trim()] ??
      (station == currentStation
          ? queueStates[orderId.trim()]
          : queueStatesByApparatus[station]?[orderId.trim()]);
  if (raw == null ||
      !const {
        'pending',
        'in_progress',
        'print_preflight',
        'paused',
        'frozen',
        'completed'
      }.contains(raw.trim().toLowerCase())) {
    return null;
  }
  return productionMapNodeQueueState(
    node: node,
    orderId: orderId,
    currentStation: currentStation,
    currentQueueStates: queueStates,
    queueStatesByApparatus: queueStatesByApparatus,
    stageStates: stageStates,
  );
}

bool _orderMapStepIsIntro({
  required List<ProductionMapNode> steps,
  required int index,
}) {
  if (index < 0 || index >= steps.length) {
    return false;
  }
  final firstApparatusIndex =
      steps.indexWhere((node) => node.kind == 'apparatus');
  return firstApparatusIndex > 0 && index < firstApparatusIndex;
}

bool _orderMapStepIsDone({
  required List<ProductionMapNode> steps,
  required int index,
  required String orderId,
  required String currentStation,
  required Map<String, String> queueStates,
  required Map<String, Map<String, String>> queueStatesByApparatus,
  required Map<String, String> stageStates,
}) {
  if (_orderMapStepIsIntro(
    steps: steps,
    index: index,
  )) {
    return true;
  }
  final status = _orderMapNodeStatus(
    steps[index],
    orderId: orderId,
    currentStation: currentStation,
    queueStates: queueStates,
    queueStatesByApparatus: queueStatesByApparatus,
    stageStates: stageStates,
  );
  return status == ApparatusQueueOrderState.completed;
}

String _orderMapProgressSummary({
  required AppLocalizations l10n,
  required List<ProductionMapNode> steps,
  required String orderId,
  required String currentStation,
  required Map<String, String> queueStates,
  required Map<String, Map<String, String>> queueStatesByApparatus,
  required Map<String, String> stageStates,
}) {
  var completed = 0;
  for (var index = 0; index < steps.length; index++) {
    if (_orderMapStepIsDone(
      steps: steps,
      index: index,
      orderId: orderId,
      currentStation: currentStation,
      queueStates: queueStates,
      queueStatesByApparatus: queueStatesByApparatus,
      stageStates: stageStates,
    )) {
      completed++;
    }
  }
  return l10n.productionText(
    'worker.map.progress',
    values: {'completed': completed, 'total': steps.length},
  );
}

String _orderMapNodeStationId(ProductionMapNode node) {
  final assignedId = node.alternativeAssignedApparatusId.trim();
  return node.alternativeGroupId.trim().isNotEmpty || assignedId.isEmpty
      ? node.apparatusId.trim()
      : assignedId;
}
