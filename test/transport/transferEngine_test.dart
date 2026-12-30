import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fileshareapp/core/model.dart';
import 'package:fileshareapp/core/protocol.dart';
import 'package:fileshareapp/transport/transferEngine.dart';
import 'package:fileshareapp/transport/transferTransport.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeChannel implements TransferChannel {
  FakeChannel._();
  FakeChannel? _peer;
  final _messages = StreamController<ProtocolMessage>();
  final _data = StreamController<List<int>>.broadcast();
  final _acks = StreamController<FileAckPayload>.broadcast();
  bool _closed = false;

  static List<FakeChannel> pair() {
    final a = FakeChannel._();
    final b = FakeChannel._();
    a._peer = b;
    b._peer = a;
    return [a, b];
  }

  @override
  Stream<ProtocolMessage> get messages => _messages.stream;

  @override
  Stream<List<int>> get data => _data.stream;

  @override
  Stream<FileAckPayload> get acks => _acks.stream;

  @override
  Future<void> send(MessageKind kind, List<int> payload) async {
    if (_closed) throw StateError('closed');
    final msg = ProtocolMessage(
      header: MessageHeader(
        magic: protocolMagic,
        kind: kind,
        payloadLength: payload.length,
      ),
      payload: List<int>.from(payload),
    );
    // copy payload before scheduling delivery
    final copy = ProtocolMessage(
      header: msg.header,
      payload: List<int>.from(payload),
    );
    _peer?._deliver(copy);
  }

  void _deliver(ProtocolMessage message) {
    if (_closed || _messages.isClosed) return;
    _messages.add(message);
    if (message.header.kind == MessageKind.fileChunk) {
      _data.add(message.payload);
    } else if (message.header.kind == MessageKind.fileAck) {
      _acks.add(decodeFileAckPayload(message.payload));
    }
  }

  @override
  Future<void> sendEnd() => send(MessageKind.fileEnd, const []);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    if (!_messages.isClosed) _messages.close();
    if (!_data.isClosed) _data.close();
    if (!_acks.isClosed) _acks.close();
    final peer = _peer;
    if (peer != null && !peer._messages.isClosed) {
      peer._messages.close();
      if (!peer._data.isClosed) peer._data.close();
      if (!peer._acks.isClosed) peer._acks.close();
    }
  }
}

Future<File> _writeTempFile(Directory dir, String name, List<int> bytes) async {
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(bytes);
  return file;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('fshare-engine-');
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('sender sends fileMeta, chunks, then fileEnd after ack', () async {
    final src = await _writeTempFile(tmp, 'src.bin', List.generate(100, (i) => i));
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: [
        ShareItem(
          id: '1',
          name: 'src.bin',
          type: ItemType.file,
          sizeBytes: 100,
          uri: src.uri,
        ),
      ],
    );
    final pair = FakeChannel.pair();
    final sender = pair[0];
    final receiver = pair[1];
    final engine = TransferEngine(chunkSize: 32);
    final received = <ProtocolMessage>[];
    final sub = receiver.messages.listen((m) {
      received.add(m);
      if (m.header.kind == MessageKind.fileChunk) {
        final total = received
            .where((x) => x.header.kind == MessageKind.fileChunk)
            .fold<int>(0, (sum, x) => sum + x.payload.length);
        receiver.send(
          MessageKind.fileAck,
          encodeFileAckPayload(FileAckPayload(receivedBytes: total)),
        );
      }
    });

    final sendFuture = engine.sendPlan(plan, sender);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await sendFuture;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(received.first.header.kind, MessageKind.fileMeta);
    expect(received.last.header.kind, MessageKind.fileEnd);
    final chunks = received.where((m) => m.header.kind == MessageKind.fileChunk);
    expect(chunks.fold<int>(0, (s, m) => s + m.payload.length), 100);
    final meta = jsonDecode(utf8.decode(received.first.payload)) as Map<String, dynamic>;
    expect(meta['name'], 'src.bin');
    expect(meta['sizeBytes'], 100);
    await sub.cancel();
    sender.close();
  });

  test('end-to-end send and receive saves files in outDir', () async {
    final bytes = List.generate(300, (i) => i % 256);
    final src = await _writeTempFile(tmp, 'foto.jpg', bytes);
    final outDir = Directory('${tmp.path}/inbox');
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: [
        ShareItem(
          id: '1',
          name: 'foto.jpg',
          type: ItemType.image,
          sizeBytes: bytes.length,
          uri: src.uri,
        ),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine(chunkSize: 64);

    final receiveFuture = engine.receivePlan(pair[1], outDir: outDir);
    await Future<void>.delayed(Duration.zero);
    await engine.sendPlan(plan, pair[0]);
    pair[0].close();
    final items = await receiveFuture;

    expect(items, hasLength(1));
    expect(items.single.name, 'foto.jpg');
    expect(items.single.type, ItemType.image);
    expect(items.single.sizeBytes, bytes.length);
    final saved = File.fromUri(items.single.uri!);
    expect(await saved.readAsBytes(), bytes);
    expect(await outDir.list().where((e) => e.path.endsWith('.part')).toList(), isEmpty);
  });

  test('multiple items are transferred one by one', () async {
    final one = await _writeTempFile(tmp, 'a.txt', utf8.encode('satu'));
    final two = await _writeTempFile(tmp, 'b.bin', [9, 8, 7]);
    final outDir = Directory('${tmp.path}/multi');
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: [
        ShareItem(
          id: '1',
          name: 'a.txt',
          type: ItemType.file,
          sizeBytes: 4,
          uri: one.uri,
        ),
        ShareItem(
          id: '2',
          name: 'b.bin',
          type: ItemType.file,
          sizeBytes: 3,
          uri: two.uri,
        ),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine(chunkSize: 16);
    final receiveFuture = engine.receivePlan(pair[1], outDir: outDir);
    await Future<void>.delayed(Duration.zero);
    await engine.sendPlan(plan, pair[0]);
    pair[0].close();
    final items = await receiveFuture;
    expect(items.map((e) => e.name), ['a.txt', 'b.bin']);
    expect(await File.fromUri(items[0].uri!).readAsBytes(), utf8.encode('satu'));
    expect(await File.fromUri(items[1].uri!).readAsBytes(), [9, 8, 7]);
  });

  test('receiver ignores fileAck and still finalizes file', () async {
    final pair = FakeChannel.pair();
    final receiver = pair[1];
    final outDir = Directory('${tmp.path}/recv');
    final engine = TransferEngine();
    final receiveFuture = engine.receivePlan(receiver, outDir: outDir);
    await Future<void>.delayed(Duration.zero);

    final meta = utf8.encode(jsonEncode({'name': 'x.txt', 'mimeType': 'text/plain', 'sizeBytes': 3}));
    // directly inject frames into receiver's incoming stream via a sender channel
    final sender = pair[0];
    await sender.send(MessageKind.fileMeta, meta);
    await sender.send(MessageKind.fileChunk, [65, 66, 67]);
    await sender.send(
      MessageKind.fileAck,
      encodeFileAckPayload(const FileAckPayload(receivedBytes: 999)),
    );
    await sender.sendEnd();
    sender.close();
    final items = await receiveFuture;
    expect(items, hasLength(1));
    expect(await File.fromUri(items.single.uri!).readAsBytes(), [65, 66, 67]);
  });

  test('sender fails when fileAck does not match total', () async {
    final src = await _writeTempFile(tmp, 'bad.bin', List.filled(10, 1));
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: [
        ShareItem(
          id: '1',
          name: 'bad.bin',
          type: ItemType.file,
          sizeBytes: 10,
          uri: src.uri,
        ),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine(chunkSize: 4, ackTimeout: const Duration(seconds: 1));
    final receiver = pair[1];
    final sub = receiver.messages.listen((m) {
      if (m.header.kind == MessageKind.fileChunk) {
        receiver.send(
          MessageKind.fileAck,
          encodeFileAckPayload(const FileAckPayload(receivedBytes: 999)),
        );
      }
    });
    await expectLater(engine.sendPlan(plan, pair[0]), throwsA(isA<TransferException>()));
    await sub.cancel();
    pair[0].close();
  });

  test('truncated transfer fails and leaves no partial file', () async {
    final pair = FakeChannel.pair();
    final engine = TransferEngine();
    final outDir = Directory('${tmp.path}/truncated');
    final receiveFuture = engine.receivePlan(pair[1], outDir: outDir);
    await Future<void>.delayed(Duration.zero);
    final sender = pair[0];
    await sender.send(
      MessageKind.fileMeta,
      utf8.encode(jsonEncode({'name': 'putus.bin', 'mimeType': 'application/octet-stream', 'sizeBytes': 10})),
    );
    await sender.send(MessageKind.fileChunk, [1, 2, 3, 4]);
    sender.close();
    await expectLater(receiveFuture, throwsA(isA<TransferException>()));
    final remaining = await outDir.list().toList();
    expect(remaining, isEmpty);
  });

  test('sender waits for accept and receiver sees sender identity', () async {
    final outDir = Directory('${tmp.path}/handshake');
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: const [
        ShareItem(id: 't1', name: 'pesan.txt', type: ItemType.text, text: 'halo'),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine();
    String? askedId;
    final receiveFuture = engine.receivePlan(
      pair[1],
      outDir: outDir,
      onAccept: (senderId, senderName) async {
        askedId = '$senderId:$senderName';
        return true;
      },
    );
    await Future<void>.delayed(Duration.zero);
    await engine.sendPlan(
      plan,
      pair[0],
      senderId: 'dev-a',
      senderName: 'HP A',
    );
    pair[0].close();
    final items = await receiveFuture;
    expect(askedId, 'dev-a:HP A');
    expect(items, hasLength(1));
    expect(items.single.senderDeviceId, 'dev-a');
    expect(items.single.senderName, 'HP A');
  });

  test('receiver rejection fails the sender before any item is sent', () async {
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: const [
        ShareItem(id: 't1', name: 'pesan.txt', type: ItemType.text, text: 'halo'),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine();
    final receiveFuture = engine.receivePlan(
      pair[1],
      outDir: Directory('${tmp.path}/reject'),
      onAccept: (senderId, senderName) async => false,
    );
    await Future<void>.delayed(Duration.zero);
    await expectLater(
      engine.sendPlan(
        plan,
        pair[0],
        senderId: 'dev-a',
        senderName: 'HP A',
        handshakeTimeout: const Duration(seconds: 2),
      ),
      throwsA(
        isA<TransferException>().having(
          (e) => e.message,
          'message',
          contains('ditolak'),
        ),
      ),
    );
    await expectLater(receiveFuture, throwsA(isA<TransferException>()));
    pair[0].close();
  });

  test('text item is delivered as ShareItem text', () async {
    final outDir = Directory('${tmp.path}/text');
    final plan = TransferPlan(
      targetDeviceId: 'dev-b',
      items: const [
        ShareItem(id: 't1', name: 'pesan.txt', type: ItemType.text, text: 'halo dunia'),
      ],
    );
    final pair = FakeChannel.pair();
    final engine = TransferEngine();
    final receiveFuture = engine.receivePlan(pair[1], outDir: outDir);
    await Future<void>.delayed(Duration.zero);
    await engine.sendPlan(plan, pair[0]);
    pair[0].close();
    final items = await receiveFuture;
    expect(items, hasLength(1));
    expect(items.single.type, ItemType.text);
    expect(items.single.text, 'halo dunia');
  });
}
