import 'package:file_picker/file_picker.dart';

/// Android 文件选择：走系统文件面板（SAF）。
///
/// SAF 返回的是 content:// URI，插件会把文件复制到应用缓存目录，
/// 因此这里拿到的是可直接读取的真实路径。
/// 用户取消时返回 null（新版本 API 用空列表表示取消）。
Future<String?> pickFileWithDialog() async {
  try {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择要发送的文件',
      type: FileType.any,
    );
    if (files.isEmpty) return null;

    final path = files.first.path;
    if (path == null || path.isEmpty) return null;
    return path;
  } catch (_) {
    // 权限被拒或面板不可用时不阻断，交由上层提示未选择文件。
    return null;
  }
}