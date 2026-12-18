import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

enum StatusBannerKind { info, success, error }

/// 轻量状态条，用于设备上线/离线、传输完成等一次性反馈。
class StatusBanner extends StatelessWidget {
  const StatusBanner({
    super.key,
    required this.message,
    this.kind = StatusBannerKind.info,
  });

  final String message;
  final StatusBannerKind kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    Color background;
    Color foreground;
    IconData icon;

    if (kind == StatusBannerKind.error) {
      background = scheme.errorContainer;
      foreground = scheme.onErrorContainer;
      icon = Icons.error_outline;
    } else if (kind == StatusBannerKind.success) {
      background = scheme.primaryContainer;
      foreground = scheme.onPrimaryContainer;
      icon = Icons.check_circle_outline;
    } else {
      background = scheme.surfaceContainerHighest;
      foreground = scheme.onSurfaceVariant;
      icon = Icons.info_outline;
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space12,
        vertical: AppTokens.space8,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: AppTokens.space8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
