part of '../native_bluetooth_printer.dart';

/// XP-P323B stock at 8 dots/mm. Each kind selects the matching calibrated
/// paper size and reference offset in both native drivers.
enum SamplePaper {
  standard('sample', 56, 60, 24),
  compact('sample_compact', 70, 50, 12);

  const SamplePaper(this.kind, this.widthMm, this.heightMm, this.margin);
  final String kind;
  final int widthMm, heightMm, margin;

  int get width => widthMm * 8;
  int get height => heightMm * 8;
  String get caption => '$widthMm × $heightMm mm';
}

void _layoutSample(
    Map<String, Object> payload, SamplePaper paper, List<String> fields) {
  // Allow one extra dot for bold text. Reserve four blank modules around
  // the QR and room for the complete code in the footer, even for bigint IDs.
  final usable = paper.width - 2 * paper.margin - 1;
  final qr = payload['epc'] as String;
  final footerRows = (qr.length / (usable ~/ 8)).ceil();
  final textLimit =
      (paper.height - 12 - footerRows * 16 - 45 * 4).clamp(0, 240);
  final heading = fields.first;
  final largeHeading = heading.length * 16 <= usable;
  final body = fields.skip(1).where((field) => field.isNotEmpty).toList();
  for (final style in const [
    (font: 'large', width: 16, height: 24),
    (font: 'medium', width: 16, height: 20),
    (font: 'small', width: 8, height: 12),
  ]) {
    final columns = usable ~/ style.width;
    final rows = body.map((s) => _wrapBluetoothLabelText(s, columns)).toList();
    final compact = paper == SamplePaper.compact;
    final top = largeHeading ? (compact ? 40 : 46) : 34;
    final gap = compact ? 2 : 4;
    final capacity =
        (textLimit - top - (body.length - 1) * gap) ~/ style.height;
    var count = rows.fold<int>(0, (n, lines) => n + lines.length);
    if (count > capacity && style.font != 'small') continue;
    // Keep every field visible. Only shorten the longest values after
    // trying all supported font sizes, never the QR or heading.
    while (count > capacity) {
      final longest = rows.reduce((a, b) => a.length > b.length ? a : b);
      if (longest.length <= 1) throw StateError('Andoza yorliqqa sig‘madi');
      longest.removeLast();
      final end = longest.last;
      longest.last =
          '${end.length > columns - 3 ? end.substring(0, columns - 3) : end}...';
      count--;
    }
    final output = <Map<String, Object>>[
      {
        'text': heading,
        'y': 12,
        'font': largeHeading ? 'large' : 'small',
        'char_width': largeHeading ? 16 : 8
      },
    ];
    var y = top;
    for (final lines in rows) {
      for (final line in lines) {
        output.add({
          'text': line,
          'y': y,
          'font': style.font,
          'char_width': style.width
        });
        y += style.height;
      }
      y += gap;
    }
    payload['progress_lines'] = output;
    payload['progress_code_y'] = y - gap;
    return;
  }
}
