import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../network/server_endpoint_store.dart';

/// Google tokens are only meant for the backend selected at build time.
abstract final class GoogleIdentity {
  static const webClient = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const iosClient = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static Future<void>? _initialization;
  static bool _busy = false;

  static bool get trustedEndpoint =>
      ServerEndpointStore.instance.baseUrl ==
      ServerEndpointStore.normalize(ServerEndpointStore.compiledBaseUrl);

  static bool get enabled =>
      !kIsWeb &&
      trustedEndpoint &&
      webClient.endsWith('.apps.googleusercontent.com') &&
      (defaultTargetPlatform == TargetPlatform.android ||
          (defaultTargetPlatform == TargetPlatform.iOS &&
              iosClient.endsWith('.apps.googleusercontent.com')));

  static Future<({String email, String idToken})?> select(
      {bool interactive = true}) async {
    if (!enabled || _busy) return null;
    _busy = true;
    try {
      final sdk = GoogleSignIn.instance;
      await (_initialization ??= sdk.initialize(
        clientId:
            defaultTargetPlatform == TargetPlatform.iOS ? iosClient : null,
        serverClientId: webClient,
      ));
      final GoogleSignInAccount? account;
      if (interactive) {
        // A shared device must offer an account choice on each explicit sign-in.
        await sdk.signOut();
        account = await sdk.authenticate();
      } else {
        account = await sdk.attemptLightweightAuthentication();
      }
      final token = account?.authentication.idToken;
      if (account != null && (token == null || token.isEmpty)) {
        throw StateError('Missing Google ID token');
      }
      return account == null ? null : (email: account.email, idToken: token!);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    } finally {
      _busy = false;
    }
  }
}
