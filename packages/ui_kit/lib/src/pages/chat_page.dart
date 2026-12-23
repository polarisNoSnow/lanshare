import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';

import '../theme/app_theme.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/online_dot.dart';

/// 与单个对端的聊天页。
///
/// 只负责渲染与输入，消息状态与持久化都由上层控制器驱动；
/// 因此三端页面代码完全一致，移动端与桌面端只在输入栏布局上有差异。
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.peerName,
    required this.messages,
    this.online = false,
    this.onSendText,
    this.onRetry,
    this.onSendFile,
  });

  final String peerName;

  /// 按时间升序，页面内部反转后贴底展示。
  final List<ChatMessage> messages;

  final bool online;

  /// 为空时输入栏禁用，避免用户打了字却发不出去。
  final ValueChanged<String>? onSendText;

  final ValueChanged<String>? onRetry;
  final VoidCallback? onSendFile;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  bool _canSend = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInputChanged);
  }

  @override
  void dispose() {
    _input
      ..removeListener(_onInputChanged)
      ..dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final canSend = _input.text.trim().isNotEmpty;
    if (canSend == _canSend) return;
    setState(() => _canSend = canSend);
  }

  void _submit() {
    final handler = widget.onSendText;
    final text = _input.text.trim();
    if (handler == null || text.isEmpty) return;
    _input.clear();
    setState(() => _canSend = false);
    handler(text);
    _scrollToBottom();
  }

  /// 列表是 reverse 的，偏移 0 就是最新一条。
  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(widget.peerName, maxLines: 1, overflow: TextOverflow.ellipsis),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                OnlineDot(active: widget.online, size: 7),
                const SizedBox(width: AppTokens.space4),
                Text(
                  widget.online ? '在线' : '已离线',
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
        actions: <Widget>[
          if (widget.onSendFile != null)
            IconButton(
              tooltip: '发送文件',
              icon: const Icon(Icons.attach_file),
              onPressed: widget.online ? widget.onSendFile : null,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: widget.messages.isEmpty
                  ? _EmptyChat(peerName: widget.peerName)
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(
                        AppTokens.space16,
                        AppTokens.space12,
                        AppTokens.space16,
                        AppTokens.space12,
                      ),
                      itemCount: widget.messages.length,
                      itemBuilder: (context, index) {
                        final message =
                            widget.messages[widget.messages.length - 1 - index];
                        final retry = widget.onRetry;
                        return ChatBubble(
                          message: message,
                          onRetry: retry == null ? null : () => retry(message.id),
                        );
                      },
                    ),
            ),
            _Composer(
              controller: _input,
              enabled: widget.onSendText != null,
              canSend: _canSend,
              onSubmit: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.peerName});

  final String peerName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space24),
        child: Text(
          '还没有消息，给 $peerName 说句话吧',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.enabled,
    required this.canSend,
    required this.onSubmit,
  });

  final TextEditingController controller;
  final bool enabled;
  final bool canSend;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.space12,
        AppTokens.space8,
        AppTokens.space12,
        AppTokens.space8,
      ),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: TextField(
              controller: controller,
              enabled: enabled,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => onSubmit(),
              decoration: InputDecoration(
                hintText: enabled ? '输入消息…' : '当前无法发送消息',
                isDense: true,
                filled: true,
                fillColor: scheme.surfaceContainerHighest,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.space12,
                  vertical: AppTokens.space12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppTokens.space8),
          IconButton.filled(
            onPressed: enabled && canSend ? onSubmit : null,
            tooltip: '发送',
            icon: const Icon(Icons.send, size: 20),
          ),
        ],
      ),
    );
  }
}