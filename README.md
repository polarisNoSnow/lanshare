# 局域网快传 · LanShare

跨局域网的文件直传工具，Windows / Android / macOS 三端共用一套核心与界面。不经过服务器、不登录、不落云，两台设备在同一个局域网内即可互传。

## 特性

- **自动发现**：UDP 组播心跳 + 自研 mDNS 双通道互补，设备上下线实时刷新列表
- **确认后传输**：接收方弹窗展示文件名、大小、发送方和保存路径，点"接收"才开始传
- **失败必有原因**：网络中断、空间不足、文件被占用、权限不足、校验失败、对方拒绝等都有明确文案
- **完整性校验**：逐块 SHA-256，两端比对一致才算成功
- **断点水位**：ACK 在数据落盘之后才回传，因此已确认字节数天然就是可续传点
- **统一界面**：三端同一套设计令牌与组件，实时进度、速度、剩余时间
- **自定义接收目录**：可在界面里改保存位置，立即生效，重启后保留
- **即时聊天**：点设备进入会话，一对一文本消息，气泡内实时显示发送中 / 已送达 / 发送失败
- **失败可重试**：失败消息在气泡右侧出现重试按钮，重试复用同一条消息 id，对端不会收到重复气泡
- **本地历史**：聊天与文件传输记录持久化到本地，重启后完整恢复，不丢数据
- **手动重连**：移动端进程被系统挂起后可一键重建监听端口与发现通道，不必重启应用

## 架构

严格单向分层，依赖不允许反向或成环：

```
apps/            app_windows · app_android · (macOS 宿主工程待生成)
                     ↓ 只构造适配器
packages/app_layer   启动引导 · 状态绑定 · 页面接线
                     ↓
packages/ui_kit      设计令牌与共用组件（唯一允许出现 Flutter Widget 的地方）
                     ↓
packages/core        设备注册表 · 会话状态机 · 协议编解码 · 传输引擎（纯 Dart）
                     ↓
packages/platform_contracts   8 个适配接口 + 跨端共享模型（纯 Dart，无 dart:io）
```

新增一个平台只需要实现 `platform_contracts` 里的接口并组装 `PlatformAdapters`，`core` / `ui_kit` / `app_layer` 一行都不用改。

### 目录

```
packages/
  platform_contracts/   适配接口契约：network / discovery / storage /
                        notification / permission / device_info /
                        lifecycle / settings / local_store
  core/                 业务内核，不依赖 Flutter
    domain/             设备、会话、状态机、错误码、聊天消息
    protocol/           帧结构、增量解码、消息体、mDNS DNS 编解码
    services/           心跳发现、mDNS 发布浏览、收发传输、速度采样、聊天仓库
    adapters/           三端共用的网卡枚举实现
  ui_kit/               主题、主页、聊天页、设备卡片、进度卡片、消息气泡、弹窗
  app_layer/            PlatformAdapters 组装、AppBootstrap、控制器、根组件
  adapter_macos/        macOS 适配器（存储 / 设备身份 / 设置 / 聊天记录）
apps/
  app_windows/          Windows 宿主 + Windows 专属适配器
  app_android/          Android 宿主 + Android 专属适配器 + 原生 MulticastLock
```

## 协议

自定义二进制帧，落在单条 TCP 连接上，控制消息与文件数据同构：

```
magic(4) | type(1) | flags(1) | sessionId(16) | length(4) | payload(n)
```

- magic 固定 `LSP1`，头长 26 字节，单帧 payload 上限 8 MB
- 帧类型：`hello 0x01` / `helloAck 0x02` / `offer 0x10` / `offerResponse 0x11` / `data 0x20` / `ack 0x21` / `complete 0x30` / `result 0x31` / `cancel 0x40` / `ping 0x50` / `pong 0x51` / `chat 0x60` / `chatAck 0x61`
- 聊天与文件传输共用同一个控制端口与握手流程，不额外占端口；`chatAck` 表示对端进程已收下这条消息，发送端据此把气泡标为"已送达"
- 解码器面向字节流做增量处理，粘包拆包都在 `FrameDecoder` 内解决
- 协议版本 `1.0`，主版本相同即可互通；次版本留给能力位扩展

端口：

| 用途 | 端口 |
| --- | --- |
| 控制与数据（TCP） | 45873，被占用时顺延，最多试 10 个 |
| UDP 心跳组播 | 45872 / `239.255.72.72` |
| mDNS | 5353 / `224.0.0.251`，服务类型 `_lanshare._tcp.local` |

## 下载

前往 [Releases](https://github.com/polarisNoSnow/lanshare/releases) 下载现成产物，不需要配置开发环境：

| 文件 | 平台 | 说明 |
| --- | --- | --- |
| `LanShare.exe` | Windows 10 / 11 | 单文件，双击即用。首次运行解压到 `%LOCALAPPDATA%\LanShare\app`，之后直接启动 |
| `app-release.apk` | Android 7.0+ | 直接安装。当前是 debug 签名，自用无影响 |

两个客户端要在同一网段。Android 首次启动会申请网络与组播相关权限，需要允许，否则收不到同网段设备。

## 快速开始

环境要求：

- Flutter 3.50.3+ / Dart 3.14.3+
- Windows 端需 Visual Studio Build Tools（含 C++ 桌面开发）
- Android 端需 Android SDK、NDK 28.2.13676358、JDK 17
- macOS 端需 Xcode

```bash
git clone <repo-url>
cd trae-ws

# 拉依赖
cd apps/app_windows && flutter pub get
```

### 运行 Windows

```bash
cd apps/app_windows
flutter run -d windows
```

### 运行 Android

```bash
cd apps/app_android
flutter pub get
flutter run -d <device-id>
```

### macOS

`packages/adapter_macos` 已提供全部适配器实现，但宿主工程尚未生成。在 Mac 上执行：

```bash
cd apps
flutter create --platforms=macos --org com.lanshare app_macos
```

然后把 `adapter_macos` 加进 `app_macos/pubspec.yaml`，按 `app_windows/lib/main.dart` 的写法组装 `PlatformAdapters` 即可。macOS 需要在 `Info.plist` 里声明 `NSLocalNetworkUsageDescription`，否则局域网访问会被系统拦掉。

## 构建与分发

### 常规构建

```bash
cd apps/app_windows
flutter build windows --release      # 产物：build/windows/x64/runner/Release/
cd ../app_android
flutter build apk --release          # 产物：build/app/outputs/flutter-apk/
```

### 打包不同版本的 APK

- 通用版本：包含三套 ABI，适配所有设备，体积较大
```bash
flutter build apk --release 
```

- 分包版本：通常会生成 3 个 APK 文件，分别对应 armeabi-v7a（32位ARM）、arm64-v8a（64位ARM）和 x86_64（64位x86）
```bash
flutter build apk --release --split-per-abi 
```

- 指定版本：仅包含 ARM64，适配 ARM64 设备
```bash
flutter build apk --release --target=android-arm64
```

### 打包成单个 exe

Flutter Windows 运行时必须动态加载 `flutter_windows.dll` 与 `data/` 目录，无法编译成真正的单文件。这里用自解压 stub 达到同样效果：把整个 Release 目录压进 PE 资源段，运行时先解压到 `%LOCALAPPDATA%\LanShare\app` 再启动主程序。

```powershell
# 1) 构建 release
cd d:\Coding\trae-ws\apps\app_windows
flutter build windows --release

# 2) 压缩整个 Release 目录
$work = "d:\Coding\trae-ws\.build\portable"
$src  = "d:\Coding\trae-ws\apps\app_windows\build\windows\x64\runner\Release"
New-Item -ItemType Directory -Force $work | Out-Null
Remove-Item "$work\payload.zip" -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory(
  $src, "$work\payload.zip",
  [System.IO.Compression.CompressionLevel]::Optimal, $false)

# 3) 把 payload 嵌进 stub 并编译成单 exe
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc /nologo /codepage:65001 /target:winexe /platform:anycpu `
  "/resource:$work\payload.zip" `
  /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll `
  /r:System.Windows.Forms.dll `
  "/out:$work\LanShare.exe" "d:\Coding\trae-ws\tools\windows-portable\LanShareLauncher.cs"
```

产物 `LanShare.exe` 约 11 MB，依赖系统自带的 .NET Framework 4.0，无需额外运行时。更新判据是 payload 字节数（写入 `.payload` 标记文件），长度变化即触发覆盖解压；覆盖时若文件被占用则跳过解压、直接启动已有副本。

## 测试

```bash
cd packages/core        && dart test          # 编解码、状态机、注册表、mDNS、聊天、集成
cd packages/ui_kit      && flutter test       # 组件、聊天页、截图基线
cd packages/app_layer   && flutter test       # 控制器、聊天收发、文件记录落库
```

`packages/ui_kit/test/screenshot_test.dart` 依赖系统字体，截图基线在 `test/goldens/`。首次或改版式后需要 `flutter test --update-goldens` 重建。

### 同机双实例联调

UDP 组播常被 Windows 入站防火墙拦掉，同机跑两个实例时设备列表可能互相看不见。可以用 TCP 直连探针单独验证传输链路，同时用环境变量区分两个实例身份：

```bash
# 实例 A
flutter run -d windows --dart-entrypoint-args --device-id=aaa --device-name=实例A

# 直连发文件（第一个参数是对方实际端口）
cd packages/core
dart run tool/send_probe.dart 45873 D:\some\file.zip 127.0.0.1
```

## 数据存放位置

| 平台 | 设备身份 | 接收目录设置 | 聊天与传输记录 | 默认接收目录 |
| --- | --- | --- | --- | --- |
| Windows | `%APPDATA%\LanShare\identity.json` | `%APPDATA%\LanShare\settings.json` | `%APPDATA%\LanShare\store\chat.json` | 系统下载目录 |
| Android | `/data/user/0/<pkg>/files/lanshare/identity.json` | 同目录 `settings.json` | 同目录 `store/chat.json` | `/storage/emulated/0/Android/data/<pkg>/files/Download` |
| macOS | `~/Library/Application Support/LanShare/identity.json` | 同目录 `settings.json` | 同目录 `store/chat.json` | `~/Downloads` |

聊天记录采用"写临时文件再替换"的原子写，进程中断不会留下半截 JSON；读取失败时按空历史启动，不会因为一条脏数据打不开应用。

Windows 桌面端没有控制台，启动与崩溃日志追加写入 `%TEMP%\lanshare_trace.log`。

## 已知限制

- **mDNS 是自研实现**：主流 Dart mDNS 库只提供查询、不提供服务注册，因此 `core/protocol/dns_codec.dart` 与 `mdns_service.dart` 自行实现了 DNS-SD 的发布与浏览。改动这两个文件等于改协议，三端必须同步。
- **Android 未做系统通知**：状态反馈由应用内横幅承担；`NotificationAdapter` 目前是空实现。
- **Android 需持有 MulticastLock**：该锁只能走原生通道（`lanshare/multicast`），已在 `MainActivity.kt` 接入，启动时申请。真机行为仍需验证。
- **release 用 debug 签名**：上架或长期分发前需要自建 keystore，并修改 `build.gradle.kts` 的 signingConfig。
- **单 exe 可能被误报**：自解压 stub 无代码签名，个别杀软会启发式告警。
- **聊天走短连接**：每条消息一次 TCP 握手（局域网内 <10ms），换来的是不需要连接池与保活，移动端进后台后没有"待恢复的连接"这种状态。消息量大时可以改为复用连接。
- **"已送达"不等于"已读"**：`chatAck` 表示对端进程收下了消息，不代表用户看到了。

## 开发文档

面向后续接手者（人类或 AI）的完整交接记录见 [AGENTS.md](AGENTS.md)：包含架构决策依据、已踩过的坑、验证方式与当前进度。