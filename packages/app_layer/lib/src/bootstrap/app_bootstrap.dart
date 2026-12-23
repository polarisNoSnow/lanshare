import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';

import '../controller/lanshare_controller.dart';
import 'platform_adapters.dart';

/// 启动引导：按固定顺序拉起引擎、发现与状态绑定。
///
/// 先绑定控制端口，再把真实端口写进设备通告，避免端口被占用时对端连到错误端口。
class AppBootstrap {
  AppBootstrap({
    required this.adapters,
    this.controlPort = kDefaultControlPort,
    this.onDebug,
  });

  final PlatformAdapters adapters;
  final int controlPort;

  /// 发现通道诊断输出，平台层可写入文件用于排查“看不到设备”。
  final void Function(String message)? onDebug;

  Future<LanShareController> start() async {
    final identity = await adapters.deviceInfo.loadIdentity();
    final snapshot = await adapters.network.snapshot();
    final address =
        snapshot.activeAddresses.isEmpty ? null : snapshot.activeAddresses.first;

    final engine = TransferEngine(
      identity: identity,
      storage: adapters.storage,
      controlPort: controlPort,
    );
    await engine.start();

    // 接收目录：自定义优先，否则用平台默认目录。两者都缓存进引擎，
    // 接收确认弹窗就能立刻显示真实路径，不必再异步查询一次。
    final customDirectory = await adapters.settings?.readSaveDirectory();
    final hasCustom = customDirectory != null && customDirectory.trim().isNotEmpty;
    engine.saveDirectoryOverride = hasCustom
        ? customDirectory.trim()
        : await adapters.storage.defaultSaveDirectory();

    final registry = DeviceRegistry();
    final announcement = PeerAnnouncement(
      deviceId: identity.deviceId,
      name: identity.deviceName,
      platform: identity.platform,
      port: engine.port,
      protoVersion: kProtocolVersion,
    );
    final heartbeat = HeartbeatService(self: announcement, onDebug: onDebug);
    final mdns = MdnsService(self: announcement, onDebug: onDebug);
    final discovery = DiscoveryService(
      adapter: adapters.discovery,
      heartbeat: heartbeat,
      registry: registry,
      mdns: mdns,
    );

    await _ensurePermissions();
    await discovery.start();

    // 聊天记录在 UI 挂载之前加载完，重启后打开会话立刻就有历史，
    // 不会先闪一个空列表再补内容。
    final chats = ChatRepository(store: adapters.localStore ?? MemoryLocalStore());
    await chats.load();

    return LanShareController(
      adapters: adapters,
      identity: identity,
      engine: engine,
      discovery: discovery,
      registry: registry,
      chats: chats,
      localAddress: address,
      saveDirectory: engine.saveDirectoryOverride,
      customSaveDirectory: hasCustom,
    );
  }

  /// 权限被拒不阻断启动：没有存储权限时接收会在预检阶段回 DISK_FULL/PERMISSION_DENIED，
  /// 用户仍能看到明确原因，而不是白屏。
  Future<void> _ensurePermissions() async {
    const requested = <PermissionKind>[
      PermissionKind.storage,
      PermissionKind.notification,
      PermissionKind.localNetwork,
    ];

    for (final kind in requested) {
      try {
        final state = await adapters.permission.check(kind);
        if (state == PermissionState.denied) {
          await adapters.permission.request(kind);
        }
      } catch (_) {
        // 个别平台没有该权限项，忽略即可。
      }
    }
  }
}
