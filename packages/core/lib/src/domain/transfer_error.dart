import 'dart:async';
import 'dart:io';

/// 传输失败原因。每一种都对应一条可直接展示给用户的文案，
/// 三端共用同一份映射，避免各端各写一套判断。
enum TransferErrorCode {
  networkInterrupted('NET_INTERRUPTED', '网络中断，连接已断开', true),
  diskFull('DISK_FULL', '接收方存储空间不足', false),
  fileLocked('FILE_LOCKED', '目标文件被其他程序占用', true),
  permissionDenied('PERMISSION_DENIED', '没有写入目标位置的权限', false),
  hashMismatch('HASH_MISMATCH', '文件校验失败，内容可能已损坏', true),
  userRejected('USER_REJECTED', '接收方拒绝了本次传输', false),
  timeout('TIMEOUT', '连接超时，对方无响应', true),
  protocolMismatch('PROTO_MISMATCH', '两端协议版本不兼容', false),
  cancelled('CANCELED', '传输已取消', false),
  unknown('UNKNOWN', '传输失败', true);

  const TransferErrorCode(this.wireCode, this.userMessage, this.isRetryable);

  /// 线上传递的错误码，跨版本稳定。
  final String wireCode;
  final String userMessage;
  final bool isRetryable;

  static TransferErrorCode fromWire(String? code) {
    for (final value in TransferErrorCode.values) {
      if (value.wireCode == code) return value;
    }
    return TransferErrorCode.unknown;
  }
}

class TransferError implements Exception {
  const TransferError(this.code, {this.detail});

  factory TransferError.fromCode(String? wireCode) =>
      TransferError(TransferErrorCode.fromWire(wireCode));

  final TransferErrorCode code;

  /// 平台原始信息，用于日志与详情展开，不直接作为主文案。
  final String? detail;

  String get userMessage =>
      detail == null ? code.userMessage : '${code.userMessage}（$detail）';

  bool get isRetryable => code.isRetryable;

  @override
  String toString() => 'TransferError(${code.wireCode}): $userMessage';
}

/// 把平台异常收敛成协议错误码。
///
/// errno 说明：28=ENOSPC、39/112=Windows 磁盘已满、5/13=无权限、
/// 32/33=Windows 文件被占用。
TransferError mapToTransferError(Object error) {
  if (error is TransferError) return error;
  if (error is SocketException) {
    return const TransferError(TransferErrorCode.networkInterrupted);
  }
  if (error is TimeoutException) {
    return const TransferError(TransferErrorCode.timeout);
  }
  if (error is FileSystemException) {
    switch (error.osError?.errorCode) {
      case 28:
      case 39:
      case 112:
        return TransferError(TransferErrorCode.diskFull, detail: error.message);
      case 5:
      case 13:
        return TransferError(TransferErrorCode.permissionDenied, detail: error.message);
      case 32:
      case 33:
        return TransferError(TransferErrorCode.fileLocked, detail: error.message);
      default:
        return TransferError(TransferErrorCode.permissionDenied, detail: error.message);
    }
  }
  return TransferError(TransferErrorCode.unknown, detail: error.toString());
}
