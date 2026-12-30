part of '../mobile_api.dart';

class QolipSampleProduct {
  QolipSampleProduct.fromJson(Map<String, dynamic> data)
      : code = data['item_code'] as String,
        name = data['name'] as String,
        customer = data['customer'] as String,
        count = data['sample_count'] as int,
        lastSampleAt = data['last_sample_at'] as int,
        canCreate = data['can_create'] as bool,
        imageOrderId = data['order_image_order_id'] as String? ?? '',
        cover = data['cover_image_url'] as String? ?? '';
  final String code, name, customer, imageOrderId, cover;
  final int count, lastSampleAt;
  final bool canCreate;
}

class QolipSample {
  QolipSample.fromJson(Map<String, dynamic> data)
      : id = data['id'] as String,
        qr = data['qr'] as String,
        code = data['item_code'] as String,
        name = data['name'] as String,
        customer = data['customer'] as String,
        actor = data['actor'] as String,
        warehouse = data['warehouse'] as String,
        createdAt = data['created_at'] as int {
    if (!RegExp(r'^[1-9][0-9]*$').hasMatch(id) ||
        qr != 'QA-$id' ||
        code.trim().isEmpty ||
        warehouse.trim().isEmpty) {
      throw const FormatException('Andoza ma’lumoti noto‘g‘ri');
    }
  }
  final String id, qr, code, name, customer, actor, warehouse;
  final int createdAt;
}

extension MobileApiQolipSamples on MobileApi {
  Future<({List<QolipSampleProduct> items, List<String> warehouses, bool more})>
      qolipSampleProducts(
          {required String query,
          required bool history,
          required int offset}) async {
    final data = await _sampleRequest('qolip/samples/products',
        query: {'q': query, 'offset': '$offset', 'with_samples': '$history'});
    final items = (data['items'] as List)
        .cast<Map<String, dynamic>>()
        .map(QolipSampleProduct.fromJson)
        .toList();
    final more = data['more'] as bool;
    if (more && items.isEmpty) throw const FormatException('Sahifa bo‘sh');
    return (
      items: items,
      warehouses: (data['warehouses'] as List).cast<String>(),
      more: more
    );
  }

  Future<({List<QolipSample> samples, bool more})> qolipSamples(String code,
      {String before = '0'}) async {
    final data = await _sampleRequest('qolip/samples',
        query: {'item_code': code, 'before': before});
    final samples = (data['samples'] as List)
        .cast<Map<String, dynamic>>()
        .map(QolipSample.fromJson)
        .toList();
    final more = data['more'] as bool;
    if ((more && samples.isEmpty) ||
        samples.any((row) => row.code != code || row.id == before)) {
      throw const FormatException('Andoza tarixi mos emas');
    }
    return (samples: samples, more: more);
  }

  Future<QolipSample> lookupQolipSample(String qr) async {
    final row = QolipSample.fromJson(
        await _sampleRequest('qolip/samples/lookup', query: {'qr': qr}));
    if (row.qr != qr) throw const FormatException('Andoza QR mos emas');
    return row;
  }

  Future<QolipSample> createQolipSample(
      {required String code,
      required String warehouse,
      required String requestId}) async {
    final scope = currentSessionReadScope();
    if (await TestModeController.instance.isEnabled() ||
        scope != currentSessionReadScope()) {
      throw StateError('Akkaunt o‘zgardi yoki sinov rejimi');
    }
    final row = QolipSample.fromJson(await _sampleRequest('qolip/samples',
        payload: {
          'item_code': code,
          'warehouse': warehouse,
          'request_id': requestId
        }));
    if (row.code != code || row.warehouse != warehouse) {
      throw const FormatException('Andoza manbasi mos emas');
    }
    return row;
  }
}
