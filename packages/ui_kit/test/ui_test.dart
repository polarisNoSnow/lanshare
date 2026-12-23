import 'package:flutter_test/flutter_test.dart';
import 'package:lanshare_core/core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:platform_contracts/platform_contracts.dart';
import 'package:ui_kit/ui_kit.dart';

Device _device({
  String id = 'peer-1',
  String name = '设计部台式机',
  AppPlatform platform = AppPlatform.windows,
}) =>
    Device(
      deviceId: id,
      name: name,
      platform: platform,
      host: '192.168.1.23',
      port: 45873,
      protoVersion: kProtocolVersion,
      lastSeen: DateTime(2026, 1, 1),
    );

TransferSession _session({
  TransferState state = TransferState.transferring,
  int transferred = 512 * 1024,
  int total = 4 * 1024 * 1024,
  double speed = 2 * 1024 * 1024,
  Duration? eta = const Duration(seconds: 12),
  TransferError? error,
}) =>
    TransferSession(
      sessionId: 's1',
      direction: TransferDirection.send,
      peerDeviceId: 'peer-1',
      peerName: '设计部台式机',
      fileName: '季度报告.pdf',
      totalBytes: total,
      transferredBytes: transferred,
      state: state,
      bytesPerSecond: speed,
      eta: eta,
      error: error,
    );

Widget _wrap(Widget child) => MaterialApp(theme: AppTheme.light(), home: child);

ChatMessage _chat({
  String id = 'm1',
  bool outgoing = true,
  ChatDeliveryState state = ChatDeliveryState.sent,
  String text = '你好',
  ChatMessageKind kind = ChatMessageKind.text,
  int size = 0,
  String? errorCode,
}) =>
    ChatMessage(
      id: id,
      peerDeviceId: 'peer-1',
      peerName: '设计部台式机',
      kind: kind,
      text: text,
      sizeBytes: size,
      sentAt: DateTime(2026, 1, 1, 9, 30),
      state: state,
      outgoing: outgoing,
      errorCode: errorCode,
    );

void main() {
  group('格式化', () {
    test('字节单位换算', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    });

    test('剩余时间在 3 秒内不显示数字', () {
      expect(formatEta(null), '计算中…');
      expect(formatEta(const Duration(seconds: 2)), '即将完成');
      expect(formatEta(const Duration(seconds: 45)), '约 45 秒');
      expect(formatEta(const Duration(minutes: 3)), '约 3 分钟');
    });

    test('速度为 0 时显示占位符', () {
      expect(formatSpeed(0), '--');
    });
  });

  group('主页', () {
    testWidgets('无设备时展示引导文案', (tester) async {
      await tester.pumpWidget(_wrap(
        LanShareHomePage(
          selfName: '我的电脑',
          localAddress: '192.168.1.10',
          devices: const <Device>[],
          sessions: const <TransferSession>[],
        ),
      ));

      expect(find.text('我的电脑'), findsOneWidget);
      expect(find.text('正在查找同网段设备…'), findsOneWidget);
      expect(find.text('在线设备'), findsOneWidget);
    });

    testWidgets('有设备时渲染卡片并可点击', (tester) async {
      Device? tapped;
      await tester.pumpWidget(_wrap(
        LanShareHomePage(
          selfName: '我的电脑',
          devices: <Device>[
            _device(),
            _device(id: 'peer-2', name: '会议室 iPad', platform: AppPlatform.android),
          ],
          sessions: const <TransferSession>[],
          onOpenChat: (device) => tapped = device,
        ),
      ));

      expect(find.text('设计部台式机'), findsOneWidget);
      expect(find.text('会议室 iPad'), findsOneWidget);
      expect(find.text('正在查找同网段设备…'), findsNothing);

      await tester.tap(find.text('会议室 iPad'));
      await tester.pump();
      expect(tapped?.deviceId, 'peer-2');
    });

    testWidgets('传输任务展示进度、速度与剩余时间', (tester) async {
      await tester.pumpWidget(_wrap(
        LanShareHomePage(
          selfName: '我的电脑',
          devices: const <Device>[],
          sessions: <TransferSession>[_session()],
        ),
      ));

      expect(find.text('季度报告.pdf'), findsOneWidget);
      expect(find.text('传输中'), findsOneWidget);
      expect(find.textContaining('12%'), findsOneWidget);
      expect(find.textContaining('2.0 MB/s'), findsOneWidget);
      expect(find.textContaining('约 12 秒'), findsOneWidget);
    });

    testWidgets('失败时展示具体原因', (tester) async {
      await tester.pumpWidget(_wrap(
        LanShareHomePage(
          selfName: '我的电脑',
          devices: const <Device>[],
          sessions: <TransferSession>[
            _session(
              state: TransferState.failed,
              total: 1024,
              transferred: 0,
              error: const TransferError(TransferErrorCode.diskFull),
            ),
          ],
        ),
      ));

      expect(find.text('传输失败'), findsOneWidget);
      expect(find.text('接收方存储空间不足'), findsOneWidget);
    });

    testWidgets('完成后在状态栏显示完成', (tester) async {
      await tester.pumpWidget(_wrap(
        LanShareHomePage(
          selfName: '我的电脑',
          devices: const <Device>[],
          sessions: <TransferSession>[
            _session(state: TransferState.completed, transferred: 4 * 1024 * 1024),
          ],
        ),
      ));

      expect(find.text('已完成'), findsOneWidget);
    });
  });

  group('接收确认弹窗', () {
    testWidgets('点击接收返回 true', (tester) async {
      bool? result;
      await tester.pumpWidget(_wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showIncomingOfferDialog(
                context,
                IncomingOffer(
                  sessionId: 's1',
                  peerDeviceId: 'peer-1',
                  peerName: '设计部台式机',
                  file: const FileEntry(name: '方案.docx', sizeBytes: 2048),
                  receivedAt: DateTime(2026, 1, 1),
                ),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ));

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('接收文件？'), findsOneWidget);
      expect(find.text('方案.docx'), findsOneWidget);
      expect(find.text('2.0 KB'), findsOneWidget);

      await tester.tap(find.text('接收'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('点击拒绝返回 false', (tester) async {
      bool? result;
      await tester.pumpWidget(_wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showIncomingOfferDialog(
                context,
                IncomingOffer(
                  sessionId: 's1',
                  peerDeviceId: 'peer-1',
                  peerName: '设计部台式机',
                  file: const FileEntry(name: '方案.docx', sizeBytes: 2048),
                  receivedAt: DateTime(2026, 1, 1),
                ),
              );
            },
            child: const Text('打开'),
          ),
        ),
      ));

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('拒绝'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('聊天页', () {
    testWidgets('发送中、已送达、失败三种状态图标各自出现一次', (tester) async {
      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: <ChatMessage>[
          _chat(id: 'a', state: ChatDeliveryState.sending, text: '正在发送'),
          _chat(id: 'b', state: ChatDeliveryState.sent, text: '已经送到'),
          _chat(
            id: 'c',
            state: ChatDeliveryState.failed,
            text: '发送失败',
            errorCode: 'NET_INTERRUPTED',
          ),
        ],
      )));

      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.byIcon(Icons.error), findsOneWidget);
    });

    testWidgets('失败气泡右侧显示重试按钮，点击回传消息 id', (tester) async {
      String? retried;
      final id = 'f' * 32;

      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: <ChatMessage>[
          _chat(
            id: id,
            state: ChatDeliveryState.failed,
            text: '发不出去',
            errorCode: 'NET_INTERRUPTED',
          ),
        ],
        onRetry: (value) => retried = value,
      )));

      expect(find.byIcon(Icons.refresh), findsOneWidget);
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump();
      expect(retried, id);
    });

    testWidgets('已送达的消息不出现重试按钮', (tester) async {
      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: <ChatMessage>[_chat(state: ChatDeliveryState.sent)],
        onRetry: (_) {},
      )));

      expect(find.byIcon(Icons.refresh), findsNothing);
    });

    testWidgets('输入文字后可发送，内容裁掉首尾空格', (tester) async {
      String? sent;

      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: const <ChatMessage>[],
        onSendText: (text) => sent = text,
      )));

      expect(find.text('还没有消息，给 设计部台式机 说句话吧'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  晚点聊  ');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pump();

      expect(sent, '晚点聊');
      // 发送后输入框应当清空，避免重复发同一条。
      expect(find.text('晚点聊'), findsNothing);
    });

    testWidgets('文件消息展示文件名与大小', (tester) async {
      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: <ChatMessage>[
          _chat(
            kind: ChatMessageKind.file,
            text: '季度报告.pdf',
            size: 2 * 1024 * 1024,
            outgoing: false,
          ),
        ],
      )));

      expect(find.text('季度报告.pdf'), findsOneWidget);
      expect(find.textContaining('2.0 MB'), findsOneWidget);
    });

    testWidgets('离线时文件按钮禁用并提示已离线', (tester) async {
      await tester.pumpWidget(_wrap(ChatPage(
        peerName: '设计部台式机',
        messages: const <ChatMessage>[],
        online: false,
        onSendText: (_) {},
        onSendFile: () {},
      )));

      expect(find.text('已离线'), findsOneWidget);
      final button = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.attach_file),
          matching: find.byType(IconButton),
        ),
      );
      expect(button.onPressed, isNull);
    });
  });
}