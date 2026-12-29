import '../../../../core/api/mobile_api.dart';
import '../../../../core/formatters/date_time_formatters.dart';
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
