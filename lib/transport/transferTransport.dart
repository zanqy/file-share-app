import '../core/model.dart';
import '../core/protocol.dart';

abstract class TransferTransport {
  Future<TransferChannel> open(TransferPlan plan);
}

abstract class TransferChannel {
  /// Free-form payload from sender to receiver.
  Future<void> send(MessageKind kind, List<int> payload);

  /// Ends the current file item (sends `fileEnd`).
  Future<void> sendEnd();

  void close();

  /// All decoded frames received from the peer.
  Stream<ProtocolMessage> get messages;

  /// Convenience views over [messages].
  Stream<List<int>> get data;
  Stream<FileAckPayload> get acks;
}

FileAckPayload decodeFileAckPayload(List<int> payload) {
  if (payload.isEmpty) return const FileAckPayload(receivedBytes: 0);
  // Accept both UTF-8 JSON (used by the engine) and a 4-byte big-endian int.
  if (payload.length == 4) {
    final value = (payload[0] << 24) |
        (payload[1] << 16) |
        (payload[2] << 8) |
        payload[3];
    return FileAckPayload(receivedBytes: value);
  }
  final text = String.fromCharCodes(payload);
  final match = RegExp(r'"receivedBytes"\s*:\s*(\d+)').firstMatch(text);
  if (match != null) {
    return FileAckPayload(receivedBytes: int.parse(match.group(1)!));
  }
  return const FileAckPayload(receivedBytes: 0);
}

List<int> encodeFileAckPayload(FileAckPayload ack) {
  return '{"receivedBytes":${ack.receivedBytes}}'.codeUnits;
}
