part of '../mobile_api.dart';

extension MobileApiRezkaNetSettings on MobileApi {
  Future<bool> rezkaNetStrict({bool? strict}) async {
    final scope = currentSessionReadScope();
    final uri = Uri.parse(
        '${MobileApi.baseUrl}/v1/mobile/admin/production-maps/rezka-net-settings');
    final response = await _sendAuthorized(() {
      if (scope != currentSessionReadScope() ||
          AppSession.instance.profile?.role != UserRole.admin) {
        throw const MobileApiException(code: 'forbidden', message: '');
      }
      final headers = _headers(requireToken());
      if (strict == null) return _get(uri, headers: headers);
      return _put(uri,
          headers: headers..['Content-Type'] = 'application/json',
          body: jsonEncode({'strict': strict}));
    });
    if (response.statusCode != 200) {
      throw _adminProductionMapException(response, 'rezka_net_settings');
    }
    final data = jsonDecode(response.body);
    if (scope != currentSessionReadScope() ||
        data is! Map || data['ok'] != true || data['strict'] is! bool ||
        (strict != null && strict != data['strict'])) {
      throw const MobileApiException(code: 'rezka_net_settings', message: '');
    }
    return data['strict'] as bool;
  }
}
