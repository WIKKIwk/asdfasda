part of '../mobile_api.dart';

final _testWipAudit = <OpeningWipAuditEntry>[];

bool get canReadWipAudit {
  final session = AppSession.instance;
  return session.profile?.role == UserRole.admin &&
      session.can('admin.access') &&
      !session.inQadoq &&
      session.preparationWorkspace == null;
}

bool get canCancelOpeningWip {
  final session = AppSession.instance;
  return session.workspaceProfile?.isAdminOrBrigader == true &&
      session.canUseAdminComponents &&
      session.preparationWorkspace == null;
}

class OpeningWipAuditEntry {
  OpeningWipAuditEntry.fromJson(Map<String, dynamic> json)
      : sequence = json['sequence'] as int,
        createdAt = json['created_at'] as int,
        confirmed = json['confirmed'] == true,
        fields = Map.unmodifiable({
          for (final e in json.entries)
            if (e.value is String) e.key: e.value as String
        });
  final int sequence, createdAt;
  final bool confirmed;
  final Map<String, String> fields;
  String operator [](String name) => fields[name] ?? '';
}

extension OpeningWipAuditApi on MobileApi {
  Future<List<OpeningWipAuditEntry>> openingWipAudit({int? before}) async {
    final token = AppSession.instance.token;
    final owner = currentSessionReadScope();
    void check() {
      if (!canReadWipAudit ||
          currentSessionReadScope() != owner ||
          token != AppSession.instance.token) {
        throw const MobileApiException(
            code: 'session_scope_changed', message: '');
      }
    }

    check();
    final demo = await TestModeController.instance.isEnabled();
    check();
    if (demo) {
      return _testWipAudit
          .where((e) => before == null || e.sequence < before)
          .take(100)
          .toList();
    }
    final uri = Uri.parse(
            '${MobileApi.baseUrl}/v1/mobile/admin/production-maps/opening-wip/audit')
        .replace(
            queryParameters: before == null ? null : {'before': '$before'});
    final response = await _sendAuthorized(
        () => _get(uri, headers: _headers(requireToken())));
    check();
    if (response.statusCode != 200) {
      throw _adminProductionMapException(response, 'opening_wip_audit');
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return (data['records'] as List)
        .cast<Map<String, dynamic>>()
        .map(OpeningWipAuditEntry.fromJson)
        .toList();
  }

  Future<void> adminDeleteOpeningWipBatch({
    required AdminOpeningWipBatch batch,
    required String reason,
    required bool confirmed,
  }) async {
    final text = reason.trim();
    if (!confirmed ||
        text.isEmpty ||
        text.runes.length > 500 ||
        text.runes.any((c) => c < 32 || (c >= 127 && c <= 159)) ||
        batch.batchId.trim().isEmpty ||
        batch.qrPayload.trim().isEmpty ||
        batch.orderId.trim().isEmpty) {
      throw const MobileApiException(
          code: 'opening_wip_invalid_input', message: '');
    }
    final owner = currentSessionReadScope();
    final token = AppSession.instance.token;
    void check() {
      if (!canCancelOpeningWip ||
          currentSessionReadScope() != owner ||
          token != AppSession.instance.token) {
        throw const MobileApiException(
            code: 'session_scope_changed', message: '');
      }
    }

    check();
    final random = waste_math.Random.secure();
    final requestId =
        base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
    final demo = await TestModeController.instance.isEnabled();
    check();
    if (demo) {
      _testModeDeleteOpeningWipBatch(batch, text, requestId);
      return;
    }
    final device = await sessionDeviceHeaders();
    check();
    final uri = Uri.parse(
            '${MobileApi.baseUrl}/v1/mobile/admin/production-maps/opening-wip')
        .replace(queryParameters: {'batch_id': batch.batchId.trim()});
    // A timeout may mean that the server already committed. Never replay a
    // cancellation automatically, especially after switching or renewing a login.
    final response = await _delete(uri,
        headers: {
          ..._headers(requireToken()),
          ...device,
          'Content-Type': 'application/json; charset=utf-8',
          'Idempotency-Key': requestId,
        },
        body: jsonEncode({
          'order_id': batch.orderId.trim(),
          'qr_payload': batch.qrPayload.trim(),
          'confirmed': confirmed,
          'reason': text,
          'source': 'long_press',
        }));
    check();
    if (response.statusCode == 401 &&
        token != null &&
        AppSession.instance.profile?.role == UserRole.admin) {
      await _expireAdmin(token);
    }
    if (response.statusCode != 200) {
      throw _adminProductionMapException(response, 'opening_wip_delete');
    }
    final result =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final deleted = result['batch'];
    if (result['ok'] != true ||
        deleted is! Map ||
        deleted['batch_id'] != batch.batchId ||
        deleted['wip_status'] != 'void') {
      throw const MobileApiException(
          code: 'opening_wip_unconfirmed', message: '');
    }
  }
}
