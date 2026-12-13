// What is this file for?
// One row (or grid cell) for an installed app: lazy icon, label, version
// and category. Tapping opens the app; long-press shows its facts. Icons
// load one at a time here instead of travelling with the inventory data.

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_categories.dart';
import '../core/app_theme.dart';
import '../models/installed_app.dart';
import '../services/app_inventory_service.dart';
import 'app_button.dart';
import 'app_text.dart';

/// Shows one installed app with a lazily loaded icon.
class AppListTile extends StatelessWidget {
  const AppListTile({
    super.key,
    required this.app,
    required this.inventory,
    this.onTap,
    this.onLongPress,
  });

  /// The app to show.
  final InstalledApp app;

  /// Source of lazy icons (and nothing else heavy).
  final AppInventoryService inventory;

  /// Called when the tile is tapped (open the app).
  final VoidCallback? onTap;

  /// Called when the tile is long-pressed (show app info).
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = <String>[
      if (app.versionName.isNotEmpty) app.versionName,
      appCategoryLabel(app.categoryKey),
      if (app.isSystemApp) 'System app',
    ];
    return ListTile(
      leading: FutureBuilder(
        future: inventory.appIcon(app),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null && bytes.isNotEmpty) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                bytes,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) =>
                    const Icon(Icons.apps_rounded, size: 40),
              ),
            );
          }
          return const Icon(Icons.apps_rounded, size: 40);
        },
      ),
      title: AppText(
        app.label,
        role: AppTextRole.body,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: AppText(
        subtitleParts.join(' • '),
        role: AppTextRole.caption,
        useMutedColor: true,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}

/// Shows one app's facts in a simple dialog.
Future<void> showInstalledAppInfo(
  BuildContext context,
  InstalledApp app, {
  VoidCallback? onShowCapabilities,
}) async {
  String dateText(DateTime time) {
    if (time.year <= 1970) return 'Unknown';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${time.day} ${months[time.month - 1]} ${time.year}';
  }

  final sizeText = app.sizeBytes > 0
      ? 'about ${(app.sizeBytes / (1024 * 1024)).toStringAsFixed(0)} MB'
      : 'Unknown';
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      title: AppText(app.label, role: AppTextRole.title),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppText(
            [
              if (app.versionName.isNotEmpty) 'Version ${app.versionName}',
              'Installed ${dateText(app.firstInstallTime)}',
              'Last updated ${dateText(app.lastUpdateTime)}',
              'Size $sizeText',
              app.isSystemApp
                  ? 'Pre-installed system app'
                  : 'App you installed',
              appCategoryLabel(app.categoryKey),
              app.packageName,
            ].join('\n'),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.all(AppSpacing.medium),
      actions: [
        if (onShowCapabilities != null)
          AppButton(
            label: 'What can Jinn do?',
            expand: false,
            onPressed: () {
              Navigator.of(dialogContext).pop();
              onShowCapabilities();
            },
          ),
        AppButton(
          label: 'Close',
          expand: false,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
      ],
    ),
  );
}

/// Opens [app] and shows a short message when Android refuses.
Future<void> openInstalledApp(
  BuildContext context,
  AppInventoryService inventory,
  InstalledApp app,
) async {
  try {
    await inventory.openApp(app);
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${app.label} could not open: $error')),
    );
  }
}
