import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// 设置对话框的返回值：要么指定一个新目录，要么恢复默认。
class SaveDirectoryResult {
  const SaveDirectoryResult.custom(this.path) : restoreDefault = false;

  const SaveDirectoryResult.restoreDefault()
      : path = null,
        restoreDefault = true;

  final String? path;
  final bool restoreDefault;
}

/// 编辑接收文件保存目录。返回 null 表示用户没有做任何修改。
Future<SaveDirectoryResult?> showSaveDirectoryDialog(
  BuildContext context, {
  required String currentDirectory,
  required bool isCustom,
}) {
  return showDialog<SaveDirectoryResult>(
    context: context,
    builder: (dialogContext) {
      final controller = TextEditingController(text: currentDirectory);
      final theme = Theme.of(dialogContext);
      final muted = theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );

      return AlertDialog(
        title: const Text('接收目录'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '保存位置',
                hintText: '留空则使用系统默认目录',
              ),
            ),
            const SizedBox(height: AppTokens.space12),
            Text('接收的文件会直接保存到这里，重名时自动追加序号。', style: muted),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          if (isCustom)
            TextButton(
              onPressed: () => Navigator.of(dialogContext)
                  .pop(const SaveDirectoryResult.restoreDefault()),
              child: const Text('恢复默认'),
            ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              Navigator.of(dialogContext).pop(
                value.isEmpty
                    ? const SaveDirectoryResult.restoreDefault()
                    : SaveDirectoryResult.custom(value),
              );
            },
            child: const Text('保存'),
          ),
        ],
      );
    },
  );
}