import '../../../../core/api/mobile_api.dart';

class WipHistoryInput {
  const WipHistoryInput(this.id, this.qr, this.apparatus, this.netUnits);

  final String id, qr, apparatus;
  final int? netUnits;
}

class WipHistoryGroup {
  final inputs = <String, WipHistoryInput>{};
  final indices = <int>[];

  int? get inputUnits {
    var total = 0;
    for (final input in inputs.values) {
      final units = input.netUnits;
      if (units == null) return null;
      total += units;
    }
    return total;
  }
}

List<WipHistoryInput> _inputs(AdminProgressBatch batch) {
  final payload = batch.payloadJson;
  if (payload['origin'] == 'layer_remainder') return const [];
  final weights = payload['history_input_net_kg'];
  WipHistoryInput input(String id, [Map? link]) {
    final kg = weights is Map ? weights[id] : null;
    return WipHistoryInput(
      id,
      link?['input_qr_payload']?.toString().trim() ?? '',
      link?['source_apparatus']?.toString().trim() ?? '',
      kg is num && kg.isFinite && kg >= 0 && kg < 1e12
          ? (kg * 1000000).round()
          : null,
    );
  }

  final links = payload['source_input_links'];
  if (links is List) {
    final result = <WipHistoryInput>[];
    for (final link in links.whereType<Map>()) {
      final id = link['input_batch_id'];
      if (id is String && id.trim().isNotEmpty) {
        result.add(input(id.trim(), link));
      }
    }
    if (result.isNotEmpty) return result;
  }
  final parent = batch.parentBatchId.trim();
  return parent.isEmpty ? const [] : [input(parent)];
}

/// One order and producer, oldest output first. A splice connects its inputs
/// even when the output linking them arrives on another page. A shared run
/// alone does not establish a link.
List<WipHistoryGroup> groupWipHistory(List<AdminProgressBatch> batches) {
  final sources = batches.map(_inputs).toList();
  final parents = List.generate(batches.length, (index) => index);
  int root(int index) {
    while (parents[index] != index) {
      parents[index] = parents[parents[index]];
      index = parents[index];
    }
    return index;
  }

  final owners = <String, int>{};
  for (final (index, inputs) in sources.indexed) {
    for (final input in inputs) {
      final owner = owners.putIfAbsent(input.id, () => index);
      parents[root(index)] = root(owner);
    }
  }

  final groups = <int, WipHistoryGroup>{};
  for (final (index, inputs) in sources.indexed) {
    final group = groups.putIfAbsent(root(index), WipHistoryGroup.new);
    group.indices.add(index);
    for (final input in inputs) {
      final old = group.inputs[input.id];
      group.inputs[input.id] = WipHistoryInput(
        input.id,
        input.qr.isNotEmpty ? input.qr : old?.qr ?? '',
        input.apparatus.isNotEmpty ? input.apparatus : old?.apparatus ?? '',
        input.netUnits ?? old?.netUnits,
      );
    }
  }
  return groups.values.toList()
    ..sort((a, b) => b.indices.last.compareTo(a.indices.last));
}
