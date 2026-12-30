import 'dart:async';
import 'dart:io';
import 'dart:math';

import '../core/model.dart';
import '../inbox/inboxManager.dart';
import '../trust/trustStore.dart';
import 'localTcpTransport.dart';
import 'normalDiscovery.dart';
import 'transferEngine.dart';
import 'transferTransport.dart';

typedef ReceiveConfirmation = Future<bool> Function(
  String senderId,
  String senderName,
  ShareItem preview,
);

/// Runs the receiver side: listens for incoming transfers on TCP, asks for
/// confirmation from untrusted senders, stores accepted items in the inbox, and
/// broadcasts this device's discovery beacon on the local network.
class ReceiverService {
  ReceiverService({
    required this.inboxManager,
    required this.trustStore,
    required this.deviceId,
    required this.deviceName,
    this.port = defaultTransferPort,
    this.confirm,
  });

  final InboxManager inboxManager;
  final TrustStore trustStore;
  final String deviceId;
  final String deviceName;
  final int port;
  final ReceiveConfirmation? confirm;

  bool _running = false;
  LocalTcpTransport? _transport;
  RawDatagramSocket? _beaconSocket;
  Timer? _beaconTimer;

  bool get isRunning => _running;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      _transport = await LocalTcpTransport.listen(port: port);
      unawaited(_acceptLoop());
      await _startBeacon();
    } catch (_) {
      // Port already in use or no network permission; keep app usable.
      _running = false;
    }
  }

  Future<void> _startBeacon() async {
    try {
      final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      _beaconSocket = socket;
      final packet = encodeDiscoveryPacket(deviceId, deviceName);
      final payload = packet.buffer.asUint8List(
        packet.offsetInBytes,
        packet.lengthInBytes,
      );
      void announce() {
        if (!_running) return;
        try {
          socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
        } catch (_) {}
      }

      announce();
      _beaconTimer = Timer.periodic(const Duration(seconds: 1), (_) => announce());
    } catch (_) {}
  }

  Future<void> _acceptLoop() async {
    while (_running) {
      final transport = _transport;
      if (transport == null) break;
      TransferChannel channel;
      try {
        channel = await transport.accept();
      } catch (_) {
        break;
      }
      unawaited(_handle(channel));
    }
  }

  Future<void> _handle(TransferChannel channel) async {
    final tmp = Directory(
      '${inboxManager.baseDir.path}/.incoming/'
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}',
    );
    try {
      final engine = TransferEngine();
      ShareItem? preview;
      final items = await engine.receivePlan(
        channel,
        outDir: tmp,
        onAccept: (senderId, senderName) async {
          preview ??= ShareItem(
            id: 'preview',
            name: senderName.isEmpty ? 'Perangkat' : senderName,
            type: ItemType.text,
            text: 'Kiriman masuk',
          );
          if (senderId.isNotEmpty) {
            try {
              if (await trustStore.isTrusted(senderId)) return true;
            } catch (_) {}
          }
          final callback = confirm;
          if (callback == null) return false;
          return callback(
            senderId.isEmpty ? 'unknown' : senderId,
            senderName.isEmpty ? senderId : senderName,
            preview!,
          );
        },
      );
      for (final item in items) {
        final sender =
            (item.senderDeviceId == null || item.senderDeviceId!.isEmpty)
                ? 'unknown'
                : item.senderDeviceId!;
        await inboxManager.saveItem(item: item, deviceId: sender);
      }
      channel.close();
    } catch (_) {
      channel.close();
    } finally {
      try {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    _running = false;
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _beaconSocket?.close();
    _beaconSocket = null;
    await _transport?.close();
    _transport = null;
  }
}
