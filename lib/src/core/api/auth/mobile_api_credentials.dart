part of '../mobile_api.dart';

String? employeeCodePrefix(UserRole role) => switch (role) {
      UserRole.aparatchi => '40',
      UserRole.qolipchi => '50',
      UserRole.boyoqchi => '80',
      UserRole.tayyorlovMasteri => '90',
      UserRole.homashyoRezkachi => '91',
      UserRole.salesManager => '92',
      UserRole.brigader => '93',
      UserRole.rezkaMaster => '94',
      UserRole.metalayzer => '95',
      UserRole.otk => '89',
      UserRole.chiqindiQabulchi => '96',
      UserRole.tayyorlovIshchisi => '97',
      UserRole.director => '98',
      UserRole.hr => '99',
      _ => null,
    };

bool canChangeCredentials() {
  final session = AppSession.instance;
  final profile = session.profile;
  return profile != null &&
      !session.isTestModeSession &&
      !session.inQadoq &&
      session.preparationWorkspace == null &&
      employeeCodePrefix(profile.role) != null;
}

String? _loginPhone(String raw) {
  final clean = raw.trim().replaceAll(RegExp(r'[ ()-]'), '');
  if (!RegExp(r'^\+?[0-9]{9,12}$').hasMatch(clean)) return null;
  final digits = clean.replaceFirst('+', '');
  final phone = clean.length == 9 ? '+998$digits' : '+$digits';
  return phone.startsWith('+998') && phone.length != 13 ? null : phone;
}

extension MobileApiCredentials on MobileApi {
  Future<void> changeCredentials({
    required String scope,
    required String code,
    String? phone,
    String? newCode,
  }) async {
    Never fail(String reason) =>
        throw MobileApiException(code: reason, message: '');
    final session = AppSession.instance;
    final runtime = SavedAccountRuntime.instance;
    final token = session.token;
    final profile = session.profile;
    if (profile == null ||
        token == null ||
        token.isEmpty ||
        !canChangeCredentials() ||
        runtime.hasInitializationFailure ||
        scope != currentSessionReadScope()) {
      fail('session_scope_changed');
    }
    final oldPhone = _loginPhone(profile.phone);
    final updatedPhone = phone == null ? oldPhone : _loginPhone(phone);
    if (updatedPhone == null) fail('invalid_phone');
    final current = code.trim();
    final prefix = employeeCodePrefix(profile.role)!;
    if (!current.startsWith(prefix)) fail('current_code_invalid');
    if (newCode != null &&
        (!newCode.startsWith(prefix) ||
            newCode == current ||
            !RegExp(r'^[0-9]{8,18}$').hasMatch(newCode))) {
      fail('invalid_new_code');
    }
    if (updatedPhone == oldPhone && newCode == null) fail('no_change');
    final store = runtime.isInitialized ? runtime.store : null;
    final base = MobileApi.baseUrl;
    void checkScope() {
      if (scope != currentSessionReadScope() ||
          session.token != token ||
          !canChangeCredentials() ||
          base != MobileApi.baseUrl ||
          store != (runtime.isInitialized ? runtime.store : null)) {
        fail('session_scope_changed');
      }
    }

    Future<void> save() async {
      final active = store?.activeAccountId;
      final saved = active == null ? null : await store!.sessionFor(active);
      if (store != null &&
          (saved == null ||
              saved.token != token ||
              saved.account.profile.ref != profile.ref ||
              saved.account.profile.role != profile.role ||
              saved.account.baseUrl != base)) {
        fail('session_scope_changed');
      }
      if (await TestModeController.instance.isEnabled()) {
        fail('session_scope_changed');
      }
      checkScope();
      // The server rotates the token. A lost response must never replay this write.
      final http.Response response;
      try {
        response = await _put(Uri.parse('$base/v1/mobile/profile/credentials'),
            headers: _headers(token)..['Content-Type'] = 'application/json',
            body: jsonEncode({
              'code': current,
              if (updatedPhone != oldPhone) 'phone': updatedPhone,
              if (newCode != null) 'new_code': newCode,
            }));
      } catch (_) {
        fail('credentials_unknown');
      }
      checkScope();
      if (response.statusCode != 200) {
        if (response.statusCode == 429) fail('too_many');
        if (response.statusCode == 401) fail('session_scope_changed');
        String? reason;
        try {
          reason = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)['error']
              as String?;
        } on Object {
          fail('credentials_unknown');
        }
        fail(reason ?? 'credentials_unknown');
      }
      try {
        final result = _decodeLogin(response);
        if (result.profile.ref != profile.ref ||
            result.profile.role != profile.role ||
            _loginPhone(result.profile.phone) != updatedPhone) {
          fail('credentials_unknown');
        }
        if (store != null) {
          await store.upsertAuthenticated(
            baseUrl: base,
            profile: result.profile,
            token: result.token,
            phone: updatedPhone,
            code: newCode ?? current,
            googleLinkId: saved?.googleLinkId,
            makeActive: true,
          );
        } else {
          await _storeLoginCredentials(
              phone: updatedPhone, code: newCode ?? current);
        }
        checkScope();
        await session.setSession(token: result.token, profile: result.profile);
      } on MobileApiException {
        rethrow;
      } catch (_) {
        fail('credentials_saved_sign_in');
      }
    }

    if (store != null) {
      await store.runAccountOperation(save);
    } else {
      await save();
    }
  }
}
