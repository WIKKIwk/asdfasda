import 'package:material_ui/material_ui.dart';

import '../../../../core/localization/app_localizations.dart';

Future<void> showWipScanGuidanceDialog(BuildContext context, String message) {
  final l10n = context.l10n;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const ValueKey('production-wip-guidance-dialog'),
      scrollable: true,
      title: Text(l10n.productionText('worker.qr.guidance.title')),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(l10n.productionText('worker.action.close')),
        ),
      ],
    ),
  );
}
