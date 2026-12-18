import 'dart:async';
import 'dart:io';

import 'package:platform_contracts/platform_contracts.dart';

/// Windows 上的 mDNS。
///
/// 发布与浏览需要调用 Win32 的 DnsServiceRegister / DnsServiceBrowse，
/// 通过 FFI 实现成本较高。当前版本直接退化为依赖 UDP 组播心跳完成发现，
/// 该通道已能覆盖同网段场景；接入 mDNS 时只需替换本类，其余代码不动。
class WindowsDiscoveryAdapter implements DiscoveryAdapter {
  final StreamController<PeerAnnouncement> _peers =
      StreamController<PeerAnnouncement>.broadcast();

  @override
  Future<void> publish(PeerAnnouncement self) async {
    // 心跳通道负责通告，此处无需额外动作。
  }

  @override
  Stream<PeerAnnouncement> browse() async* {
    // 不产生事件，但保持流长期存活，避免上游误判为“发现已结束”。
    yield* _peers.stream;
  }

  @override
  Future<void> unpublish() async {
    if (!_peers.isClosed) await _peers.close();
  }
}

/// 打开系统文件选择对话框。
///
/// 用 PowerShell 调 System.Windows.Forms，避免引入需要开发者模式的插件。
/// 返回 null 表示用户取消。诊断信息通过 [onDebug] 输出，
/// 桌面端没有控制台，弹窗失败必须能查到原因。
Future<String?> pickFileWithDialog({void Function(String)? onDebug}) async {
  onDebug?.call('PICK_FILE invoked');
  // 标题用英文：中文经 -Command 传参在部分代码页下会被截断。
  // owner 窗体 + TopMost 是必须的：无 owner 的对话框在 Flutter 窗口旁
  // 可能被压在底层，表现为“点了没反应”。
  const script = r'''
Add-Type -AssemblyName System.Windows.Forms | Out-Null
[System.Windows.Forms.Application]::EnableVisualStyles()
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true
$owner.ShowInTaskbar = $false
$owner.FormBorderStyle = 'None'
$owner.Size = New-Object System.Drawing.Size(1, 1)
$owner.StartPosition = 'CenterScreen'
$owner.Opacity = 0
$owner.Show()
$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = 'Select a file to send'
$dialog.CheckFileExists = $true
$dialog.Multiselect = $false
$result = $dialog.ShowDialog($owner)
$owner.Close()
if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
  Write-Output $dialog.FileName
}
''';

  try {
    // 不能用 runInShell：cmd 包装会破坏多行脚本与 -STA 语义。
    final result = await Process.run(
      'powershell',
      <String>['-NoProfile', '-STA', '-Command', script],
    );
    final stderr = (result.stderr as String).trim();
    if (stderr.isNotEmpty) onDebug?.call('PICK_FILE stderr: $stderr');

    final path = (result.stdout as String).trim();
    onDebug?.call('PICK_FILE exit=${result.exitCode} path="$path"');
    return path.isEmpty ? null : path;
  } catch (error) {
    onDebug?.call('PICK_FILE failed: $error');
    return null;
  }
}