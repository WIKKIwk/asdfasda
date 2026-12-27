import '../../../../core/api/mobile_api.dart';

class WipHistoryInput {
  const WipHistoryInput(this.id, this.qr, this.netUnits);

  final String id, qr;
  final int? netUnits;
}

class WipHistoryGroup {
  final inputs = <String, WipHistoryInput>{};
  final indices = <int>[];
  final workerIds = <String>{};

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

/// Build the splice groups before filtering. A different worker may have
/// recorded the only output linking two input rolls.
class WipHistoryView {
  WipHistoryView(
    List<AdminProgressBatch> all, {
    required String? worker,
    required Map<String, String> groupWorkers,
    required String unknownWorker,
  }) {
    final ids = <String>[];
    for (final batch in all) {
      final name = batch.workerDisplayName.trim().isNotEmpty
          ? batch.workerDisplayName.trim()
          : batch.executorName.trim();
      final ref = batch.workerRef.trim();
      final id = ref.isEmpty ? 'name:$name' : ref;
      ids.add(id);
      if (name.isNotEmpty) workers[id] = name;
      workers.putIfAbsent(id, () => unknownWorker);
    }

    final counts = <String, int>{};
    for (final name in workers.values) {
      counts[name] = (counts[name] ?? 0) + 1;
    }
    final numbers = <String, int>{};
    workers.updateAll((id, name) {
      if (counts[name] == 1) return name;
      final number = numbers.update(name, (n) => n + 1, ifAbsent: () => 1);
      return '$name ($number)';
    });

    final visible = List<WipHistoryGroup?>.filled(all.length, null);
    for (final group in groupWipHistory(all)) {
      final selected = worker ?? groupWorkers[group.inputs.keys.firstOrNull];
      for (final index in group.indices) {
        final id = ids[index];
        group.workerIds.add(id);
        if (selected == null || selected == id) visible[index] = group;
      }
      group.indices.clear();
    }

    // The QR search uses positions in the visible list. Roll numbers keep
    // their original positions even after a worker is selected.
    for (final (index, group) in visible.indexed) {
      if (group == null) continue;
      group.indices.add(batches.length);
      originalIndices.add(index);
      batches.add(all[index]);
    }
    groups.addAll(visible.reversed.whereType<WipHistoryGroup>().toSet());
  }

  final workers = <String, String>{};
  final batches = <AdminProgressBatch>[];
  final groups = <WipHistoryGroup>[];
  final originalIndices = <int>[];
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
        input.netUnits ?? old?.netUnits,
      );
    }
  }
  return groups.values.toList()
    ..sort((a, b) => b.indices.last.compareTo(a.indices.last));
}
