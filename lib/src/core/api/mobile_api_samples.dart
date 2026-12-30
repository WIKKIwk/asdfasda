part of 'mobile_api.dart';

// Only legacy labels end at the row number. Preserve the complete token
// returned by the server for scanning, reprinting and post-restore lookups.
bool _validSampleQr(String prefix, String id, String qr) {
  if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id)) return false;
  final number = '$prefix-$id';
  return qr == number ||
      (qr.startsWith('$number-') &&
          RegExp(r'^[0-9A-F]{32}$').hasMatch(qr.substring(number.length + 1)));
}

String newSampleRequestId() {
  final random = waste_math.Random.secure();
  return base64UrlEncode(List.generate(18, (_) => random.nextInt(256)));
}

extension _SampleRequests on MobileApi {
  Future<Map<String, dynamic>> _sampleRequest(String path,
      {Map<String, String>? query, Map<String, String>? payload}) async {
    final scope = currentSessionReadScope();
    final uri = Uri.parse('${MobileApi.baseUrl}/v1/mobile/$path')
        .replace(queryParameters: query);
    void checkScope() {
      if (scope != currentSessionReadScope() ||
          AppSession.instance.isTestModeSession) {
        throw StateError('Akkaunt o‘zgardi');
      }
    }

    final response = await _sendAuthorized(() {
      checkScope();
      final headers = _headers(requireToken());
      return payload == null
          ? _get(uri, headers: headers)
          : _post(uri,
              headers: headers..['Content-Type'] = 'application/json',
              body: jsonEncode(payload),
              invalidatesSnapshots: false);
    });
    checkScope();
    if (response.statusCode != 200) {
      throw MobileApiException(
          code: path.startsWith('otk/')
              ? 'otk_request_failed'
              : 'qolip_sample_failed',
          statusCode: response.statusCode,
          message: switch (response.statusCode) {
            403 => 'Andozalar uchun ruxsat yo‘q',
            404 when path.startsWith('qolip/') =>
              'Andoza yoki mahsulot topilmadi',
            409 when path.startsWith('qolip/') => 'Andoza ma’lumoti o‘zgardi',
            404 => 'QR yoki buyurtma topilmadi',
            409 => 'Bosqich o‘zgargan. Buyurtmani qayta tanlang.',
            _ => 'So‘rov bajarilmadi. Qayta urinib ko‘ring.',
          });
    }
    final data = await decodeJsonPayload(response.body);
    checkScope();
    return data as Map<String, dynamic>;
  }
}
