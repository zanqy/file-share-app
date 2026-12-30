import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/model.dart';
import '../core/protocol.dart';
import 'transferTransport.dart';

const int defaultTransferPort = 45873;

class LocalTcpTransport implements TransferTransport {
  LocalTcpTransport.connect({
    required this.address,
    this.port = defaultTransferPort,
  }) : _server = null;

  LocalTcpTransport._(this._server, this.address, this.port) {
    _server!.listen(
      (socket) {
        if (_acceptWaiters.isNotEmpty) {
          _acceptWaiters.removeAt(0).complete(TcpTransferChannel(socket));
        } else {
          _pendingSockets.add(socket);
        }
      },
      onError: (Object error, StackTrace stack) {
        for (final waiter in _acceptWaiters) {
          if (!waiter.isCompleted) waiter.completeError(error, stack);
        }
        _acceptWaiters.clear();
      },
    );
  }

  static Future<LocalTcpTransport> listen({
    InternetAddress? address,
    int port = defaultTransferPort,
  }) async {
    final bindAddress = address ?? InternetAddress.anyIPv4;
    final server = await ServerSocket.bind(bindAddress, port);
    return LocalTcpTransport._(server, server.address, server.port);
  }

  final ServerSocket? _server;
  final InternetAddress address;
  final int port;
  final List<Socket> _pendingSockets = [];
  final List<Completer<TransferChannel>> _acceptWaiters = [];

  @override
  Future<TransferChannel> open(TransferPlan plan) async {
    if (_server != null) {
      throw StateError('Sisi penerima harus memakai accept(), bukan open()');
    }
    final socket = await Socket.connect(
      address,
      port,
      timeout: const Duration(seconds: 10),
    );
    return TcpTransferChannel(socket);
  }

  Future<TransferChannel> accept() async {
    if (_server == null) {
      throw StateError('Sisi pengirim tidak bisa menerima koneksi');
    }
    if (_pendingSockets.isNotEmpty) {
      return TcpTransferChannel(_pendingSockets.removeAt(0));
    }
    final completer = Completer<TransferChannel>();
    _acceptWaiters.add(completer);
    return completer.future;
  }

  Future<void> close() async {
    for (final socket in _pendingSockets) {
      socket.destroy();
    }
    _pendingSockets.clear();
    for (final waiter in _acceptWaiters) {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('Transport ditutup'));
      }
    }
    _acceptWaiters.clear();
    await _server?.close();
  }
}

class TcpTransferChannel implements TransferChannel {
  TcpTransferChannel(this._socket) {
    _subscription = _socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  final Socket _socket;
  late final StreamSubscription<Uint8List> _subscription;
  final List<int> _buffer = <int>[];
  final StreamController<ProtocolMessage> _messages =
      StreamController<ProtocolMessage>();
  final StreamController<List<int>> _data = StreamController<List<int>>.broadcast();
  final StreamController<FileAckPayload> _acks =
      StreamController<FileAckPayload>.broadcast();
  bool _closed = false;

  @override
  Stream<ProtocolMessage> get messages => _messages.stream;

  @override
  Stream<List<int>> get data => _data.stream;

  @override
  Stream<FileAckPayload> get acks => _acks.stream;

  @override
  Future<void> send(MessageKind kind, List<int> payload) async {
    if (_closed) throw StateError('Channel sudah ditutup');
    final frame = encodeMessage(kind, payload);
    final bytes = frame.buffer.asUint8List(frame.offsetInBytes, frame.lengthInBytes);
    _socket.add(bytes);
    await _socket.flush();
  }

  @override
  Future<void> sendEnd() => send(MessageKind.fileEnd, const []);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _subscription.cancel();
    _socket.destroy();
    if (!_messages.isClosed) _messages.close();
    if (!_data.isClosed) _data.close();
    if (!_acks.isClosed) _acks.close();
  }

  void _onData(Uint8List chunk) {
    _buffer.addAll(chunk);
    _drainFrames();
  }

  void _drainFrames() {
    while (true) {
      if (_buffer.length < 8) return;
      if (_buffer[0] != 0x46 ||
          _buffer[1] != 0x53 ||
          _buffer[2] != 0x48 ||
          _buffer[3] != 0x31) {
        _fail(const FormatException('Magic frame tidak dikenal'));
        return;
      }
      final headerLength =
          (_buffer[4] << 24) | (_buffer[5] << 16) | (_buffer[6] << 8) | _buffer[7];
      if (headerLength < 0 || _buffer.length < 8 + headerLength) return;
      final int payloadLength;
      try {
        final header = jsonDecode(
          utf8.decode(_buffer.sublist(8, 8 + headerLength)),
        ) as Map<String, dynamic>;
        final length = header['length'];
        if (length is! int || length < 0) {
          _fail(const FormatException('Panjang payload tidak valid'));
          return;
        }
        payloadLength = length;
      } catch (error) {
        _fail(FormatException('Header frame rusak: $error'));
        return;
      }
      final total = 8 + headerLength + payloadLength;
      if (_buffer.length < total) return;
      final frameBytes =
          Uint8List.fromList(_buffer.sublist(0, total));
      _buffer.removeRange(0, total);
      final message = decodeMessage(ByteData.sublistView(frameBytes));
      if (message == null) {
        _fail(const FormatException('Frame tidak bisa didekode'));
        return;
      }
      if (!_messages.isClosed) _messages.add(message);
      if (message.header.kind == MessageKind.fileChunk) {
        if (!_data.isClosed) _data.add(message.payload);
      } else if (message.header.kind == MessageKind.fileAck) {
        if (!_acks.isClosed) _acks.add(decodeFileAckPayload(message.payload));
      }
    }
  }

  void _fail(Object error) {
    if (!_messages.isClosed) _messages.addError(error);
    close();
  }

  void _onError(Object error, StackTrace stack) {
    if (!_messages.isClosed) _messages.addError(error, stack);
  }

  void _onDone() {
    if (!_messages.isClosed) _messages.close();
    if (!_data.isClosed) _data.close();
    if (!_acks.isClosed) _acks.close();
    _closed = true;
  }
}
