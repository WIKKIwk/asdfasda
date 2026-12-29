import 'package:material_ui/material_ui.dart';

import '../../../core/api/mobile_api.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/session/session.dart';
import '../../../core/session/session_read_scope.dart';
import '../../../core/widgets/feedback/app_text_input_dialog.dart';
import '../../../core/widgets/feedback/m3_confirm_dialog.dart';
import '../../../core/widgets/feedback/spring_bottom_sheet.dart';
import '../../../core/widgets/shell/app_loading_indicator.dart';

class DeviceSessionsSheet extends StatefulWidget {
  const DeviceSessionsSheet({super.key});

  @override
  State<DeviceSessionsSheet> createState() => _DeviceSessionsSheetState();
}

class _DeviceSessionsSheetState extends State<DeviceSessionsSheet> {
  final _token = AppSession.instance.token;
  final _owner = currentSessionReadScope();
  bool get _current =>
      canManageDevices() &&
      _token == AppSession.instance.token &&
      _owner == currentSessionReadScope();
  bool _busy = false;
  bool _failed = false;
  List<List<DeviceSession>> _groups = [];

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run([Map<String, String>? command]) async {
    if (!mounted || !_current || _busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final rows = await MobileApi.instance.deviceSessions(command);
      if (!mounted || !_current) return;
      final groups = <String, List<DeviceSession>>{};
      for (final row in rows) {
        final key =
            row.deviceId.isEmpty ? 'unknown/${row.sessionId}' : row.deviceId;
        (groups[key] ??= []).add(row);
      }
      _groups = groups.values.toList();
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        if (!_current &&
            ModalRoute.of(context)?.isCurrent == true &&
            Navigator.canPop(context)) {
          Navigator.of(context).pop();
        } else {
          setState(() => _busy = false);
        }
      }
    }
  }

  Future<void> _rename(DeviceSession row) async {
    final l = context.l10n;
    final name = (await showAppTextInputDialog(
            context: context,
            title: l.deviceName,
            initialText: row.name,
            hintText: l.deviceNameHint,
            cancelLabel: l.adminText('action.cancel'),
            saveLabel: l.save))
        ?.trim();
    if (!mounted || !_current || name == null || name == row.name) return;
    if (name.isEmpty || name.runes.length > 64) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l.deviceNameHint)));
      return;
    }
    await _run({'action': 'rename', 'device_id': row.deviceId, 'name': name});
  }

  Future<void> _confirm(
      String title, String message, Map<String, String> command) async {
    final l = context.l10n;
    final ok = await showM3ConfirmDialog(
        context: context,
        title: title,
        message: message,
        cancelLabel: l.adminText('action.cancel'),
        confirmLabel: l.logoutTitle,
        destructive: true);
    if (ok == true && mounted) await _run(command);
  }

  String _time(DateTime? date) {
    if (date == null) return '—';
    final format = MaterialLocalizations.of(context);
    return '${format.formatShortDate(date)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(date), alwaysUse24HourFormat: true)}';
  }

  String _title(DeviceSession row) => row.name.isNotEmpty
      ? row.name
      : row.model.isNotEmpty
          ? row.model
          : context.l10n.deviceUnknown;

  Widget _card(List<DeviceSession> rows) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final first = rows.first;
    final here = rows.any((r) => r.current);
    final id = first.deviceId;
    final label = _title(first);
    final short = id.substring(0, id.length.clamp(0, 8));
    return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      if (here)
                        Text(l.currentDevice,
                            style: theme.textTheme.labelLarge
                                ?.copyWith(color: theme.colorScheme.primary)),
                      Text(label, style: theme.textTheme.titleMedium),
                      if (id.isNotEmpty)
                        Text('ID · $short', style: theme.textTheme.bodySmall),
                    ])),
                if (id.isNotEmpty)
                  IconButton(
                      tooltip: l.deviceName,
                      onPressed: _busy ? null : () => _rename(first),
                      icon: const Icon(Icons.edit_outlined)),
              ]),
              for (final row in rows) ...[
                const Divider(height: 22),
                if (row.current)
                  Text(l.currentDeviceSession,
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: theme.colorScheme.primary)),
                Text([if (row.model != label) row.model, row.os, row.version]
                    .where((s) => s.isNotEmpty)
                    .join(' · ')),
                if (row.ip.isNotEmpty) Text('IP · ${row.ip}'),
                Text('${l.signedInAt} · ${_time(row.createdAt)}'),
                Text('${l.lastDeviceActivity} · ${_time(row.lastActive)}'),
                TextButton(
                    onPressed: _busy
                        ? null
                        : () => _confirm(
                                l.endSession,
                                row.current
                                    ? l.endCurrentWarning
                                    : '$label · ${_time(row.createdAt)}',
                                {
                                  'action': 'revoke_session',
                                  'session_id': row.sessionId
                                }),
                    child: Text(l.endSession)),
              ],
              if (id.isNotEmpty && rows.length > 1)
                OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _confirm(
                            l.endDeviceSessions,
                            here ? l.endCurrentWarning : '$label · $short',
                            {'action': 'revoke_device', 'device_id': id}),
                    child: Text(l.endDeviceSessions)),
            ])));
  }

  Widget _bulkActions() {
    final l = context.l10n;
    if (_groups.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_groups.length > 1)
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _confirm(
                      l.endOtherDevices,
                      l.endOtherWarning,
                      {'action': 'revoke_others'},
                    ),
            child: Text(l.endOtherDevices),
          ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _confirm(
                    l.endAllSessions,
                    l.endCurrentWarning,
                    {'action': 'revoke_all'},
                  ),
          child: Text(l.endAllSessions,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      ],
    );
  }

  Widget _contents(BuildContext context) {
    final l = context.l10n;
    if (!_current) {
      return Center(
          child: TextButton(
        onPressed: () => Navigator.maybePop(context),
        child: Text(l.closeAction),
      ));
    }
    return Column(
      children: [
        const SizedBox(height: 12),
        const AppSheetHandle(),
        ListTile(
          title: Text(l.activeDevices,
              style: Theme.of(context).textTheme.titleLarge),
          trailing: IconButton(
            tooltip:
                MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
            onPressed: _busy ? null : () => _run(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ),
        if (_busy) const AppLoadingIndicator(size: 32, glyphSize: 20),
        if (_failed)
          ListTile(
            title: Text(l.deviceFailed),
            trailing: TextButton(onPressed: () => _run(), child: Text(l.retry)),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
            itemCount: _groups.length + 1,
            itemBuilder: (context, index) =>
                index < _groups.length ? _card(_groups[index]) : _bulkActions(),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SheetContainer(
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.85,
          child: ValueListenableBuilder(
            valueListenable: AppSession.instance.revision,
            builder: (context, _, __) => _contents(context),
          ),
        ),
      ),
    );
  }
}
