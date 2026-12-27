import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/features/production/logic/canonical_apparatus_display.dart';
import 'package:accord_mobile_v2/src/features/production/logic/worker/wip_history_groups.dart';
import 'package:accord_mobile_v2/src/features/shared/models/app_models.dart';
import 'package:flutter_test/flutter_test.dart';

AdminProgressBatch output(String id, List<String> inputs,
    {String parent = '', bool returned = false, String worker = ''}) {
  return AdminProgressBatch.fromJson({
    'batch_id': id,
    'session_id': 'same-run',
    'order_id': 'one-order',
    'worker_ref': worker,
    'worker_display_name': 'Umar',
    'apparatus': 'apparatus:default:asset-010',
    'parent_batch_id': parent,
    'payload_json': {
      if (returned) 'origin': 'layer_remainder',
      'source_input_links': [
        for (final source in inputs) {'input_batch_id': source},
      ],
      'history_input_net_kg': {'A': 10, 'B': 20.01, 'C': 5},
    },
  });
}

void main() {
  test('worker IDs distinguish names and filtering preserves the splice', () {
    final all = [
      output('a', ['A'], worker: '1'),
      output('bridge', ['A', 'B'], worker: '2'),
      output('legacy', [], worker: '1'),
      output('b', ['B'], worker: '1'),
      output('other', ['C'], worker: '2'),
    ];
    final view = WipHistoryView(all,
        worker: '1', groupWorkers: const {}, unknownWorker: 'Unknown');
    expect(view.workers, {'1': 'Umar (1)', '2': 'Umar (2)'});
    expect(view.originalIndices, [0, 2, 3]);
    expect(view.batches.map((b) => b.batchId), ['a', 'legacy', 'b']);
    expect(view.groups.first.inputs.keys, ['A', 'B']);
    expect(view.groups.first.indices, [0, 2]);
    expect(view.groups.last.indices, [1]);
    expect(view.groups.last.inputs, isEmpty);
  });


  test('current WIP location resolves the apparatus and preserves the suffix', () {
    const id = 'apparatus:default:asset-014';
    const catalog = [AdminApparatus(id: id, name: 'Rezka 5')];
    expect(workerWipLocationLabel('$id chiqim', catalog), 'Rezka 5 chiqim');
    expect(workerWipLocationLabel(id, catalog), 'Rezka 5');
    expect(workerWipLocationLabel('Ombor 2', catalog), 'Ombor 2');
    expect(workerWipLocationLabel('$id chiqim', const []), 'chiqim');
    expect(workerWipLocationLabel(id, const []), '—');
  });

  test(
      'a late splice joins existing groups without repeating any output or input weight',
      () {
    final groups = groupWipHistory([
      output('a', ['A']),
      output('bc', ['B', 'C']),
      output('c', ['C']),
      output('ab', ['A', 'B'], parent: 'D'),
      output('d', [], parent: 'D'),
    ]);
    expect(groups.map((group) => group.indices), [
      [4],
      [0, 1, 2, 3]
    ]);
    expect(groups.first.inputUnits, isNull);
    expect(groups.last.inputs.keys, ['A', 'B', 'C']);
    expect(groups.last.inputUnits, 35010000);
  });

  test('unknown sources and returned layers stay separate even in the same run',
      () {
    final groups = groupWipHistory([
      output('legacy', [], parent: 'A'),
      output('unknown', []),
      output('return', ['A'], parent: 'A', returned: true),
      output('linked', ['A']),
    ]);
    expect(groups.map((group) => group.indices), [
      [0, 3],
      [2],
      [1]
    ]);
    expect(groups.first.inputUnits, 10000000);
    expect(groups.skip(1).every((group) => group.inputs.isEmpty), isTrue);
  });
}
