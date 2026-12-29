part of 'opening_wip_screen.dart';

Future<String?> _confirmCancellation(
  BuildContext context,
  AdminOpeningWipBatch batch,
  ProductionMapSaved? order,
) {
  final l = context.l10n;
  final styles =
      m3ConfirmDialogActionStyles(context: context, destructive: true);
  var reason = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: Text(l.wipVoidTitle),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_openingWipOrderLabel(order, batch.orderId),
                style: Theme.of(context).textTheme.titleMedium),
            Text(_openingWipQuantityText(batch)),
            Text('QR · ${batch.qrPayload}'),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('opening-wip-delete-reason'),
              maxLength: 500,
              decoration: InputDecoration(
                  labelText: l.wipReason, border: const OutlineInputBorder()),
              onChanged: (value) => update(() => reason = value.trim()),
            ),
          ],
        ),
        actions: [
          OutlinedButton(
            key: const ValueKey('opening-wip-delete-cancel'),
            style: styles.cancel,
            onPressed: () => Navigator.pop(context),
            child: Text(l.wipKeep),
          ),
          FilledButton(
            key: const ValueKey('opening-wip-delete-confirm'),
            style: styles.confirm,
            onPressed: reason.isEmpty || reason.runes.length > 500
                ? null
                : () {
                    if (ModalRoute.of(context)?.isCurrent == true) {
                      Navigator.pop(context, reason);
                    }
                  },
            child: Text(l.wipVoidTitle),
          ),
        ],
      ),
    ),
  );
}

class _CancellationAudit extends StatefulWidget {
  const _CancellationAudit({super.key, required this.orders});
  final List<ProductionMapSaved> orders;

  @override
  State<_CancellationAudit> createState() => _CancellationAuditState();
}

class _CancellationAuditState extends State<_CancellationAudit> {
  final _owner = currentSessionReadScope();
  final _token = AppSession.instance.token;
  final _rows = <OpeningWipAuditEntry>[];
  bool _busy = false;
  bool _failed = false;
  bool _more = false;
  bool get _current =>
      canReadWipAudit &&
      _owner == currentSessionReadScope() &&
      _token == AppSession.instance.token;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool older = false}) async {
    if (_busy || !_current) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final page = await MobileApi.instance
          .openingWipAudit(before: older ? _rows.last.sequence : null);
      if (!mounted || !_current) return;
      if (!older) _rows.clear();
      _rows.addAll(page);
      _more = page.length == 100;
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _entry(OpeningWipAuditEntry row) {
    final l = context.l10n;
    final orderId = row['order_id'];
    final order = openingWipOrderForId(widget.orders, orderId);
    final actor = _firstNonEmpty([row['actor_display_name'], row['actor_ref']]);
    final device = _firstNonEmpty(
        [row['device_name'], row['device_model'], l.deviceUnknown]);
    final date = formatUnixSecondsLocalDateTime(row.createdAt);
    final details = [
      (l.wipAuditOrder, orderId),
      (l.wipAuditRoll, row['batch_id']),
      ('QR', row['qr_payload']),
      (l.wipAuditStatus, "${row['previous_status']} → ${row['new_status']}"),
      (l.wipAuditActor, "${row['actor_role']} · ${row['actor_ref']}"),
      (l.wipAuditDevice, row['device_model']),
      (
        'OS',
        [row['platform'], row['os']].where((s) => s.isNotEmpty).join(' · ')
      ),
      (l.wipAuditVersion, row['app_version']),
      ('IP', row['ip_address']),
      ('${l.wipAuditDevice} ID', row['device_id']),
      (l.wipAuditSession, row['session_id']),
      (
        l.wipAuditSource,
        row['source'] == 'long_press' ? l.wipAuditPress : row['source']
      ),
      (l.wipAuditConfirmed, row.confirmed ? l.yes : l.no),
      (l.wipAuditAction, row['action_id']),
      (l.wipAuditRequest, row['request_id']),
    ];
    return Card(
      child: ExpansionTile(
        key: ValueKey(row['action_id']),
        title: Text(_openingWipOrderLabel(order, orderId)),
        subtitle: Text(
            "$date\n$actor · $device\n${l.reasonLabel} · ${row['reason']}"),
        childrenPadding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        children: [
          for (final (label, value) in details)
            DetailInfoRow(label: label, value: _openingWipDash(value)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ValueListenableBuilder(
      valueListenable: AppSession.instance.revision,
      builder: (context, _, __) {
        if (!_current) return const SizedBox.shrink();
        if (_failed && _rows.isEmpty) {
          return AppRetryState(onRetry: () => _load());
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 100),
          itemCount: _rows.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) {
              return ListTile(
                title: Text(l.wipAuditHeading),
                trailing: IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .refreshIndicatorSemanticLabel,
                  onPressed: _busy ? null : () => _load(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              );
            }
            if (index <= _rows.length) return _entry(_rows[index - 1]);
            if (_busy) return const Center(child: AppLoadingIndicator());
            if (_failed) {
              return TextButton(onPressed: () => _load(), child: Text(l.retry));
            }
            if (_rows.isEmpty) return EmptyListCard(text: l.noRecordsYet);
            if (!_more) return const SizedBox.shrink();
            return TextButton(
                onPressed: () => _load(older: true),
                child: Text(l.wipAuditEarlier));
          },
        );
      },
    );
  }
}
