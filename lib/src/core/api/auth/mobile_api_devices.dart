part of '../mobile_api.dart';

bool canManageDevices() {
  final session = AppSession.instance;
  return session.isLoggedIn &&
      session.profile?.role == UserRole.admin &&
      !session.isTestModeSession &&
      !session.inQadoq &&
      session.preparationWorkspace == null;
}

class DeviceSession {
  DeviceSession.fromJson(Map<String, dynamic> data)
      : sessionId = data['session_id'] as String,
        deviceId = data['device_id'] as String,
        current = data['current'] == true,
        name = data['name'] as String,
        model = data['model'] as String,
        os = data['os'] as String,
        version = data['app_version'] as String,
        ip = data['ip'] as String,
        createdAt =
            DateTime.tryParse(data['created_at'] as String? ?? '')?.toLocal(),
        lastActive =
            DateTime.tryParse(data['last_active'] as String? ?? '')?.toLocal();
  final String sessionId, deviceId, name, model, os, version, ip;
  final bool current;
  final DateTime? createdAt, lastActive;
}

extension MobileApiDevices on MobileApi {
  // Admin sessions are explicitly revocable. Never use a saved password or
  // silent Google sign-in to replace a rejected bearer.
  Future<void> _expireAdmin(String token) async {
    final session = AppSession.instance;
    final runtime = SavedAccountRuntime.instance;
    final scope = currentSessionReadScope();
    bool current() =>
        session.token == token &&
        session.profile?.role == UserRole.admin &&
        scope == currentSessionReadScope();
    if (!current()) return;
    if (!runtime.isInitialized) {
      final prefs = await SharedPreferences.getInstance();
      if (!current()) return;
      await prefs.remove(MobileApi._lastCodeKey);
      if (current()) await session.clear();
      return;
    }
    final store = runtime.store;
    try {
      await store.runAccountOperation(() async {
        if (!current()) return;
        final id = store.activeAccountId;
        if (id != null) {
          final saved = await store.sessionFor(id);
          if (!current() || saved != null && saved.token != token) return;
          await store.remove(id);
        }
        if (current()) await session.clear();
      });
    } on StateError {
      // A concurrent switch or expiry owns the active session.
      if (current() && !store.accountOperationInProgress) rethrow;
    }
  }

  Future<void> validateSavedAdmin(SavedAccountSession saved) async {
    final endpoint = saved.account.baseUrl;
    if (saved.account.profile.role != UserRole.admin ||
        saved.token.isEmpty ||
        ServerEndpointStore.normalize(endpoint) != endpoint) {
      throw StateError('Invalid admin session');
    }
    final response = await _get(Uri.parse('$endpoint/v1/mobile/me'),
        headers: {..._headers(saved.token), ...await sessionDeviceHeaders()});
    if (response.statusCode != 200 ||
        !_sameServerAccount(
            saved.account.profile,
            SessionProfile.fromJson(
                jsonDecode(response.body) as Map<String, dynamic>))) {
      throw const MobileApiException(
          code: 'admin_session_invalid', message: '');
    }
  }

  Future<List<DeviceSession>> deviceSessions(
      [Map<String, String>? command]) async {
    if (!canManageDevices()) throw StateError('Admin required');
    final token = requireToken();
    final scope = currentSessionReadScope();
    final uri = Uri.parse('${MobileApi.baseUrl}/v1/mobile/auth/devices');
    final headers = _headers(token);
    final response = command == null
        ? await _get(uri, headers: headers)
        : await _post(uri,
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(command),
            invalidatesSnapshots: false);
    if (token != AppSession.instance.token ||
        !canManageDevices() ||
        currentSessionReadScope() != scope) {
      throw const MobileApiException(
          code: 'session_scope_changed', message: '');
    }
    if (response.statusCode == 401) await _expireAdmin(token);
    if (response.statusCode != 200) {
      throw MobileApiException(
          code: 'device_sessions',
          message: '',
          statusCode: response.statusCode);
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['current_revoked'] == true) {
      await _expireAdmin(token);
      return const [];
    }
    return (data['sessions'] as List)
        .cast<Map<String, dynamic>>()
        .map(DeviceSession.fromJson)
        .toList();
  }
}
