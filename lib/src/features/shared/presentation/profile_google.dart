part of 'profile_screen.dart';

class _GoogleProfileRow extends StatefulWidget {
  const _GoogleProfileRow({super.key});
  @override
  State<_GoogleProfileRow> createState() => _GoogleProfileRowState();
}

class _GoogleProfileRowState extends State<_GoogleProfileRow> {
  final scope = currentSessionReadScope();
  GoogleLinkStatus? status;
  String? problem;
  bool busy = false;
  bool get current => mounted && scope == currentSessionReadScope();

  @override
  void initState() {
    super.initState();
    unawaited(_run(MobileApi.instance.googleLinkStatus));
  }

  Future<void> _run(Future<GoogleLinkStatus?> Function() operation) async {
    if (busy || !current) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final result = await operation();
      if (current && result != null) status = result;
    } catch (error) {
      if (!current) return;
      problem = error is MobileApiException
          ? (error.statusCode == 429 ? 'too_many' : error.code)
          : 'google_failed';
      // A lost response may have committed. Read before another mutation.
      if (problem != 'google_code_required' && problem != 'too_many') {
        status = null;
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<GoogleLinkStatus?> _change(bool unlink) async {
    final before = status!;
    final identity = unlink ? null : await GoogleIdentity.select();
    if (!mounted || !current || (!unlink && identity == null)) return null;
    final l10n = context.l10n;
    final action = unlink
        ? l10n.googleRemove
        : (before.email == null ? l10n.googleLink : l10n.googleReplace);
    String code = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text('${l10n.googleAccount} · $action'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (before.email != null) Text(before.email!),
              if (identity != null) Text(identity.email),
              const SizedBox(height: 8),
              Text(l10n.googleOptional),
              const SizedBox(height: 16),
              TextField(
                  autofocus: true,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: l10n.googleCode),
                  onChanged: (v) => code = v.trim()),
            ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l10n.closeAction)),
          FilledButton(
              onPressed: () {
                if (code.isNotEmpty) Navigator.pop(dialog, true);
              },
              child: Text(action)),
        ],
      ),
    );
    if (!current || confirmed != true) return null;
    return MobileApi.instance.changeGoogleLink(
        code: code,
        revision: before.revision,
        idToken: identity?.idToken,
        scope: scope);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final email = status?.email;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PreferenceRow(
        title: l10n.googleAccount,
        subtitle: email ?? l10n.googleOptional,
        trailing: busy
            ? const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : TextButton(
                onPressed: status == null
                    ? () => _run(MobileApi.instance.googleLinkStatus)
                    : () => _run(() => _change(false)),
                child: Text(status == null
                    ? l10n.retry
                    : email == null
                        ? l10n.googleLink
                        : l10n.googleReplace),
              ),
      ),
      if (problem != null)
        Text(l10n.googleProblem(problem!),
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      if (email != null)
        Align(
            alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: busy ? null : () => _run(() => _change(true)),
                child: Text(l10n.googleRemove))),
    ]);
  }
}
