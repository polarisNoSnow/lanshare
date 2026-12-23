# AGENTS.md · 开发者与 AI 交接文档

本文件记录这个项目的**设计决策、踩过的坑、当前进度与后续方向**。
任何接手者（人类或 AI agent）动代码之前先读这一份，可以避免重复踩坑。

最后一次更新：2026-12-23。

---

## 1. 项目目标

一个不需要服务器、不需要账号的局域网文件直传工具，三端（Windows / Android / macOS）体验一致。

产品硬性要求（来自需求方，改动需先确认）：

1. **模块化可插拔**：核心业务层与平台适配层严格分离，新增平台只写适配层，不改核心。
2. **自动发现**：同网段设备自动出现在列表里，上下线实时刷新，设备名可自定义。
3. **确认后传输**：接收方必须弹窗确认才开始收；传输完成返回成功状态，失败返回**具体原因**（网络中断 / 空间不足 / 文件被占用 / 权限不足 / 校验失败 / 对方拒绝）。
4. **统一简洁 UI**：显示实时进度、速度、剩余时间，所有状态变化都有视觉反馈。
5. **先方案后动手**：大改动先出方案，确认后再写代码。

## 2. 架构与硬性约束

```
apps/app_windows · apps/app_android        （macOS 宿主工程待生成）
        ↓ 只做一件事：构造 PlatformAdapters
packages/app_layer       AppBootstrap · LanShareController · LanShareApp
        ↓
packages/ui_kit          AppTheme · LanShareHomePage · 卡片 · 弹窗
        ↓
packages/core            TransferEngine · DiscoveryService · MdnsService · 协议
        ↓
packages/platform_contracts   8 个接口 + 共享模型
```

**不允许破坏的约束：**

| 约束 | 原因 |
| --- | --- |
| 依赖只能自上而下单向，禁止反向引用与环 | 让 `core` 能脱离 Flutter 单测，让换 UI 不动业务 |
| `platform_contracts` 不得 import `dart:io` / Flutter | 它是纯契约层，任何平台都要能引用 |
| `core` 不得 import Flutter | 传输逻辑用 `dart test` 秒级验证 |
| `core` 里不得出现 `Platform.isWindows` 这类分支 | 平台差异必须收敛到适配器，否则"新增平台不改核心"就失效 |
| 会话状态只能经 `TransferStateMachine.apply()` 迁移 | UI 无法伪造状态，三端行为不会分叉 |
| 错误码只从 `TransferErrorCode` 取 | 文案与可重试标记三端共用一份 |
| `FrameDecoder` 必须能处理粘包/拆包 | TCP 是字节流，不是消息流 |

## 3. 环境

| 项 | 值 |
| --- | --- |
| Flutter | `D:\flutter`（3.50.3 / Dart 3.14.3） |
| git | 未加入全局 PATH，用 `D:\flutter\bin\mingit\cmd\git.exe`，或先 `$env:PATH = "D:\flutter\bin\mingit\cmd;" + $env:PATH` |
| UI 库 | Flutter 3.50 不再用 `package:flutter/material.dart`，统一 `package:material_ui/material_ui.dart`（^1.14.0） |
| Android NDK | `28.2.13676358`（需手动 `sdkmanager "ndk;28.2.13676358"`，自动安装会因解压 `clang-scan-deps.exe` 失败） |
| JDK | 17（Gradle 需要） |
| .NET | 打包单 exe 用系统自带 `csc.exe`（Framework 4.0），不引额外依赖 |

## 4. 常用命令

```powershell
# 依赖
cd d:\Coding\trae-ws\apps\app_windows; flutter pub get
cd d:\Coding\trae-ws\apps\app_android; flutter pub get

# 运行
cd d:\Coding\trae-ws\apps\app_windows; flutter run -d windows
cd d:\Coding\trae-ws\apps\app_android; flutter run -d <device>

# 测试
cd d:\Coding\trae-ws\packages\core;      dart test
cd d:\Coding\trae-ws\packages\ui_kit;    flutter test
cd d:\Coding\trae-ws\packages\app_layer; flutter test

# 截图基线重建（改了 UI 之后）
cd d:\Coding\trae-ws\packages\ui_kit; flutter test --update-goldens

# 构建
cd d:\Coding\trae-ws\apps\app_windows; flutter build windows --release
cd d:\Coding\trae-ws\apps\app_android; flutter build apk --release
```

单 exe 打包的完整命令见 [README.md](README.md#打包成单个-exe)，stub 源码在 `tools/windows-portable/LanShareLauncher.cs`。

### 发布产物

| 产物 | 路径 | 发布时的备注 |
| --- | --- | --- |
| 单 exe | `.build/portable/LanShare.exe` | 约 11.2 MB，自解压到 `%LOCALAPPDATA%\LanShare\app` |
| APK | `apps/app_android/build/app/outputs/flutter-apk/app-release.apk` | 约 47 MB，含三套 ABI；`--split-per-abi` 可降到 16 MB |

两者都通过 GitHub Releases 分发，不进 git 历史（`.build/` 已在 `.gitignore` 中，APK 属于 `build/`）。

```powershell
# gh CLI 装在 C:\Users\<用户>\AppData\Local\Programs\gh\bin\gh.exe
# 它同时被注册成 git 的凭据助手：git config --global credential.https://github.com.helper
gh release create v0.2.0 `
  ".build/portable/LanShare.exe" `
  "apps/app_android/build/app/outputs/flutter-apk/app-release.apk" `
  --title "v0.2.0 即时聊天" --notes "新增聊天、消息状态、失败重试、本地历史、手动重连"
```

## 5. 代码地图

### platform_contracts（契约层）

| 文件 | 作用 |
| --- | --- |
| `src/network_adapter.dart` | 网卡枚举，`NetworkSnapshot` 用于取本机可展示的局域网地址 |
| `src/discovery_adapter.dart` | 平台侧发现通道插口（当前两端都是空实现，发现实际由 core 的心跳 + mDNS 完成） |
| `src/storage_adapter.dart` | `defaultSaveDirectory` / `freeBytes` / `openSink`，接收落盘全走这里 |
| `src/settings_adapter.dart` | `readSaveDirectory` / `writeSaveDirectory`，null 表示恢复默认 |
| `src/local_store_adapter.dart` | `read(key)` / `write(key)`，聊天与传输历史的持久化；平台只负责可靠落盘，不理解 JSON 结构 |
| `src/device_info_adapter.dart` | 设备身份持久化与改名 |
| `src/notification_adapter.dart` / `permission_adapter.dart` / `lifecycle_adapter.dart` | 通知、权限、前后台事件 |

### core（业务内核，纯 Dart）

| 文件 | 要点 |
| --- | --- |
| `protocol/frame.dart` | magic `LSP1`、头长 26、payload 上限 8 MB、帧类型枚举 |
| `protocol/frame_codec.dart` | `FrameCodec.encode` / `FrameDecoder.add` 增量解码，扩容用倍增 |
| `protocol/messages.dart` | hello / offer / offerResponse / ack / complete / result 的 JSON 体 |
| `protocol/version.dart` | 协议 `1.0`、默认端口、组播组、主版本兼容判断 |
| `protocol/dns_codec.dart` + `mdns_message.dart` | 自研 DNS 报文编解码，供 mDNS 发布与浏览用 |
| `domain/transfer_state_machine.dart` | 唯一一张迁移表，非法迁移抛 `InvalidTransferTransition` |
| `domain/transfer_error.dart` | 错误码 → 用户文案 → 是否可重试；`mapToTransferError` 把 errno 收敛成错误码 |
| `services/transfer_engine.dart` | 端口池顺延、连接编排、`sendFile`、`sendChat`、入站 offer 队列、`saveDirectoryOverride` |
| `services/discovery_service.dart` | 合并两路发现；`restart(port:)` 是手动刷新重连的落点 |
| `services/chat_repository.dart` | 消息顺序、状态迁移、按 id 去重、每次变更立即原子落盘、重启恢复 |
| `domain/chat_message.dart` | 文本/文件消息模型、`sending/sent/failed/received` 四态、线上与存储两套序列化 |
| `util/memory_local_store.dart` | `LocalStoreAdapter` 的内存实现，测试与平台无持久化能力时兜底 |
| `services/heartbeat_service.dart` | UDP 组播 3s 通告 / 9s 超时，是本项目的主力发现通道 |
| `services/mdns_service.dart` | 5353 端口发布 + 浏览，服务类型 `_lanshare._tcp.local`，与心跳并行 |
| `services/incoming_transfer.dart` / `outgoing_transfer.dart` | 收/发两侧的数据搬运与 ACK 节流 |
| `services/peer_connection.dart` | 单条 TCP 连接上的帧收发封装 |
| `util/digest_sink.dart` | 边写边算 SHA-256，不二次读盘 |

### ui_kit / app_layer

| 文件 | 要点 |
| --- | --- |
| `ui_kit/src/pages/home_page.dart` | 唯一主页面，`onOpenSettings` 是后加的齿轮入口；设备与最近会话都通向聊天页 |
| `ui_kit/src/pages/chat_page.dart` | 会话页：消息流 + 输入栏 + 发文件入口，离线时禁用发送与附件 |
| `ui_kit/src/widgets/chat_bubble.dart` | 气泡与三态图标；失败且是我方文本消息时，右侧挂重试按钮 |
| `ui_kit/src/dialogs/incoming_offer_dialog.dart` | 接收确认弹窗，展示"保存到 + 路径" |
| `ui_kit/src/dialogs/save_directory_dialog.dart` | 改接收目录，返回 `restoreDefault` 或 `path` |
| `app_layer/src/bootstrap/app_bootstrap.dart` | 启动顺序：建引擎 → 解析接收目录 → 建发现 → 申请权限 → 返回控制器 |
| `app_layer/src/controller/lanshare_controller.dart` | `ChangeNotifier`，持有设备列表 / 会话 / 通知流 / 接收目录 |
| `app_layer/src/app.dart` | 弹窗队列（多请求不互相覆盖）、SnackBar 提示、设置入口 |

### apps

| 文件 | 要点 |
| --- | --- |
| `app_windows/lib/main.dart` | `runZonedGuarded` + 崩溃日志写 `%TEMP%\lanshare_trace.log`（桌面端没控制台，只能靠文件） |
| `app_windows/lib/src/windows_platform_adapters.dart` | 身份/权限/通知/生命周期；身份支持 `--device-id` 与 `LANSHARE_DEVICE_ID` 覆盖，用于同机多实例联调 |
| `app_windows/lib/src/windows_discovery_adapter.dart` | `pickFileWithDialog` 走 PowerShell + WinForms（避免开发者模式），必须带 owner 窗体 + TopMost |
| `app_windows/lib/src/windows_local_store_adapter.dart` | 聊天记录落 `%APPDATA%\LanShare\store\`，写临时文件后替换 |
| `app_android/lib/main.dart` | 启动前先拿 MulticastLock，否则收不到组播 |
| `app_android/android/app/src/main/kotlin/.../MainActivity.kt` | `lanshare/multicast` 通道，`acquire`/`release`，`setReferenceCounted(false)` |

## 6. 关键设计决策

**为什么自研 mDNS**
主流 Dart mDNS 包只提供查询，不提供服务注册，"被他人发现"这一半做不到。所以 `dns_codec.dart` / `mdns_service.dart` 自己实现 DNS-SD 发布 + 浏览。代价：改这两个文件等于改协议，三端必须同步。

**为什么心跳和 mDNS 都要**
实测同机双实例时，Windows 入站防火墙拦掉 UDP 45972 组播，心跳 peer 数为 0，但两侧都通过 mDNS 发现了对方并完成 SHA256 一致的传输。两路互为兜底，不能删任一路。

**为什么 ACK 要在落盘后回传**
ACK 携带的累计字节数因此天然等于"对方确实写下去了多少"，断点续传水位不需要额外协议。

**为什么端口要顺延**
同机多实例联调、以及与别的程序抢 45873 都会失败。顺延最多 10 个端口，实际端口写进设备通告，对端不会连错。

**为什么接收目录缓存进引擎**
弹窗要立刻显示真实保存路径，不能弹出来再异步查一次（会闪）。所以启动时把自定义目录或平台默认目录写进 `TransferEngine.saveDirectoryOverride`。

**为什么聊天走短连接**
每条消息一次 `TCP 连接 → hello → chat → chatAck → 关闭`，与 `sendFile` 完全同构。局域网内握手 <10ms，体验上等同即时；换来的是不需要连接池、保活与断线检测。移动端进后台后连接本来就会死，短连接因此没有"需要恢复的连接"这一状态，失败直接落到消息状态上，用户点重试即可。

**为什么聊天与文件记录共用一张消息表**
文件传输进入终态时写入一条 `kind=file` 的消息到对应对端的会话流。一张表同时满足"聊天历史"与"文件传输记录"，不会出现两处不同步；主页的实时进度卡片仍是内存态，不受影响。

**为什么 chatAck 在入站时就回，而不是等落盘**
等待落盘会把确认延迟到下一次磁盘写入，重试窗口被拉长。这里把语义定成"对方进程已收下"而不是"已持久化"：引擎收到即 ack，落盘由上层异步完成。代价是极端情况下（ack 后进程被杀）可能丢一条，可以接受。

**为什么 `MdnsService.stop()` 不关闭 peer 流**
手动刷新重连是"stop → 改端口 → start"。若 stop 里把流关掉，重启后就再也收不到任何设备。流的生命周期交给 `dispose()`，stop 只负责停 socket 与定时器。

**为什么单 exe 用自解压 stub**
Flutter Windows 运行时硬性动态加载 `flutter_windows.dll` 和 `data/`，编译选项改不掉。用 `csc /resource:` 把整个 Release 打成内嵌资源，运行时解压到 `%LOCALAPPDATA%\LanShare\app`。用 payload 字节数当版本指纹写进 `.payload`，长度变了就重解压；文件被占用时跳过解压直接启动已有副本。

## 7. 已踩过的坑（不要重复尝试）

| 现象 | 根因 | 解法 |
| --- | --- | --- |
| `package:flutter/material.dart` 报废弃 | Flutter 3.50 迁移到 `material_ui` | 所有 UI 文件改 import `package:material_ui/material_ui.dart` |
| Gradle 卡死 900s+，Java CPU 停滞 | `maven.google.com` 超时 | `settings.gradle.kts` 与 `build.gradle.kts` 加阿里云镜像（google / public / gradle-plugin），构建从 938s 降到 125s |
| `Could not close incremental caches`（compileDebugKotlin） | Kotlin 增量缓存损坏，`flutter clean` + 删 build 都无效 | `android/gradle.properties` 加 `kotlin.incremental=false`，构建 41s 通过 |
| NDK 自动安装失败（解压 `clang-scan-deps.exe`） | SDK manager 的自动解压 bug | 手动 `sdkmanager "ndk;28.2.13676358"` |
| `FilePicker.platform.pickFiles()` 不存在 | file_picker 13.6.3 改静态 API | 用 `FilePicker.pickFiles()`，返回 `List<PlatformFile>`，取消是空列表 |
| 桌面端 "看不到设备" 无法排查 | 没有控制台 | 所有平台层诊断走 `onDebug` → `%TEMP%\lanshare_trace.log` |
| 同机双实例互相看不见 | 两个实例共用同一份 `identity.json`，deviceId 相同被当成自身心跳 | 用 `--device-id` / `LANSHARE_DEVICE_ID` 覆盖身份 |
| 无 owner 的 OpenFileDialog 被压在 Flutter 窗口下 | Windows 焦点规则 | PowerShell 里建一个 1×1 透明 TopMost owner 窗体 |
| `runInShell: true` 调 PowerShell 失败 | cmd 包装破坏多行脚本与 `-STA` | `Process.run('powershell', ['-NoProfile','-STA','-Command', script])` |
| 中文对话框标题被截断 | `-Command` 传参在某些代码页下被截 | 标题写英文，路径用 stdout 传回 |
| 传输 30s 后握手超时 | 调试时读图/截图耗时超过 `handshakeTimeout` | 联调脚本把探针、等待、确认压进同一条命令，别在中间停顿 |
| winget 装 7-Zip 报 1602 | UAC 被取消 | 改用系统自带 `csc.exe` 自解压，无需 UAC |
| Flutter Windows 单个 exe 跑不起来 | 引擎必须从同目录加载 DLL 与 data | 见上文自解压 stub 方案，不要试图靠 CMake 静态链接 |
| 手动刷新后设备列表永远空白 | `MdnsService.stop()` 把 peer 流一起关掉，重启后 `_peers.add` 被 `isClosed` 拦掉 | stop 只停 socket 与定时器，流的关闭交给 `dispose()` |
| 重启后聊天记录顺序错乱 | 消息按 `sentAt` 排序，测试里给固定旧时间戳会排到真实消息之后 | 构造测试数据时让时间符合真实先后；排序逻辑本身不改 |
| 同一条消息出现两个气泡 | 重试复用同一个 messageId，接收端不去重就会重复入库 | `ChatRepository.addIncoming` 按 id 去重，重复时返回 null |

## 8. 当前进度

已完成并验证：

- 全量测试通过：`core` 31 项、`ui_kit` 18 项（含截图基线）、`app_layer` 11 项
- 五层包结构与单向依赖，`core` 可脱离 Flutter 跑 `dart test`
- 协议编解码（含粘包/拆包）、消息体、版本兼容判断
- 传输引擎：发送、接收确认、落盘、SHA-256 校验、错误码映射、端口顺延
- 发现双通道：UDP 心跳 + 自研 mDNS，同机双实例实测通过（心跳被拦、mDNS 通）
- UI：主页、设备卡片、进度卡片、接收确认弹窗、改接收目录弹窗、空态
- 三端适配器：Windows（完整）、Android（含 MulticastLock 原生通道 + file_picker）、macOS（适配器层完整，缺宿主工程）
- 自定义接收目录：界面可改、立即生效、持久化、可恢复默认；`packages/app_layer/test/app_layer_test.dart` 6 个用例全绿
- 即时聊天：文本消息 `sending/sent/failed` 三态、失败右侧重试、按 messageId 去重、接收端立即 ack
- 本地持久化：`LocalStoreAdapter` 契约 + 三端实现，聊天与文件传输记录一并落盘，重启后完整恢复（Windows 真实文件系统实测）
- 手动刷新重连：`DiscoveryService.restart(port:)` + `DeviceRegistry.clear()`，重建监听端口、心跳与 mDNS，无需重启应用
- Windows release 构建通过；单 exe 打包产物 `LanShare.exe`（11.2 MB）实测首启解压 0.4 秒、二次启动 0.1 秒
- Android release APK 构建通过（47 MB，三套 ABI），已确认包内包含聊天模块代码
- Windows 单 exe 与 Android APK 已发布到 GitHub Releases

尚未验证 / 未完成：

- Android 端只做过编译与静态检查，**MulticastLock 与 file_picker 需真机跑一遍**
- Android release 仍是 debug 签名，上架前要自建 keystore
- macOS 宿主工程未生成（需在 Mac 上 `flutter create --platforms=macos`），`NSLocalNetworkUsageDescription` 未加
- 系统通知未接入，`NotificationAdapter` 两端都是空实现
- 断点续传只具备"水位"基础（ACK 语义正确），**中途断线后的自动续传未实现**，当前失败即终态
- `apps/app_android/lib/src/android_adapters.dart` 里 `AndroidDiscoveryAdapter` 的注释仍写着"退化为 UDP 心跳 / 未接 MulticastLock"，与现状不符，属于注释过时，改这个类时顺手清理
- 聊天页在 Android 上尚未做真机验证：软键盘弹出时的列表避让、输入法回车行为、"刷新连接"在后台恢复后的实际效果都需要实测
- 聊天记录目前是"全量重写一份 JSON"落盘。个人使用量级没有问题，单会话上万条时需要改成增量追加或分文件
- 未做未读计数、消息搜索与撤回

## 9. 下一步（按优先级）

1. **Android 真机验收**：装 APK，确认设备能互相看到（MulticastLock 生效）、文件选择器能选文件、聊天能收发、软键盘不遮挡输入栏、接收目录设置能持久化
2. **断点续传**：基于现有 ACK 水位，在 `TransferEngine` 增加"重连 + 从 offset 续写"，状态机加 `resuming` 或复用 `paused → transferring`
3. **macOS 落地**：在 Mac 上生成宿主工程，接线 `adapter_macos`，补 Info.plist 网络权限
4. **系统通知**：Android 走 NotificationChannel，Windows 走 Toast，让后台接收有反馈
5. 防重名：接收目录已存在同名文件时的策略（覆盖 / 改名 / 询问）目前未定义

## 10. 工作方式约定

- **先跑测试再动手**：改 `core` 后 `dart test`，改 UI 后 `flutter test`，改依赖方向后确认编译
- **改协议必须三端同步**：`frame.dart` / `messages.dart` / `version.dart` / `dns_codec.dart` 任一改动，检查 Windows / Android / macOS 是否受影响，并考虑协议版本号
- **不要往 `core` 里加平台分支**：需要平台能力就加到 `platform_contracts`，由适配器实现
- **不要给失败路径编造兜底**：错误要落到 `TransferErrorCode` 上，让用户看到原因，而不是静默吞掉
- **验证要有证据**：桌面端改动至少做到 `flutter build windows --release` 通过 + 实际启动一次；截图基线改动要说明原因
- **注释语言统一中文**，且只在逻辑不自明处写注释