part of '../mobile_api.dart';

class OtkSample {
  OtkSample.fromJson(Map<String, dynamic> data)
      : id = data['id'] as String,
        qr = data['qr'] as String,
        orderId = data['order_id'] as String,
        title = data['title'] as String,
        number = [
          data['document_order_number'],
          data['order_number'],
          data['code'],
          data['order_id']
        ].whereType<String>().firstWhere((s) => s.trim().isNotEmpty),
        stageId = data['stage_node_id'] as String,
        stage = data['stage'] as String,
        operation = data['operation'] as String? ?? '',
        apparatusId = data['apparatus'] as String,
        apparatus =
            data['apparatus_name'] as String? ?? data['stage'] as String,
        actor = data['actor'] as String,
        worker = data['source']?['worker'] as String? ?? '',
        rollQr = data['roll_qr'] as String? ?? '',
        createdAt = data['created_at'] as int {
    if (!_validSampleQr('OTK', id, qr) || orderId.isEmpty || stageId.isEmpty) {
      throw const FormatException('Andoza ma’lumoti noto‘g‘ri');
    }
  }
  final String id,
      qr,
      orderId,
      title,
      number,
      stageId,
      stage,
      operation,
      apparatusId,
      apparatus,
      actor,
      worker,
      rollQr;
  final int createdAt;
}

ProductionMapSaved _otkOrder(Map<String, dynamic> data) {
  final map = ProductionMapDefinition.fromJson(data);
  return ProductionMapSaved(
      map: map,
      program: ProductionMapProgram(
          mapId: map.id, productCode: map.productCode, operations: const []),
      documentOrderNumber: data['document_order_number'] as String? ?? '');
}

typedef OtkLookup = ({
  OtkSample? sample,
  ProductionMapSaved? order,
  String stageId,
  String apparatus
});
typedef OtkOrders = ({
  List<ProductionMapSaved> orders,
  Map<String, String> machines,
  Map<String, int> sampleCounts,
  bool more
});

String newOtkRequestId() => newSampleRequestId();

extension MobileApiOtk on MobileApi {
  Future<OtkOrders> otkOrders(
      {String query = '',
      String apparatus = '',
      int offset = 0,
      bool withSamples = false}) async {
    final data = await _sampleRequest('otk/orders', query: {
      'q': query,
      'apparatus': apparatus,
      'offset': '$offset',
      if (withSamples) 'with_samples': 'true',
    });
    final rows = (data['orders'] as List).cast<Map<String, dynamic>>();
    final counts = <String, int>{};
    if (withSamples) {
      for (final row in rows) {
        final id = row['id'] as String;
        final count = row['sample_count'] as int;
        if (id.trim().isEmpty || count < 1 || counts.containsKey(id)) {
          throw const FormatException('Andozalar soni yoki buyurtma mos emas');
        }
        counts[id] = count;
      }
    }
    return (
      orders: rows.map(_otkOrder).toList(),
      sampleCounts: counts,
      machines: Map<String, String>.from(data['machines'] as Map),
      more: data['more'] == true
    );
  }

  Future<({List<OtkSample> samples, bool more})> otkSamples(
      {String orderId = '', String before = '0'}) async {
    final data = await _sampleRequest('otk/samples',
        query: {'order_id': orderId, 'before': before});
    final rows = (data['samples'] as List)
        .cast<Map<String, dynamic>>()
        .map(OtkSample.fromJson)
        .toList();
    if (orderId.isNotEmpty && rows.any((row) => row.orderId != orderId)) {
      throw const FormatException('Buyurtma mos emas');
    }
    return (samples: rows, more: data['more'] == true);
  }

  Future<OtkLookup> otkLookup(String qr) async {
    final data = await _sampleRequest('otk/lookup', query: {'qr': qr});
    if (data['sample'] case final Map<String, dynamic> raw) {
      final sample = OtkSample.fromJson(raw);
      if (sample.qr != qr) throw const FormatException('QR mos emas');
      return (sample: sample, order: null, stageId: '', apparatus: '');
    }
    final order = _otkOrder(data['order'] as Map<String, dynamic>);
    final source = data['source'] as Map<String, dynamic>;
    if (source['order_id'] != order.map.id) {
      throw const FormatException('Buyurtma mos emas');
    }
    return (
      sample: null,
      order: order,
      stageId: source['stage_node_id'] as String,
      apparatus: source['apparatus'] as String
    );
  }

  Future<OtkSample> createOtkSample(
      {required String requestId,
      required String orderId,
      required String stageId,
      required String apparatus,
      String rollQr = ''}) async {
    final initialScope = currentSessionReadScope();
    if (await TestModeController.instance.isEnabled() ||
        initialScope != currentSessionReadScope()) {
      throw StateError('Sinov rejimi');
    }
    final sample = OtkSample.fromJson(await _sampleRequest('otk/samples', payload: {
      'request_id': requestId,
      'order_id': orderId,
      'stage_node_id': stageId,
      'apparatus': apparatus,
      'roll_qr': rollQr,
    }));
    if (sample.orderId != orderId ||
        sample.stageId != stageId ||
        sample.apparatusId != apparatus ||
        sample.rollQr != rollQr) {
      throw const FormatException('Andoza manbasi mos emas');
    }
    return sample;
  }
}
