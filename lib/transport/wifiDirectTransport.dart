import 'dart:io';

import 'package:flutter/services.dart';

import '../core/model.dart';
import 'localTcpTransport.dart';
import 'normalDiscovery.dart';
import 'transferTransport.dart';

/// Bridge to Android Wi-Fi Direct (`WifiP2pManager`) for "mode kilat".
///
/// Control messages use [MethodChannel] `fileshare/wifiDirect`:
/// `connect(deviceId)`, `open(plan)`, `close()`, plus `discoverPeers` and
/// `isSupported`. Once connected, actual file data still flows over TCP on the
/// P2P link, reusing [LocalTcpTransport].
class WifiDirectTransport implements TransferTransport {
  WifiDirectTransport({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('fileshare/wifiDirect');

  final MethodChannel _channel;
  String? _groupOwnerAddress;
  bool _connected = false;

  bool get isConnected => _connected;

  Future<bool> isSupported() async {
    try {
      final value = await _channel.invokeMethod<bool>('isSupported');
      return value ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<bool> connect(String deviceId) async {
    try {
      final ok = await _channel.invokeMethod<bool>('connect', {
        'deviceId': deviceId,
      });
      _connected = ok ?? false;
      if (_connected) {
        _groupOwnerAddress =
            await _channel.invokeMethod<String>('open', {'deviceId': deviceId});
      }
      return _connected;
    } on PlatformException {
      _connected = false;
      return false;
    } on MissingPluginException {
      _connected = false;
      return false;
    }
  }

  Future<List<DiscoveredDevice>> discoverPeers() async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('discoverPeers');
      final result = <DiscoveredDevice>[];
      for (final entry in raw ?? const []) {
        if (entry is Map) {
          final id = entry['id']?.toString();
          final name = entry['name']?.toString();
          if (id != null && id.isNotEmpty && name != null && name.isNotEmpty) {
            result.add(DiscoveredDevice(id: id, name: name));
          }
        }
      }
      return result;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<TransferChannel> open(TransferPlan plan) async {
    if (!_connected) {
      throw StateError('Belum terhubung lewat Wi-Fi Direct');
    }
    final host = _groupOwnerAddress ??
        await _channel.invokeMethod<String>('open', {'deviceId': plan.targetDeviceId});
    if (host == null || host.isEmpty) {
      throw StateError('Alamat Wi-Fi Direct tidak tersedia');
    }
    final tcp = LocalTcpTransport.connect(
      address: InternetAddress(host),
      port: defaultTransferPort,
    );
    return tcp.open(plan);
  }

  Future<void> close() async {
    _connected = false;
    _groupOwnerAddress = null;
    try {
      await _channel.invokeMethod<void>('close');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }
}
