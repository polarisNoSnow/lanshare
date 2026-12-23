import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';

import '../format/formatters.dart';
import '../theme/app_theme.dart';

/// 一条消息气泡。
///
/// 我方消息靠右、对端靠左；失败时在气泡右侧挂一个重试按钮，
/// 这是用户唯一需要的手动干预入口。
class ChatBubble extends StatelessWidget {
  const ChatBubble({super.key, required this.message, this.onRetry});

  final ChatMessage message;

  /// 仅失败的我方文本消息会传入，其他情况为 null。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final outgoing = message.outgoing;

    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.fromLTRB(
        AppTokens.space12,
        AppTokens.space8,
        AppTokens.space12,
        AppTokens.space8,
      ),
      decoration: BoxDecoration(
        color: outgoing ? scheme.primaryContainer : scheme.surface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(AppTokens.radiusCard),
          topRight: const Radius.circular(AppTokens.radiusCard),
          bottomLeft: Radius.circular(outgoing ? AppTokens.radiusCard : AppTokens.space4),
          bottomRight: Radius.circular(outgoing ? AppTokens.space4 : AppTokens.radiusCard),
        ),
        border: outgoing ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (message.kind == ChatMessageKind.file)
            _FileBody(message: message)
          else
            Text(
              message.text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: outgoing ? scheme.onPrimaryContainer : scheme.onSurface,
                height: 1.35,
              ),
            ),
          const SizedBox(height: AppTokens.space4),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                formatClock(message.sentAt),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: outgoing ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                ),
              ),
              if (outgoing && message.state != ChatDeliveryState.received) ...<Widget>[
                const SizedBox(width: AppTokens.space4),
                _StatusIcon(state: message.state),
              ],
            ],
          ),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.space4),
      child: Row(
        mainAxisAlignment:
            outgoing ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Flexible(child: bubble),
          if (outgoing && message.canRetry && onRetry != null) ...<Widget>[
            const SizedBox(width: AppTokens.space4),
            IconButton(
              onPressed: onRetry,
              tooltip: '重新发送',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: Theme.of(context).colorScheme.error,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ],
      ),
    );
  }
}

/// 文件的落点：图标 + 文件名 + 大小。失败信息在下方单独一行，避免挤在一起。
class _FileBody extends StatelessWidget {
  const _FileBody({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final failed = message.isFailed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.insert_drive_file_outlined,
              size: 20,
              color: failed ? scheme.error : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppTokens.space8),
            Flexible(
              child: Text(
                message.text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: message.outgoing ? scheme.onPrimaryContainer : scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          failed
              ? (message.error?.userMessage ?? '传输失败')
              : '${formatBytes(message.sizeBytes)} · 已接收',
          style: theme.textTheme.labelSmall?.copyWith(
            color: failed ? scheme.error : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// 投递状态图标。发送中、已送达、失败三种在视觉上必须一眼可分。
class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.state});

  final ChatDeliveryState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (state) {
      case ChatDeliveryState.sending:
        return Icon(Icons.schedule, size: 13, color: scheme.onSurfaceVariant);
      case ChatDeliveryState.sent:
        return const Icon(Icons.check, size: 14, color: AppTokens.online);
      case ChatDeliveryState.failed:
        return Icon(Icons.error, size: 14, color: scheme.error);
      case ChatDeliveryState.received:
        return const SizedBox.shrink();
    }
  }
}