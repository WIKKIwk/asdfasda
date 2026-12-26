part of 'profile_screen.dart';

extension _ProfileCredentials on _ProfileScreenState {
  Future<void> _editCredentials() async {
    if (!canChangeCredentials()) return;
    final owner = profile;
    final scope = currentSessionReadScope();
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CredentialsDialog(profile: owner, scope: scope),
    );
    if (!mounted || result != true || scope != currentSessionReadScope()) {
      return;
    }
    _applyStateChange(() {});
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.settingsSaved)));
  }
}

class _CredentialsDialog extends StatefulWidget {
  const _CredentialsDialog({required this.profile, required this.scope});
  final SessionProfile profile;
  final String scope;
  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  late final phone = TextEditingController(text: widget.profile.phone);
  late final prefix = employeeCodePrefix(widget.profile.role)!;
  final current = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    phone.dispose();
    current.dispose();
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    if (password.text != confirmation.text) {
      setState(() => error = 'password_mismatch');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await MobileApi.instance.changeCredentials(
        scope: widget.scope,
        code: current.text,
        phone: phone.text,
        newCode: password.text.isEmpty ? null : prefix + password.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is MobileApiException ? e.code : 'credentials_unknown';
        });
      }
    }
  }

  Widget field(String name, String label, TextEditingController controller,
      {bool suffix = false}) {
    final secret = controller != phone;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: ValueKey('credentials-$name'),
        controller: controller,
        enabled: !busy,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: false,
        textDirection: TextDirection.ltr,
        keyboardType: secret ? TextInputType.number : TextInputType.phone,
        inputFormatters:
            secret ? [FilteringTextInputFormatter.digitsOnly] : null,
        textInputAction: controller == confirmation
            ? TextInputAction.done
            : TextInputAction.next,
        decoration: InputDecoration(
            labelText: label,
            prefixIcon:
                suffix ? Center(widthFactor: 1, child: Text(prefix)) : null),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(l10n.credentialsTitle),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              field('phone', l10n.phoneLabel, phone),
              field('current', l10n.currentPassword, current),
              Text(l10n.credentialsHint(prefix),
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              field('new', l10n.newPassword, password, suffix: true),
              field('confirm', l10n.confirmPassword, confirmation,
                  suffix: true),
              Text(l10n.credentialsNotice, style: theme.textTheme.bodySmall),
              if (error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(l10n.credentialProblem(error!),
                        style: TextStyle(color: theme.colorScheme.error))),
            ]),
        actions: [
          TextButton(
              onPressed: busy ? null : () => Navigator.pop(context, false),
              child: Text(l10n.closeAction)),
          FilledButton(
              key: const ValueKey('credentials-save'),
              onPressed: busy ? null : save,
              child: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(l10n.save)),
        ],
      ),
    );
  }
}
