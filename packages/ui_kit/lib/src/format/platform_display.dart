import 'package:material_ui/material_ui.dart';
import 'package:platform_contracts/platform_contracts.dart';

String platformLabel(AppPlatform platform) {
  switch (platform) {
    case AppPlatform.windows:
      return 'Windows';
    case AppPlatform.android:
      return 'Android';
    case AppPlatform.macos:
      return 'macOS';
    case AppPlatform.unknown:
      return '未知平台';
  }
}

IconData platformIcon(AppPlatform platform) {
  switch (platform) {
    case AppPlatform.windows:
      return Icons.desktop_windows_outlined;
    case AppPlatform.android:
      return Icons.phone_android_outlined;
    case AppPlatform.macos:
      return Icons.laptop_mac_outlined;
    case AppPlatform.unknown:
      return Icons.devices_other_outlined;
  }
}
