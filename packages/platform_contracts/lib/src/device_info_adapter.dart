import 'models.dart';

/// 设备标识与名称。
///
/// [DeviceIdentity.deviceId] 必须持久化且跨重启不变，
/// 否则设备列表会出现同一台机器的重复条目。
abstract interface class DeviceInfoAdapter {
  Future<DeviceIdentity> loadIdentity();

  Future<DeviceIdentity> rename(String deviceName);
}
