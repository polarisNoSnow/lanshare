import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';

/// 接收前必须先拿到用户明确同意，因此不可点击遮罩关闭。
///
/// [saveDirectory] 会展示给用户：接收方需要知道文件究竟落在哪里，
/// 否则传完之后还得去翻文件系统找。
Future<bool> showIncomingOfferDialog(
  BuildContext context,
  IncomingOffer offer, {
  String? saveDirectory,
}) async {
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final muted = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );
      final hasDirectory = saveDirectory != null && saveDirectory.isNotEmpty;

      return AlertDialog(
        title: const Text('接收文件？'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('来自 ${offer.peerName}', style: muted),
            const SizedBox(height: AppTokens.space12),
            Text(
              offer.file.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: AppTokens.space4),
            Text(formatBytes(offer.file.sizeBytes), style: muted),
            const SizedBox(height: AppTokens.space16),
            Text('保存到', style: muted),
            const SizedBox(height: AppTokens.space4),
            Text(
              hasDirectory ? saveDirectory : '默认下载目录',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('拒绝'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('接收'),
          ),
        ],
      );
    },
  );
  return accepted ?? false;
}