import 'package:platform_contracts/platform_contracts.dart';

import '../domain/file_entry.dart';

class HelloMessage {
  const HelloMessage({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.protoVersion,
  });

  final String deviceId;
  final String name;
  final AppPlatform platform;
  final String protoVersion;

  Map<String, Object?> toJson() => {
        'device_id': deviceId,
        'name': name,
        'platform': platform.wireName,
        'ver': protoVersion,
      };

  factory HelloMessage.fromJson(Map<String, Object?> json) => HelloMessage(
        deviceId: json['device_id'] as String? ?? '',
        name: json['name'] as String? ?? '未知设备',
        platform: AppPlatform.fromWire(json['platform'] as String?),
        protoVersion: json['ver'] as String? ?? '0.0',
      );
}

class OfferMessage {
  const OfferMessage({required this.file, this.senderName = ''});

  final FileEntry file;
  final String senderName;

  Map<String, Object?> toJson() => {
        'file': file.toJson(),
        if (senderName.isNotEmpty) 'sender': senderName,
      };

  factory OfferMessage.fromJson(Map<String, Object?> json) => OfferMessage(
        file: FileEntry.fromJson(
          (json['file'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{},
        ),
        senderName: json['sender'] as String? ?? '',
      );
}

class OfferResponseMessage {
  const OfferResponseMessage({required this.accepted, this.errorCode});

  final bool accepted;
  final String? errorCode;

  Map<String, Object?> toJson() => {
        'accepted': accepted,
        if (errorCode != null) 'error': errorCode,
      };

  factory OfferResponseMessage.fromJson(Map<String, Object?> json) => OfferResponseMessage(
        accepted: json['accepted'] == true,
        errorCode: json['error'] as String?,
      );
}

class AckMessage {
  const AckMessage({required this.bytes});

  /// 接收端已落盘的累计字节数，发送端据此推进滑动窗口。
  final int bytes;

  Map<String, Object?> toJson() => {'bytes': bytes};

  factory AckMessage.fromJson(Map<String, Object?> json) =>
      AckMessage(bytes: (json['bytes'] as num?)?.toInt() ?? 0);
}

class CompleteMessage {
  const CompleteMessage({required this.sha256, required this.sizeBytes});

  final String sha256;
  final int sizeBytes;

  Map<String, Object?> toJson() => {'sha256': sha256, 'size': sizeBytes};

  factory CompleteMessage.fromJson(Map<String, Object?> json) => CompleteMessage(
        sha256: json['sha256'] as String? ?? '',
        sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      );
}

class ResultMessage {
  const ResultMessage({required this.ok, this.errorCode, this.detail});

  final bool ok;
  final String? errorCode;
  final String? detail;

  Map<String, Object?> toJson() => {
        'ok': ok,
        if (errorCode != null) 'error': errorCode,
        if (detail != null) 'detail': detail,
      };

  factory ResultMessage.fromJson(Map<String, Object?> json) => ResultMessage(
        ok: json['ok'] == true,
        errorCode: json['error'] as String?,
        detail: json['detail'] as String?,
      );
}
