import 'dart:convert';
import 'dart:typed_data';

import 'package:fileshareapp/core/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> _bytes(ByteData data) =>
    data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

void main() {
  test('round-trips every message kind', () {
    for (final kind in MessageKind.values) {
      final payload = utf8.encode('payload-$kind');
      final encoded = encodeMessage(kind, payload);
      final decoded = decodeMessage(encoded);
      expect(decoded, isNotNull, reason: 'kind $kind');
      expect(decoded!.header.magic, 'FSH1');
      expect(decoded.header.kind, kind);
      expect(decoded.header.payloadLength, payload.length);
      expect(decoded.payload, payload);
    }
  });

  test('round-trips empty payload', () {
    final encoded = encodeMessage(MessageKind.fileEnd, const []);
    final decoded = decodeMessage(encoded);
    expect(decoded, isNotNull);
    expect(decoded!.header.kind, MessageKind.fileEnd);
    expect(decoded.payload, isEmpty);
  });

  test('encode uses magic + big-endian header length', () {
    final encoded = encodeMessage(MessageKind.textRequest, utf8.encode('hi'));
    final bytes = _bytes(encoded);
    expect(bytes.sublist(0, 4), utf8.encode('FSH1'));
    final headerLen = ByteData.sublistView(encoded, 4, 8).getUint32(0);
    expect(headerLen, greaterThan(0));
    final header = jsonDecode(
      utf8.decode(bytes.sublist(8, 8 + headerLen)),
    ) as Map<String, dynamic>;
    expect(header['kind'], 'textRequest');
    expect(header['length'], 2);
  });

  test('decode rejects wrong magic', () {
    final encoded = encodeMessage(MessageKind.fileMeta, const [1, 2]);
    final bytes = _bytes(encoded);
    bytes[0] = 0x58; // X
    expect(decodeMessage(ByteData.sublistView(Uint8List.fromList(bytes))), isNull);
  });

  test('decode rejects truncated frame', () {
    final encoded = encodeMessage(MessageKind.fileChunk, const [1, 2, 3]);
    final bytes = _bytes(encoded);
    expect(
      decodeMessage(ByteData.sublistView(Uint8List.fromList(bytes.sublist(0, 3)))),
      isNull,
    );
    expect(
      decodeMessage(ByteData.sublistView(Uint8List.fromList(bytes.sublist(0, 9)))),
      isNull,
    );
  });

  test('decode rejects truncated payload', () {
    final encoded = encodeMessage(MessageKind.fileMeta, const [1, 2, 3, 4]);
    final bytes = _bytes(encoded);
    final truncated = bytes.sublist(0, bytes.length - 2);
    expect(
      decodeMessage(ByteData.sublistView(Uint8List.fromList(truncated))),
      isNull,
    );
  });

  test('decode rejects malformed header json', () {
    final header = utf8.encode('{oops');
    final out = BytesBuilder()
      ..add(utf8.encode('FSH1'))
      ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
      ..add(header);
    expect(decodeMessage(ByteData.sublistView(out.toBytes())), isNull);
  });

  test('payload models hold data', () {
    const meta = FileMetaPayload(
      name: 'a.txt',
      mimeType: 'text/plain',
      sizeBytes: 12,
    );
    expect(meta.name, 'a.txt');
    expect(meta.mimeType, 'text/plain');
    expect(meta.sizeBytes, 12);
    const ack = FileAckPayload(receivedBytes: 99);
    expect(ack.receivedBytes, 99);
  });
}
