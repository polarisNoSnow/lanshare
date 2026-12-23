import 'package:lanshare_core/core.dart';
import 'package:platform_contracts/platform_contracts.dart';
import 'package:test/test.dart';

/// 聊天测试不落盘，只实现接口占位；需要真实存储的用例单独注入 MemoryLocalStore。
class _NullStorage implements StorageAdapter {
  @override
  Future<String> defaultSaveDirectory() async => 'mem://downloads';

  @override
  Future<int> freeBytes(String directory) async => 1 << 30;

  @override
  Future<bool> exists(String path) async => false;

  @override
  Future<WriteSink> openSink(String path) async =>
      throw UnsupportedError('聊天测试不使用文件写入');
}

ChatMessage _message({
  required String id,
  String peerId = 'peer-a',
  String text = '你好',
  ChatMessageKind kind = ChatMessageKind.text,
  bool outgoing = true,
  DateTime? sentAt,
}) =>
    ChatMessage(
      id: id,
      peerDeviceId: peerId,
      peerName: '同事的电脑',
      kind: kind,
      text: text,
      sentAt: sentAt ?? DateTime.fromMillisecondsSinceEpoch(1797000000000),
      state: outgoing ? ChatDeliveryState.sending : ChatDeliveryState.received,
      outgoing: outgoing,
    );

Device _target(int port) => Device(
      deviceId: 'peer-a',
      name: '同事的电脑',
      platform: AppPlatform.windows,
      host: '127.0.0.1',
      port: port,
      protoVersion: kProtocolVersion,
      lastSeen: DateTime.now(),
    );

void main() {
  group('ChatMessage 序列化', () {
    test('线上传输体往返后保留内容与时间', () {
      final origin = _message(id: 'a' * 32, text: '带中文的消息');
      final restored = ChatMessage.fromWireJson(
        origin.toWireJson(),
        peerDeviceId: 'peer-a',
        fallbackPeerName: '对端',
      );

      expect(restored.id, origin.id);
      expect(restored.text, '带中文的消息');
      expect(restored.sentAt, origin.sentAt);
      expect(restored.outgoing, isFalse);
      expect(restored.state, ChatDeliveryState.received);
    });

    test('本地存储结构保留投递状态与错误码', () {
      final origin = _message(id: 'b' * 32).copyWith(
        state: ChatDeliveryState.failed,
        errorCode: TransferErrorCode.networkInterrupted.wireCode,
      );
      final restored = ChatMessage.fromJson(origin.toJson());

      expect(restored.state, ChatDeliveryState.failed);
      expect(restored.errorCode, 'NET_INTERRUPTED');
      expect(restored.error?.code, TransferErrorCode.networkInterrupted);
      expect(restored.outgoing, isTrue);
    });

    test('线上 payload 里的 sender 不能顶替握手得到的设备名', () {
      final restored = ChatMessage.fromWireJson(
        <String, Object?>{'id': 'c' * 32, 'text': 'hi', 'ts': 1},
        peerDeviceId: 'peer-a',
        fallbackPeerName: '握手名',
      );
      expect(restored.peerName, '握手名');
    });
  });

  group('ChatRepository', () {
    late MemoryLocalStore store;
    late ChatRepository repository;

    setUp(() async {
      store = MemoryLocalStore();
      repository = ChatRepository(store: store);
      await repository.load();
    });

    test('发送中的消息先入库为 sending', () {
      final message = repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '在吗',
      );
      expect(message.state, ChatDeliveryState.sending);
      expect(repository.messages, hasLength(1));
    });

    test('收到确认后变为 sent，失败后变为 failed 并带原因', () {
      final first = repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '第一条',
      );
      final second = repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '第二条',
      );

      repository.markSent(first.id);
      repository.markFailed(second.id, code: TransferErrorCode.networkInterrupted);

      expect(repository.byId(first.id)!.state, ChatDeliveryState.sent);
      expect(repository.byId(second.id)!.state, ChatDeliveryState.failed);
      expect(repository.byId(second.id)!.errorCode, 'NET_INTERRUPTED');
    });

    test('同一条消息重试两次不会产生重复气泡', () {
      final incoming = _message(id: 'd' * 32, outgoing: false);
      expect(repository.addIncoming(incoming), isNotNull);
      expect(repository.addIncoming(incoming), isNull);
      expect(repository.messages, hasLength(1));
    });

    test('文件传输记录按会话去重', () {
      ChatMessage? record() => repository.addFileRecord(
            sessionId: 'e' * 32,
            peerDeviceId: 'peer-a',
            peerName: '同事的电脑',
            fileName: '方案.pdf',
            sizeBytes: 1024,
            outgoing: false,
            succeeded: true,
          );

      expect(record(), isNotNull);
      expect(record(), isNull);
      expect(repository.messages, hasLength(1));
      expect(repository.messages.single.kind, ChatMessageKind.file);
      expect(repository.messages.single.state, ChatDeliveryState.sent);
    });

    test('写入存储后重新加载能还原全部消息', () async {
      repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '第一条',
      );
      final incoming = _message(
        id: 'f' * 32,
        outgoing: false,
        text: '第二条',
        sentAt: DateTime.now().add(const Duration(seconds: 1)),
      );
      repository.addIncoming(incoming);
      await repository.flush();

      expect(store.values.containsKey(ChatRepository.storageKey), isTrue);

      final restored = ChatRepository(store: store);
      await restored.load();
      expect(restored.messages, hasLength(2));
      expect(restored.messages.map((message) => message.text), <String>['第一条', '第二条']);
    });

    test('重启后残留的 sending 消息回落为失败，不会一直转圈', () async {
      final message = repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '发不出去的消息',
      );
      await repository.flush();

      final restored = ChatRepository(store: store);
      await restored.load();

      final loaded = restored.byId(message.id)!;
      expect(loaded.state, ChatDeliveryState.failed);
      expect(loaded.errorCode, 'NET_INTERRUPTED');
    });

    test('存储内容损坏时按空历史启动', () async {
      await store.write(ChatRepository.storageKey, '{不是合法 json');
      final broken = ChatRepository(store: store);
      await broken.load();
      expect(broken.messages, isEmpty);
    });

    test('会话按最后消息时间倒序，并标记在线状态', () {
      final now = DateTime.now();
      repository.addOutgoingText(
        peerDeviceId: 'peer-a',
        peerName: '同事的电脑',
        text: '旧消息',
        sentAt: now.subtract(const Duration(minutes: 10)),
      );
      repository.addOutgoingText(
        peerDeviceId: 'peer-b',
        peerName: '会议室平板',
        text: '新消息',
        sentAt: now,
      );

      final conversations = repository.conversations(<String>{'peer-b'});
      expect(conversations.map((item) => item.peerDeviceId), <String>['peer-b', 'peer-a']);
      expect(conversations.first.online, isTrue);
      expect(conversations.last.online, isFalse);
    });
  });

  group('端到端发送', () {
    late TransferEngine sender;
    late TransferEngine receiver;

    setUp(() async {
      receiver = TransferEngine(
        identity: const DeviceIdentity(
          deviceId: 'peer-a',
          deviceName: '同事的电脑',
          platform: AppPlatform.windows,
        ),
        storage: _NullStorage(),
        controlPort: 47300,
      );
      await receiver.start();

      sender = TransferEngine(
        identity: const DeviceIdentity(
          deviceId: 'local',
          deviceName: '本机',
          platform: AppPlatform.windows,
        ),
        storage: _NullStorage(),
        controlPort: 47310,
      );
      await sender.start();
    });

    tearDown(() async {
      await sender.dispose();
      await receiver.dispose();
    });

    test('对方收到消息并回 ack，发送端拿到成功结果', () async {
      final received = receiver.incomingChats.first;
      final result = await sender.sendChat(
        target: _target(receiver.port),
        message: _message(id: '1' * 32, text: '晚点一起吃饭？'),
      );

      expect(result.succeeded, isTrue);

      final incoming = await received;
      expect(incoming.id, '1' * 32);
      expect(incoming.text, '晚点一起吃饭？');
      expect(incoming.outgoing, isFalse);
      expect(incoming.state, ChatDeliveryState.received);
      expect(incoming.peerDeviceId, 'local');
    });

    test('对端不可达时返回失败原因而不是抛异常', () async {
      await receiver.dispose();

      final result = await sender.sendChat(
        target: _target(47399),
        message: _message(id: '2' * 32),
      );

      expect(result.succeeded, isFalse);
      expect(result.error, isNotNull);
    });
  });
}