/// 待传输文件条目，OFFER 帧的描述体。
class FileEntry {
  const FileEntry({required this.name, required this.sizeBytes, this.sha256});

  final String name;
  final int sizeBytes;

  /// 发送端可在 OFFER 阶段给出预计算摘要；为空表示由 COMPLETE 阶段提供。
  final String? sha256;

  Map<String, Object?> toJson() => {
        'name': name,
        'size': sizeBytes,
        if (sha256 != null) 'sha256': sha256,
      };

  factory FileEntry.fromJson(Map<String, Object?> json) => FileEntry(
        name: json['name'] as String? ?? 'unnamed',
        sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
        sha256: json['sha256'] as String?,
      );
}
