part of '../production_orders_screen.dart';

extension _AdminProductionMapOrdersReactivation
    on _ProductionOrdersScreenState {
  Future<void> _showCompletedOrderActions(
      WorkerCompletedOrderEntry entry) async {
    if (isWorkerListPresentationOrder(entry.order)) {
      await _hydrateWorkerHistory(entry, showActions: true);
      return;
    }
    if (entry.apparatus?.operation.trim() == 'cut' &&
        _canEditRezkaPrintSide(entry.order.map)) {
      await _showRezkaOrderSettingsSheet(entry.order.map);
      return;
    }
    await _showCompletedOrderReactivation(entry);
  }

  Future<void> _showRezkaOrderSettingsSheet(
    ProductionMapDefinition map, {
    bool showWorkOptions = false,
    bool showBobina = true,
  }) {
    final scope = currentSessionReadScope();
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: _RezkaOrderQuickSettings(
            map: map,
            showWorkOptions: showWorkOptions,
            showBobina: showBobina,
            onSaved: () {
              if (mounted && scope == currentSessionReadScope()) {
                unawaited(_refreshLive());
              }
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showCompletedOrderReactivation(
      WorkerCompletedOrderEntry entry) async {
    final apparatus = entry.apparatus;
    if (!widget.workerMode ||
        apparatus?.operation.trim() != 'print' ||
        entry.isFrozen ||
        entry.hasFreezeIssue ||
        _isWorkerOrderFrozen(entry.order.map.id)) {
      return;
    }
    final key = '${apparatus!.id}|${entry.order.map.id}';
    if (!_beginQueueAction(key)) return;
    try {
      final scope = currentSessionReadScope();
      final attempted = await _showWorkerWorkReactivation(
        context: context,
        order: entry.order,
        apparatus: apparatus,
      );
      if (attempted && mounted && scope == currentSessionReadScope()) {
        _reconcileReactivatedWork();
      }
    } finally {
      _endQueueAction(key);
    }
  }

  void _reconcileReactivatedWork() {
    if (!mounted) return;
    _applyStateChange(() {
      _queueSnapshotNeedsReconcile = true;
      _queueSnapshotGeneration++;
    });
    _sheetQueueSnapshot.value = null;
    unawaited(_refreshQueueSnapshot());
    unawaited(_refreshWorkerCompletedOrders());
  }
}

/// Returns true only after attempting a write. Unknown write outcomes are
/// reconciled with reads by the caller; they are never automatically repeated.
Future<bool> _showWorkerWorkReactivation({
  required BuildContext context,
  required ProductionMapSaved order,
  required AdminApparatus apparatus,
  AdminProgressBatch? batch,
  Future<void> Function()? showDetails,
}) async {
  final l10n = context.l10n;
  final isLamination = batch != null && apparatus.usesLaminationWorkflow;
  final actionKey = isLamination
      ? 'worker.reactivate.lamination_action'
      : batch == null
          ? 'worker.reactivate.order_action'
          : 'worker.reactivate.wip_action';
  final explanationKey = isLamination
      ? 'worker.reactivate.lamination_explanation'
      : batch == null
          ? 'worker.reactivate.order_explanation'
          : 'worker.reactivate.wip_explanation';
  ProductionMapNode? matchingNode(AdminWorkReactivationTarget? candidate) => order.map.nodes
      .where((node) =>
          node.id == candidate?.stageNodeId &&
          node.kind == 'apparatus' &&
          node.apparatusId == apparatus.id)
      .singleOrNull;
  return previewWorkerReactivation(
    context: context,
    apparatus: apparatus.id,
    orderId: order.map.id,
    batchId: batch?.batchId ?? '',
    // A stale local map cannot provide a reviewable occurrence label.
    matchesTarget: (target) => matchingNode(target) != null,
    identityFor: (target) {
      final stageNode = matchingNode(target);
      final occurrences = productionMapLinearWorkStages(order.map)
          .where((stage) => stage.apparatusId == apparatus.id)
          .toList(growable: false);
      final occurrenceIndex =
          occurrences.indexWhere((stage) => stage.nodeId == target?.stageNodeId);
      final stageTitle = stageNode != null
          ? '${_workerWipFirstNotEmpty([
                  stageNode.title,
                  apparatus.name
                ])}'
              '${occurrences.length > 1 && occurrenceIndex >= 0 ? ' (${occurrenceIndex + 1}/${occurrences.length})' : ''}'
          : '';
      return [
        _workerWipFirstNotEmpty(
            [order.map.orderNumber, order.map.code, order.map.title, order.map.id]),
        apparatus.name,
        if (target != null)
          l10n.productionText('worker.reactivate.stage',
              values: {'stage': stageTitle}),
        if (batch != null)
          _workerWipFirstNotEmpty([batch.qrPayload, batch.batchId]),
      ].where((value) => value.trim().isNotEmpty).join('\n');
    },
    action: l10n.productionText(actionKey),
    explanation: l10n.productionText(explanationKey),
    showDetails: showDetails,
    moveWip: batch != null &&
            const {'cut', 'laminate'}.contains(apparatus.operation.trim()) &&
            !productionMapUsesFlexoLak(order.map, apparatus.id) &&
            _canMoveWip(batch)
        ? () => _moveWip(context, batch)
        : null,
  );
}

bool _canMoveWip(AdminProgressBatch batch) {
  final worker = AppSession.instance.workspaceProfile;
  final links = batch.payloadJson['source_input_links'];
  return worker != null &&
      worker.role.isApparatusOperator &&
      worker.assignedApparatus.contains(batch.apparatus) &&
      worker.ref.isNotEmpty && worker.ref == batch.workerRef &&
      userRoleToJson(worker.role) == batch.workerRole &&
      const {'roll_complete', 'detach_roll', 'pause'}.contains(batch.action) &&
      batch.parentBatchId.isNotEmpty && batch.wipStatus == 'waiting' &&
      batch.usedBySessionId.isEmpty && batch.processedBySessionId.isEmpty &&
      !batch.payloadJson.containsKey('wip_source_move') &&
      links is List && links.length == 1;
}

Future<bool> _moveWip(BuildContext context, AdminProgressBatch batch) async {
  final scope = currentSessionReadScope();
  final l10n = context.l10n;
  final qr = await showRawMaterialScanDialog(context,
      title: l10n.productionText('worker.wip_move.scan'),
      manualLabel: l10n.productionText('worker.wip_move.code'));
  if (qr == null || !context.mounted || scope != currentSessionReadScope()) {
    return false;
  }
  final confirmed = await showM3ConfirmDialog(
    context: context,
    title: l10n.productionText('worker.wip_move.action'),
    message: l10n.productionText('worker.wip_move.confirm',
        values: {'roll': batch.qrPayload, 'input': qr}),
    cancelLabel: l10n.productionText('worker.cancel_start.back'),
    confirmLabel: l10n.productionText('worker.wip_move.action'),
    confirmButtonKey: const ValueKey('worker-move-wip-confirm'),
    verticalActions: true,
  );
  if (confirmed != true || !context.mounted ||
      scope != currentSessionReadScope() || !_canMoveWip(batch)) {
    return false;
  }
  Object? failure;
  try {
    await MobileApi.instance.adminMoveWipOutput(batch, qr)
        .timeout(const Duration(seconds: 20));
  } catch (error) {
    failure = error;
  }
  if (!context.mounted || scope != currentSessionReadScope()) return false;
  showTopNotice(
    context,
    failure == null
        ? l10n.productionText('worker.wip_move.done')
        : failure is MobileApiException && failure.statusCode == 409
            ? l10n.productionErrorMessage(failure.code,
                fallback: l10n.productionText('worker.wip_move.denied'))
            : l10n.productionText('worker.wip_move.check'),
    tone: failure == null ? TopNoticeTone.success : TopNoticeTone.error,
  );
  // Even on a lost acknowledgement re-read both the queue and the history.
  return true;
}

// Keep the dialog outside the request timeout. Consent belongs to this write
// only. Never replay a timeout, a hard limit, or an action from another account.
Future<T> _submitWithRezkaWarning<T>(
    BuildContext context, Future<T> Function(String? proof) submit) async {
  final scope = currentSessionReadScope();
  try {
    return await submit(null);
  } on MobileApiException catch (error) {
    if (error.statusCode != 409 ||
        error.code != 'rezka_net_confirmation_required' ||
        !context.mounted || scope != currentSessionReadScope()) {
      rethrow;
    }
    final balance = error.diagnostics['wip_balance'];
    if (balance is! Map) rethrow;
    final proof = balance['confirmation_id'];
    if (proof is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(proof)) {
      rethrow;
    }
    final values = <String, String>{};
    String kg(num n) => '${formatRawQuantity(n.toDouble())} kg';
    for (final key in ['input', 'used', 'requested', 'overrun']) {
      final value = balance[key];
      if (value is! num || !value.isFinite || value < 0) rethrow;
      values[key] = kg(value);
    }
    values['total'] = kg((balance['used'] as num) + (balance['requested'] as num));
    final l10n = context.l10n;
    final accepted = await showM3ConfirmDialog(
      context: context,
      title: l10n.productionText('worker.wip_move.limit'),
      message: l10n.productionText('rezka.net.warning', values: values),
      cancelLabel: l10n.productionText('worker.cancel_start.back'),
      confirmLabel: l10n.productionText('rezka.net.confirm'),
      cancelButtonKey: const ValueKey('rezka-net-cancel'),
      confirmButtonKey: const ValueKey('rezka-net-confirm'),
      verticalActions: true,
    );
    if (accepted != true || !context.mounted || scope != currentSessionReadScope()) {
      rethrow;
    }
    return submit(proof);
  }
}

Future<void> _showWipLimit(BuildContext context, MobileApiException error) {
  final l10n = context.l10n;
  final values = error.diagnostics['wip_balance'];
  final unit = error.code == 'rezka_net_limit_exceeded' ? 'kg' : 'm';
  final metrics = <String, String>{};
  for (final key in ['input', 'used', 'remaining', 'requested']) {
    final value = values is Map ? values[key] : null;
    if (value is num && value.isFinite) {
      metrics[key] = '${formatRawQuantity(value.toDouble())} $unit';
    }
  }
  return showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      key: const ValueKey('wip-limit-dialog'),
      scrollable: true,
      title: Text(l10n.productionText('worker.wip_move.limit')),
      content: Text([
        l10n.productionErrorMessage(error.code),
        if (metrics.length == 4)
          l10n.productionText('worker.wip_move.balance', values: metrics),
        l10n.productionText('worker.wip_move.help'),
      ].join('\n\n')),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(l10n.productionText('worker.rezka.weight_warning.ok')),
        ),
      ],
    ),
  );
}
