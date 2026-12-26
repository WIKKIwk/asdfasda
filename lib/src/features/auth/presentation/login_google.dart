part of 'login_screen.dart';

class _GoogleLoginButton extends StatelessWidget {
  const _GoogleLoginButton({required this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xff1f1f1f),
        side: const BorderSide(color: Color(0xff747775)),
        minimumSize: const Size(0, 48),
      ),
      // Google's light button asset has 10 points of padding around the G.
      icon: ClipRect(
          child: Align(
              widthFactor: .55,
              heightFactor: .55,
              child: Image.asset('assets/icons/google_signin.png',
                  width: 40, height: 40, excludeFromSemantics: true))),
      label: Text(context.l10n.googleLogin),
    );
  }
}

extension _GoogleLogin on _LoginScreenState {
  Future<void> _googleLogin() async {
    if (loading) return;
    final scope = currentSessionReadScope();
    final endpoint = MobileApi.baseUrl;
    final l10n = context.l10n;
    _applyStateChange(() {
      loading = true;
      errorText = null;
    });
    bool current() =>
        mounted &&
        scope == currentSessionReadScope() &&
        ModalRoute.of(context)?.isCurrent == true;
    try {
      if (await TestModeController.instance.isEnabled() || !current()) return;
      final identity = await GoogleIdentity.select();
      if (identity == null || !current()) return;
      final result = await MobileApi.instance.authenticateGoogle(
        identity.idToken,
        scope: scope,
        choose: (profiles) async {
          if (!current()) return null;
          final choice = await showDialog<String>(
            context: context,
            builder: (dialog) => SimpleDialog(
              title: Text(l10n.googleChoose),
              children: [
                for (final profile in profiles)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, profile.id),
                    child: Text(
                        '${profile.name} · ${userRoleLabel(profile.role)}'),
                  )
              ],
            ),
          );
          return current() ? choice : null;
        },
      );
      if (result == null || !current()) return;
      await createRuntimeAccountSwitchController().addAndSwitch(
        baseUrl: endpoint,
        profile: result.profile,
        token: result.token,
        phone: result.profile.phone,
        code: '',
        googleLinkId: result.googleLinkId,
        werkaHomeBootstrap: result.werkaHome,
      );
      if (!mounted || AppSession.instance.token != result.token) return;
      _openPostLoginRoute(context,
          AppPreview.initialRouteOverride ?? AppSession.instance.homeRoute);
    } catch (error) {
      if (current()) {
        _applyStateChange(() {
          errorText =
              l10n.googleProblem(error is MobileApiException ? error.code : '');
        });
      }
    } finally {
      if (mounted) _applyStateChange(() => loading = false);
    }
  }
}
