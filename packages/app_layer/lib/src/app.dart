import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lanshare_core/core.dart';
import 'package:ui_kit/ui_kit.dart';

import 'controller/app_notice.dart';
import 'controller/lanshare_controller.dart';

/// 三端共用的根组件。
///
/// [pickFile] 由各平台 app 注入系统文件选择器；未注入时点击设备会给出明确提示，
/// 而不是静默无响应。
class LanShareApp extends StatefulWidget {
  const LanShareApp({super.key, required this.controller, this.pickFile});

  final LanShareController controller;
  final Future<String?> Function()? pickFile;

  @override
  State<LanShareApp> createState() => _LanShareAppState();
}

class _LanShareAppState extends State<LanShareApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  StreamSubscription<IncomingOffer>? _offerSubscription;
  StreamSubscription<AppNotice>? _noticeSubscription;
  final List<IncomingOffer> _offerQueue = <IncomingOffer>[];
  bool _showingOffer = false;

  @override
  void initState() {
    super.initState();
    _offerSubscription = widget.controller.offers.listen(_handleOffer);
    _noticeSubscription = widget.controller.notices.listen(_showNotice);
  }

  @override
  void dispose() {
    _offerSubscription?.cancel();
    _noticeSubscription?.cancel();
    widget.controller.dispose();
    super.dispose();
  }

  /// 收到的每一次 OFFER 都必须经过用户点头，这里不提供任何自动接收路径。
  /// 多个请求同时到达时排队展示，避免弹窗互相覆盖。
  Future<void> _handleOffer(IncomingOffer offer) async {
    _offerQueue.add(offer);
    if (_showingOffer) return;

    _showingOffer = true;
    try {
      while (_offerQueue.isNotEmpty) {
        final next = _offerQueue.removeAt(0);
        final context = _navigatorKey.currentContext;
        if (context == null || !mounted) break;

        final accepted = await showIncomingOfferDialog(
          context,
          next,
          saveDirectory: widget.controller.saveDirectory,
        );
        if (!mounted) break;
        await widget.controller.respond(next.sessionId, accept: accepted);
      }
    } finally {
      _showingOffer = false;
    }
  }

  void _showNotice(AppNotice notice) {
    _messengerKey.currentState?.showSnackBar(SnackBar(content: Text(notice.message)));
  }

  /// 打开与某个对端的聊天页。页面跟随控制器重建，消息状态一变就立刻可见。
  void _openChat(String peerDeviceId, String peerName) {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;

    navigator.push(MaterialPageRoute<void>(
      builder: (_) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return ChatPage(
            peerName: peerName,
            messages: controller.messagesWith(peerDeviceId),
            online: controller.isDeviceOnline(peerDeviceId),
            onSendText: (text) => controller.sendText(peerDeviceId, text),
            onRetry: controller.retryMessage,
            onSendFile: () => _sendFileTo(peerDeviceId),
          );
        },
      ),
    ));
  }

  /// 聊天页里的发文件入口。走的仍是原来的 pickFile + engine.sendFile，
  /// 文件传输逻辑没有因为新增聊天而改动。
  Future<void> _sendFileTo(String peerDeviceId) async {
    final device = widget.controller.deviceById(peerDeviceId);
    if (device == null) {
      _showNotice(const AppNotice('对方已离线，暂时无法发送文件', NoticeKind.error));
      return;
    }

    final picker = widget.pickFile;
    if (picker == null) {
      _showNotice(const AppNotice('当前平台尚未接入文件选择器', NoticeKind.info));
      return;
    }

    final path = await picker();
    if (path == null || path.isEmpty) return;
    await widget.controller.sendFile(device, path);
  }

  /// 刷新连接前先确认：重建监听会打断正在进行的传输。
  Future<void> _refreshConnection() async {
    if (widget.controller.hasActiveSession) {
      final context = _navigatorKey.currentContext;
      if (context == null) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('刷新连接'),
          content: const Text('当前有正在进行的传输，刷新会中断它。确定继续吗？'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('继续刷新'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await widget.controller.refreshConnection();
  }

  /// 编辑接收目录。改动立即写入引擎与设置存储，不必重启应用。
  Future<void> _openSettings() async {
    final context = _navigatorKey.currentContext;
    if (context == null) return;

    final result = await showSaveDirectoryDialog(
      context,
      currentDirectory: widget.controller.saveDirectory ?? '',
      isCustom: widget.controller.isCustomSaveDirectory,
    );
    if (result == null) return;

    if (result.restoreDefault) {
      await widget.controller.setSaveDirectory(null);
      _showNotice(const AppNotice('已恢复默认接收目录', NoticeKind.info));
      return;
    }

    await widget.controller.setSaveDirectory(result.path);
    _showNotice(AppNotice('接收目录已改为 ${result.path}', NoticeKind.info));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '局域网快传',
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          return LanShareHomePage(
            selfName: controller.selfName,
            localAddress: controller.localAddress,
            devices: controller.devices,
            sessions: controller.sessions,
            conversations: controller.conversations,
            onRename: controller.rename,
            onOpenChat: (device) => _openChat(device.deviceId, device.name),
            onOpenConversation: (conversation) =>
                _openChat(conversation.peerDeviceId, conversation.peerName),
            onCancelSession: controller.cancel,
            onOpenSettings: _openSettings,
            onRefreshConnection: _refreshConnection,
            refreshing: controller.refreshing,
          );
        },
      ),
    );
  }
}
