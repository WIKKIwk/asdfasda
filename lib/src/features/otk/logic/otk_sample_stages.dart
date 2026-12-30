import '../../../core/api/mobile_api.dart';
import '../../production/logic/production_map_chain.dart';
import '../../production/models/production_map_models.dart';

class OtkSampleStage {
  OtkSampleStage(this.key, this.label);

  final String key;
  final String label;
  final samples = <OtkSample>[];
}

/// Follow the work map, keeping separate visits to the same apparatus apart.
/// Only explicit alternatives of the same occurrence share a heading.
List<OtkSampleStage> otkSampleStages(
    ProductionMapDefinition map, List<OtkSample> samples) {
  final remaining = <(String, String), List<OtkSample>>{};
  for (final sample in samples) {
    remaining.putIfAbsent(
        (sample.stageId, sample.apparatusId), () => []).add(sample);
  }

  final nodes = {for (final node in map.nodes) node.id: node};
  final groups = <String, OtkSampleStage>{};
  for (final stage in productionMapLinearWorkStages(map)) {
    if (!stage.isApparatus) continue;
    final node = nodes[stage.nodeId]!;
    final alternative = node.alternativeGroupId.trim();
    final key = alternative.isEmpty ? 'node:${node.id}' : 'group:$alternative';
    final group = groups.putIfAbsent(
      key,
      () => OtkSampleStage(
          key, node.flexoLak ? 'Flexo lak' : node.alternativeGroupLabel.trim()),
    );
    final rows = remaining.remove((stage.nodeId, stage.apparatusId!));
    if (rows != null) group.samples.addAll(rows);
  }

  // A map can be edited or removed after sampling. Keep those QR labels accessible.
  return [
    for (final group in groups.values)
      if (group.samples.isNotEmpty) group,
    for (final rows in remaining.values)
      OtkSampleStage(
          'saved:${rows.first.stageId}:${rows.first.apparatusId}', '')
        ..samples.addAll(rows),
  ];
}
