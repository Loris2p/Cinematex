import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/services/app_update_service.dart';
import '../../../l10n/generated/app_localizations.dart';

/// D-pad-friendly dialog informing the user about an available or required
/// application update.
class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    super.key,
    required this.result,
    required this.onDismissOptional,
  });

  final AppUpdateCheckResult result;
  final VoidCallback onDismissOptional;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isRequired = result.severity == AppUpdateSeverity.required;
    final notes = result.notes?.trim();

    return PopScope(
      canPop: !isRequired,
      child: AlertDialog(
        icon: Icon(
          isRequired ? Icons.system_update_rounded : Icons.new_releases_rounded,
          color: isRequired
              ? theme.colorScheme.error
              : theme.colorScheme.primary,
          size: 32,
        ),
        title: Text(
          isRequired ? l10n.updateRequiredTitle : l10n.updateAvailableTitle,
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.updateVersionSummary(
                  formatDisplayVersion(result.currentVersion),
                  formatDisplayVersion(result.latestVersion),
                ),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (isRequired) ...[
                const SizedBox(height: 12),
                Text(
                  l10n.updateRequiredHint,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  notes,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (isRequired)
            FilledButton(
              autofocus: true,
              onPressed: () {
                unawaited(SystemNavigator.pop());
              },
              child: Text(l10n.exitAppConfirm),
            )
          else
            FilledButton(
              autofocus: true,
              onPressed: () {
                onDismissOptional();
                Navigator.of(context).pop();
              },
              child: Text(l10n.updateLaterButton),
            ),
        ],
      ),
    );
  }
}
