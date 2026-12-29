part of '../mobile_api.dart';

class GoogleLinkStatus {
  const GoogleLinkStatus(this.email, this.revision);
  final String? email;
  final String? revision;

  factory GoogleLinkStatus.fromJson(Map<String, dynamic> json) {
    final email = json['email'] as String?;
    final revision = json['revision'] as String?;
    if (!json.containsKey('email') ||
        !json.containsKey('revision') ||
        (email != null && (email.trim().isEmpty || revision == null)) ||
        (revision != null && revision.isEmpty)) {
      throw const FormatException('Invalid Google link');
    }
    return GoogleLinkStatus(email, revision);
  }
}

typedef GoogleProfileChoice = ({String id, String name, UserRole role});

extension MobileApiGoogle on MobileApi {
  Future<void> _checkGoogleScope(String scope) async {
    if (await TestModeController.instance.isEnabled() ||
        !GoogleIdentity.trustedEndpoint ||
        scope != currentSessionReadScope()) {
      throw const MobileApiException(
          code: 'session_scope_changed', message: '');
    }
  }

  Map<String, dynamic> _googleResponse(http.Response response) {
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw MobileApiException(
          code: json['error'] as String? ?? 'google_failed',
          statusCode: response.statusCode,
          message: '');
    }
    return json;
  }

  Future<GoogleLinkStatus> googleLinkStatus() => _googleProfile(null);

  Future<GoogleLinkStatus> changeGoogleLink({
    required String code,
    required String? revision,
    required String? idToken,
    required String scope,
  }) async {
    if (code.trim().isEmpty ||
        (idToken == null && revision == null) ||
        (idToken != null && idToken.isEmpty)) {
      throw const FormatException('Invalid Google action');
    }
    final status = await _googleProfile({
      'action': idToken == null ? 'unlink' : 'link',
      'code': code.trim(),
      if (revision != null) 'revision': revision,
      if (idToken != null) 'id_token': idToken,
    }, expectedScope: scope);
    final runtime = SavedAccountRuntime.instance;
    if (runtime.isInitialized && runtime.store.activeAccountId != null) {
      final store = runtime.store;
      await store.runAccountOperation(() async {
        final active = store.activeAccountId;
        if (active == null) return;
        final saved = await store.sessionFor(active);
        if (saved == null ||
            saved.googleLinkId == null ||
            saved.account.baseUrl != MobileApi.baseUrl ||
            saved.token != AppSession.instance.token ||
            scope != currentSessionReadScope()) {
          return;
        }
        // A replacement rotates the selector. Unlink keeps the ERP session
        // until expiry without storing the code used for confirmation.
        await store.upsertAuthenticated(
          baseUrl: saved.account.baseUrl,
          profile: saved.account.profile,
          token: saved.token,
          phone: saved.phone,
          code: '',
          googleLinkId: status.revision,
          makeActive: false,
          lastUsedAt: saved.account.lastUsedAt,
        );
      });
    }
    return status;
  }

  Future<GoogleLinkStatus> _googleProfile(Map<String, String>? body,
      {String? expectedScope}) async {
    final scope = expectedScope ?? currentSessionReadScope();
    final uri = Uri.parse('${MobileApi.baseUrl}/v1/mobile/profile/google');
    final response = await _sendAuthorized(() async {
      await _checkGoogleScope(scope);
      final headers = _headers(requireToken());
      if (body == null) return _get(uri, headers: headers);
      return _put(uri,
          headers: headers..['Content-Type'] = 'application/json',
          body: jsonEncode(body));
    });
    await _checkGoogleScope(scope);
    return GoogleLinkStatus.fromJson(_googleResponse(response));
  }

  Future<AuthenticatedMobileAccount?> authenticateGoogle(
    String idToken, {
    required String scope,
    String? linkId,
    Future<String?> Function(List<GoogleProfileChoice>)? choose,
  }) async {
    if (idToken.isEmpty) throw const FormatException('Missing Google ID token');
    await _checkGoogleScope(scope);
    final response = await _post(
      Uri.parse('${MobileApi.baseUrl}/v1/mobile/auth/google'),
      headers: {'Content-Type': 'application/json', ...await sessionDeviceHeaders()},
      body: jsonEncode(
          {'id_token': idToken, if (linkId != null) 'link_id': linkId}),
    );
    await _checkGoogleScope(scope);
    final json = _googleResponse(response);
    if (json['profiles'] case final List profiles) {
      if (linkId != null ||
          choose == null ||
          profiles.length < 2 ||
          json.containsKey('token')) {
        throw const FormatException('Unexpected Google profile selection');
      }
      final options = profiles
          .map((p) => (
                id: p['link_id'] as String,
                name: p['name'] as String,
                role: userRoleFromJson(p['role'] as String),
              ))
          .toList(growable: false);
      final selected = await choose(options);
      if (selected == null) return null;
      if (!options.any((item) => item.id == selected && item.id.isNotEmpty)) {
        throw const FormatException('Unknown Google profile');
      }
      return authenticateGoogle(idToken, scope: scope, linkId: selected);
    }
    final returned = json['google_link_id'];
    if (returned is! String ||
        returned.isEmpty ||
        (linkId != null && linkId != returned)) {
      throw const FormatException('Unexpected Google link');
    }
    return _decodeLogin(response, googleLinkId: returned);
  }

  Future<AuthenticatedMobileAccount> refreshGoogleAccount(
      SavedAccountSession saved,
      {required bool interactive}) async {
    final scope = currentSessionReadScope();
    if (saved.account.baseUrl != MobileApi.baseUrl ||
        saved.googleLinkId == null) {
      throw const MobileApiException(
          code: 'session_scope_changed', message: '');
    }
    final token = await GoogleIdentity.select(interactive: interactive);
    final result = token == null
        ? null
        : await authenticateGoogle(token.idToken,
            scope: scope, linkId: saved.googleLinkId);
    if (result == null ||
        saved.account.profile.role != result.profile.role ||
        saved.account.profile.ref != result.profile.ref) {
      throw const MobileApiException(code: 'google_not_linked', message: '');
    }
    return result;
  }
}
