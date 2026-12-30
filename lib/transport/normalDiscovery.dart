import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const int discoveryPort = 45872;

class DiscoveredDevice {
  const DiscoveredDevice({
    required this.id,
    required this.name,
    this.address,
  });

  final String id;
  final String name;

  /// IP address where the packet was received (filled by [discoverDevices]).
  final String? address;
}

ByteData encodeDiscoveryPacket(String id, String name) {
  final bytes = utf8.encode(jsonEncode({'id': id, 'name': name}));
  return ByteData.sublistView(Uint8List.fromList(bytes));
}

List<DiscoveredDevice> parseDiscoveryPacket(ByteData bytes) {
  try {
    if (bytes.lengthInBytes == 0) return const [];
    final raw = bytes.buffer.asUint8List(
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    final parsed = jsonDecode(utf8.decode(raw, allowMalformed: false));
    if (parsed is! Map<String, dynamic>) return const [];
    final id = parsed['id'];
    final name = parsed['name'];
    if (id is! String || name is! String) return const [];
    if (id.trim().isEmpty || name.trim().isEmpty) return const [];
    return [DiscoveredDevice(id: id, name: name)];
  } catch (_) {
    return const [];
  }
}

/// Listens for UDP broadcast announcements from devices on the same Wi-Fi.
///
/// When [id] and [name] are provided, also broadcasts this device's own
/// announcement during the discovery window.
Future<List<DiscoveredDevice>> discoverDevices({
  Duration timeout = const Duration(seconds: 5),
  String? id,
  String? name,
}) async {
  final socket = await RawDatagramSocket.bind(
    InternetAddress.anyIPv4,
    discoveryPort,
    reuseAddress: true,
  );
  socket.broadcastEnabled = true;
  final found = <String, DiscoveredDevice>{};
  final done = Completer<void>();
  final timer = Timer(timeout, () {
    if (!done.isCompleted) done.complete();
  });

  socket.listen((event) {
    if (event == RawSocketEvent.read) {
      Datagram? datagram;
      while ((datagram = socket.receive()) != null) {
        final packet = ByteData.sublistView(datagram!.data);
        for (final device in parseDiscoveryPacket(packet)) {
          if (device.id == id) continue;
          found[device.id] = DiscoveredDevice(
            id: device.id,
            name: device.name,
            address: datagram.address.address,
          );
        }
      }
    }
  });

  if (id != null && name != null) {
    final payload = encodeDiscoveryPacket(id, name).buffer.asUint8List();
    void announce() {
      try {
        socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
      } catch (_) {}
    }

    announce();
    final periodic = Timer.periodic(const Duration(milliseconds: 500), (_) {
      announce();
    });
    await done.future;
    periodic.cancel();
  } else {
    await done.future;
  }
  timer.cancel();
  socket.close();
  return found.values.toList();
}
