import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// 空列表占位。文案直接告诉用户“接下来该做什么”，而不是只显示“暂无数据”。
class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    this.title = '正在查找同网段设备…',
    this.subtitle = '请确认对方已打开本工具，并处于同一局域网',
    this.icon = Icons.wifi_tethering,
  });

  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space16,
        vertical: AppTokens.space24,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      child: Column(
        children: <Widget>[
          Icon(icon, size: 28, color: scheme.outline),
          const SizedBox(height: AppTokens.space12),
          Text(title, style: theme.textTheme.titleSmall),
          const SizedBox(height: AppTokens.space4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
