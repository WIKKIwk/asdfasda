import '../../../../core/api/mobile_api.dart';
import '../../../../core/formatters/date_time_formatters.dart';
import '../../../../core/formatters/quantity_formatters.dart';
import '../../../../core/localization/app_localizations.dart';

String? wipUsageText(AppLocalizations l10n, AdminWipUsage? usage) {
  if (usage == null) return null;
  final completed = usage.status == 'processed';
  String line(String key, String value) =>
      '${l10n.productionText('worker.qr.$key')} — $value';
  final operatorKey = completed
      ? 'usage_processed'
      : usage.otherWorker ? 'usage_other_worker' : 'usage_active';
  final lines = [
    if (usage.paused) l10n.productionText('worker.qr.usage_paused'),
    if (usage.workerName.isNotEmpty)
      line(operatorKey, usage.workerName),
    if (usage.apparatusName.isNotEmpty)
      line('usage_machine', usage.apparatusName),
    if (usage.atUnix > 0)
      line(completed ? 'usage_finished' : 'usage_linked',
          formatUnixSecondsLocalDateTime(usage.atUnix)),
  ];
  return lines.isEmpty ? null : lines.join('\n');
}

String withWipUsage(String message, AppLocalizations l10n, AdminWipUsage? usage) {
  final details = wipUsageText(l10n, usage);
  return details == null ? message : '$message\n\n$details';
}

String? wipUsageErrorText(MobileApiException error, AppLocalizations l10n) {
  if (error.code == 'opening_wip_void') {
    return _voidedOpeningWipText(error.diagnostics['opening_wip_void'], l10n);
  }
  final usage = AdminWipUsage.read(error.diagnostics);
  if (usage == null) return null;
  final expected = switch (error.code) {
    'progress_batch_already_used' => 'processed',
    'progress_batch_in_use' => 'in_use',
    'opening_wip_qr_mismatch' => usage.status,
    _ => '',
  };
  if (expected != usage.status) return null;
  return withWipUsage(
    l10n.productionText(expected == 'in_use'
        ? 'worker.error.wip_in_use'
        : 'worker.error.wip_used'),
    l10n,
    usage,
  );
}

String _voidedOpeningWipText(Object? detail, AppLocalizations l10n) {
  final lines = [l10n.productionText('worker.qr.roll_void')];
  if (detail is Map) {
    String read(String key) => detail[key] is String ? (detail[key] as String).trim() : '';
    void add(String key, String value) {
      if (value.isNotEmpty) lines.add('${l10n.productionText(key)} — $value');
    }

    final code = read('order_code');
    final id = read('order_id');
    add('worker.qr.report.order_number',
        code.isNotEmpty ? code : id.replaceFirst(RegExp(r'^zakaz-'), ''));
    add('worker.qr.report.product', read('product'));
    final meters = detail['finished_goods_meter'];
    final net = detail['net_kg'];
    if (meters is num && meters.isFinite && meters > 0) {
      add('worker.daily.field.length', formatQuantityWithUnit(meters.toDouble(), 'm',
          decimalPlaces: 3, trimTrailingZeros: true));
    }
    if (net is num && net.isFinite && net >= 0) {
      add('worker.wip.info.net_weight', formatQuantityWithUnit(net.toDouble(), 'kg',
          decimalPlaces: 6, trimTrailingZeros: true));
    }
    final time = detail['voided_at_unix'];
    if (time is int && time > 0 && time < 253402300800) {
      add('worker.qr.voided_at', formatUnixSecondsLocalDateTime(time));
    }
    final account = read('voided_by_display_name');
    final role = read('voided_by_role');
    if (account.isNotEmpty) {
      add('worker.qr.voided_by', role.isEmpty ? account : '$account ($role)');
    }
  }
  lines.add(l10n.productionText('worker.qr.void_contact'));
  return lines.join('\n');
}
