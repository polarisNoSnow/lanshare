import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';

/// 单个传输任务卡片：进度、速度、剩余时间、失败原因一屏可见。
class TransferProgressCard extends StatelessWidget {
  const TransferProgressCard({super.key, required this.session, this.onCancel});

  final TransferSession session;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final failed = session.state == TransferState.failed;
    final completed = session.state == TransferState.completed;
    final active = session.isActive;

    final statusColor = failed
        ? scheme.error
        : completed
            ? AppTokens.online
            : scheme.onSurfaceVariant;

    final percent = (session.progress * 100).floor();
    final detail = session.state == TransferState.transferring
        ? '$percent% · ${formatSpeed(session.bytesPerSecond)} · ${formatEta(session.eta)}'
        : '${formatBytes(session.transferredBytes)} / ${formatBytes(session.totalBytes)}';

    return Card(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  session.direction == TransferDirection.send
                      ? Icons.arrow_upward
                      : Icons.arrow_downward,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: AppTokens.space8),
                Expanded(
                  child: Text(
                    session.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (active && onCancel != null)
                  IconButton(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: '取消传输',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(AppTokens.space4),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${session.direction == TransferDirection.send ? '发送给' : '来自'} ${session.peerName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppTokens.space12),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              child: LinearProgressIndicator(
                value: session.totalBytes <= 0 ? null : session.progress,
                minHeight: 6,
                backgroundColor: scheme.surfaceContainerHighest,
                color: failed ? scheme.error : scheme.primary,
              ),
            ),
            const SizedBox(height: AppTokens.space8),
            Row(
              children: <Widget>[
                Text(
                  statusLabel(session.state),
                  style: theme.textTheme.bodySmall?.copyWith(color: statusColor),
                ),
                const Spacer(),
                Flexible(
                  child: Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            if (failed && session.error != null) ...<Widget>[
              const SizedBox(height: AppTokens.space8),
              Text(
                session.error!.userMessage,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 状态文案集中在这里，避免各端各写一套说法。
String statusLabel(TransferState state) {
  switch (state) {
    case TransferState.idle:
      return '准备中';
    case TransferState.offering:
      return '正在发送请求';
    case TransferState.waitingAccept:
      return '等待对方确认';
    case TransferState.transferring:
      return '传输中';
    case TransferState.paused:
      return '已暂停';
    case TransferState.verifying:
      return '校验文件';
    case TransferState.completed:
      return '已完成';
    case TransferState.failed:
      return '传输失败';
    case TransferState.cancelled:
      return '已取消';
  }
}
