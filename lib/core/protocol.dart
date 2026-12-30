import 'dart:convert';
import 'dart:typed_data';

const String protocolMagic = 'FSH1';

enum MessageKind {
  hello,
  accept,
  reject,
  fileMeta,
  fileChunk,
  fileAck,
  fileEnd,
  textRequest,
  textDeliver,
}

class MessageHeader {
  const MessageHeader({
    required this.magic,
    required this.kind,
    required this.payloadLength,
  });

  final String magic;
  final MessageKind kind;
  final int payloadLength;
}

class ProtocolMessage {
  const ProtocolMessage({required this.header, required this.payload});

  final MessageHeader header;
  final List<int> payload;
}

class FileMetaPayload {
  const FileMetaPayload({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
  });

  final String name;
  final String mimeType;
  final int sizeBytes;
}

class FileAckPayload {
  const FileAckPayload({required this.receivedBytes});

  final int receivedBytes;
}

/// Frame: b"FSH1" + uint32 big-endian JSON header length + JSON header + payload.
ByteData encodeMessage(MessageKind kind, List<int> payload) {
  final headerBytes = utf8.encode(
    jsonEncode({'kind': kind.name, 'length': payload.length}),
  );
  final total = 4 + 4 + headerBytes.length + payload.length;
  final out = ByteData(total);
  for (var i = 0; i < 4; i++) {
    out.setUint8(i, protocolMagic.codeUnitAt(i));
  }
  out.setUint32(4, headerBytes.length, Endian.big);
  for (var i = 0; i < headerBytes.length; i++) {
    out.setUint8(8 + i, headerBytes[i]);
  }
  final base = 8 + headerBytes.length;
  for (var i = 0; i < payload.length; i++) {
    out.setUint8(base + i, payload[i] & 0xFF);
  }
  return out;
}

ProtocolMessage? decodeMessage(ByteData bytes) {
  if (bytes.lengthInBytes < 8) return null;
  final magic = String.fromCharCodes(
    List.generate(4, (i) => bytes.getUint8(i)),
  );
  if (magic != protocolMagic) return null;
  final headerLength = bytes.getUint32(4, Endian.big);
  if (8 + headerLength > bytes.lengthInBytes) return null;
  final Map<String, dynamic> headerJson;
  try {
    final headerText = utf8.decode(
      List.generate(headerLength, (i) => bytes.getUint8(8 + i)),
    );
    final parsed = jsonDecode(headerText);
    if (parsed is! Map<String, dynamic>) return null;
    headerJson = parsed;
  } catch (_) {
    return null;
  }
  final kindName = headerJson['kind'];
  final payloadLength = headerJson['length'];
  if (kindName is! String || payloadLength is! int || payloadLength < 0) {
    return null;
  }
  MessageKind? kind;
  for (final value in MessageKind.values) {
    if (value.name == kindName) {
      kind = value;
      break;
    }
  }
  if (kind == null) return null;
  final payloadStart = 8 + headerLength;
  if (payloadStart + payloadLength != bytes.lengthInBytes) return null;
  final payload = List<int>.generate(
    payloadLength,
    (i) => bytes.getUint8(payloadStart + i),
  );
  return ProtocolMessage(
    header: MessageHeader(
      magic: magic,
      kind: kind,
      payloadLength: payloadLength,
    ),
    payload: payload,
  );
}
