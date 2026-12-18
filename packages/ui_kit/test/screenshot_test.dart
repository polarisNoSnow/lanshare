import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lanshare_core/core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_contracts/platform_contracts.dart';
import 'package:ui_kit/ui_kit.dart';

/// 用系统字体渲染截图，否则中文会显示成方块。
Future<void> _loadFonts() async {
  const candidates = <String>[
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\simhei.ttf',
  ];
  for (final path in candidates) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    final loader = FontLoader('Roboto')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
    break;
  }

  // 图标字体缺失时 Icon 会渲染成方块，截图验收不可用。
  final iconFont = File(
    r'D:\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  );
  if (iconFont.existsSync()) {
    final bytes = await iconFont.readAsBytes();
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('主页截图：有设备与进行中任务', (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      debugShowCheckedModeBanner: false,
      home: LanShareHomePage(
        selfName: '我的笔记本',
        localAddress: '192.168.1.10',
        devices: <Device>[
          Device(
            deviceId: 'p1',
            name: '设计部台式机',
            platform: AppPlatform.windows,
            host: '192.168.1.23',
            port: 45873,
            protoVersion: kProtocolVersion,
            lastSeen: DateTime(2026, 1, 1),
          ),
          Device(
            deviceId: 'p2',
            name: '会议室 iPad',
            platform: AppPlatform.android,
            host: '192.168.1.31',
            port: 45873,
            protoVersion: kProtocolVersion,
            lastSeen: DateTime(2026, 1, 1),
          ),
          Device(
            deviceId: 'p3',
            name: 'MacBook Pro',
            platform: AppPlatform.macos,
            host: '192.168.1.44',
            port: 45873,
            protoVersion: kProtocolVersion,
            lastSeen: DateTime(2026, 1, 1),
          ),
        ],
        sessions: <TransferSession>[
          const TransferSession(
            sessionId: 's1',
            direction: TransferDirection.send,
            peerDeviceId: 'p1',
            peerName: '设计部台式机',
            fileName: '2026 年度产品规划.pdf',
            totalBytes: 86 * 1024 * 1024,
            transferredBytes: 41 * 1024 * 1024,
            state: TransferState.transferring,
            bytesPerSecond: 12.4 * 1024 * 1024,
            eta: Duration(seconds: 4),
          ),
          const TransferSession(
            sessionId: 's2',
            direction: TransferDirection.receive,
            peerDeviceId: 'p2',
            peerName: '会议室 iPad',
            fileName: '会议录音.m4a',
            totalBytes: 2 * 1024 * 1024,
            transferredBytes: 0,
            state: TransferState.failed,
            error: TransferError(TransferErrorCode.diskFull),
          ),
        ],
      ),
    ));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LanShareHomePage),
      matchesGoldenFile('goldens/home.png'),
    );
  });

  testWidgets('主页截图：无设备空态', (tester) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      debugShowCheckedModeBanner: false,
      home: LanShareHomePage(
        selfName: '我的笔记本',
        localAddress: '192.168.1.10',
        devices: const <Device>[],
        sessions: const <TransferSession>[],
      ),
    ));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(LanShareHomePage),
      matchesGoldenFile('goldens/home_empty.png'),
    );
  });
}