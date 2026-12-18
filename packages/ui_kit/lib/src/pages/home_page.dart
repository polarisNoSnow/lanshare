import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';

import '../theme/app_theme.dart';
import '../widgets/device_card.dart';
import '../widgets/empty_hint.dart';
import '../widgets/transfer_progress_card.dart';

/// 主页面：本机信息 + 在线设备 + 传输任务。
///
/// 只做展示，设备与会话数据由应用层订阅 core 的 Stream 后传入，
/// 因此三端页面代码完全一致，平台差异只留在这里之外的适配层。
class LanShareHomePage extends StatelessWidget {
  const LanShareHomePage({
    super.key,
    required this.selfName,
    required this.devices,
    required this.sessions,
    this.localAddress,
    this.onRename,
    this.onSelectDevice,
    this.onCancelSession,
    this.onOpenSettings,
  });

  final String selfName;
  final String? localAddress;
  final List<Device> devices;
  final List<TransferSession> sessions;
  final Future<void> Function(String name)? onRename;
  final ValueChanged<Device>? onSelectDevice;
  final ValueChanged<String>? onCancelSession;

  /// 打开接收目录等设置。为 null 时不显示入口。
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('局域网快传'),
        centerTitle: false,
        actions: <Widget>[
          if (onOpenSettings != null)
            IconButton(
              tooltip: '设置',
              icon: const Icon(Icons.tune),
              onPressed: onOpenSettings,
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.space16,
            AppTokens.space8,
            AppTokens.space16,
            AppTokens.space24,
          ),
          children: <Widget>[
            _SelfCard(
              name: selfName,
              address: localAddress,
              onRename: onRename == null ? null : () => _promptRename(context),
            ),
            const SizedBox(height: AppTokens.space20),
            _SectionHeader(title: '在线设备', count: devices.length),
            const SizedBox(height: AppTokens.space8),
            if (devices.isEmpty)
              const EmptyHint()
            else
              ...devices.map(
                (device) => Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.space8),
                  child: DeviceCard(
                    device: device,
                    onTap: onSelectDevice == null ? null : () => onSelectDevice!(device),
                  ),
                ),
              ),
            if (sessions.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppTokens.space20),
              const _SectionHeader(title: '传输任务'),
              const SizedBox(height: AppTokens.space8),
              ...sessions.map(
                (session) => Padding(
                  padding: const EdgeInsets.only(bottom: AppTokens.space8),
                  child: TransferProgressCard(
                    session: session,
                    onCancel: onCancelSession == null || !session.isActive
                        ? null
                        : () => onCancelSession!(session.sessionId),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _promptRename(BuildContext context) async {
    final handler = onRename;
    if (handler == null) return;

    final next = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(initialName: selfName),
    );
    final trimmed = next?.trim() ?? '';
    if (trimmed.isNotEmpty && trimmed != selfName) {
      await handler(trimmed);
    }
  }
}

class _SelfCard extends StatelessWidget {
  const _SelfCard({required this.name, this.address, this.onRename});

  final String name;
  final String? address;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusCard),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.space16),
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(AppTokens.radiusSmall),
              ),
              child: Icon(Icons.wifi_tethering, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: AppTokens.space12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    address == null ? '正在获取本机地址…' : '本机地址 $address',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (onRename != null)
              TextButton(
                onPressed: onRename,
                child: const Text('改名'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Row(
      children: <Widget>[
        Text(title, style: theme.textTheme.titleSmall),
        if (count != null) ...<Widget>[
          const SizedBox(width: AppTokens.space8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space8, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
            ),
            child: Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ],
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('设备名称'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 24,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: '同一局域网内用于识别本机'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
