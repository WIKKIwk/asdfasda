import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/native_bluetooth_printer.dart';
import 'package:accord_mobile_v2/src/core/print_service.dart';
import 'package:accord_mobile_v2/src/core/print_transport.dart';
import 'package:accord_mobile_v2/src/features/otk/presentation/otk_history.dart';
import 'package:accord_mobile_v2/src/features/qolip/presentation/qolip_samples_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('accord/bluetooth_printer');
  const printer = BluetoothPrinterProfile(name: 'XP-P323B', address: 'test');
  const suffix = '-23EA1782B7084B41942AD03668677177';
  for (final paper in SamplePaper.values) {
    for (final prefix in ['OTK', 'QA']) {
      test('$prefix fits ${paper.caption} with legacy and long QR codes',
          () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        late Map payload;
        messenger.setMockMethodCallHandler(channel, (call) async {
          payload = call.arguments as Map;
          return {'ok': true};
        });
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        for (final id in ['2', '158', '9223372036854775807']) {
          final qr = '$prefix-$id${id == '2' ? '' : suffix}';
          final stress = id.length > 3;
          final name = stress ? 'Шоколад ' * 50 + 'X' * 112 : 'Paket';
          final data = {
            'id': id,
            'qr': qr,
            'actor': 'Akmal',
            'created_at': 1700000000,
          };
          final label = prefix == 'OTK'
              ? otkLabel(
                  OtkSample.fromJson({
                    ...data,
                    'title': name,
                    'order_id': 'zakaz-1',
                    'order_number': '0042',
                    'stage_node_id': 'n1',
                    'stage': 'Bosma',
                    'apparatus': 'a1',
                    'apparatus_name': 'Bosma 8',
                    'source': {'worker': 'Ali'},
                  }),
                  printer.printer,
                  printer.printMode,
                  paper)
              : qolipSampleLabel(
                  QolipSample.fromJson({
                    ...data,
                    'name': name,
                    'item_code': 'TM-22',
                    'warehouse': 'A',
                    'customer': 'Bayram',
                  }),
                  printer.printer,
                  printer.printMode,
                  paper);
          await PrintService.printRps(label,
              bluetoothPrinter: printer,
              transport: PrintTransport.bluetooth,
              bluetoothQrCode: true);
          expect(payload['label_kind'], paper.kind);
          expect(payload['epc'], qr);
          expect(payload.containsKey('material_data_matrix'), isFalse);
          final lines = (payload['progress_lines'] as List).cast<Map>();
          final text = lines.map((line) => line['text']).join(' ');
          expect(lines.first['text'], endsWith('#$id'));
          expect(text, contains(prefix == 'QA' ? 'TM-22' : '0042'));
          expect(text, contains('AKMAL'));
          expect(text, contains('SANA:'));
          if (stress) {
            expect(text, contains('SHOKOLAD'));
            expect(text, contains('...'));
          } else {
            expect(lines.first['font'], 'large');
            expect(lines.last['font'], isNot('small'));
          }
          var end = 12;
          for (final line in lines) {
            final y = line['y'] as int;
            final width =
                (line['text'] as String).length * (line['char_width'] as int);
            expect(y, greaterThanOrEqualTo(end));
            expect(
                width + 1, lessThanOrEqualTo(paper.width - paper.margin * 2));
            end = y +
                const {'large': 24, 'medium': 20, 'small': 12}[line['font']]!;
          }
          expect(payload['progress_code_y'], end);
          final footer =
              (qr.length / ((paper.width - 2 * paper.margin - 1) ~/ 8)).ceil() *
                  16;
          // The longest sample QR is version 5-H (37 modules) plus quiet zone.
          expect(end + (37 + 8) * 4 + footer + 12,
              lessThanOrEqualTo(paper.height));
        }
      });
    }
  }
}
