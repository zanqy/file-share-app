import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'storageBridge.dart';

class DeviceIdentity {
  const DeviceIdentity({required this.id, required this.name});

  final String id;
  final String name;
}

/// Loads (or creates once and persists) this device's random ID and name.
Future<DeviceIdentity> loadDeviceIdentity() async {
  var id = '';
  var name = '';
  try {
    final prefs = await SharedPreferences.getInstance();
    id = prefs.getString('device_id') ?? '';
    if (id.isEmpty) {
      final random = Random.secure();
      id = List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join();
      await prefs.setString('device_id', id);
    }
    name = prefs.getString('device_name') ?? '';
  } catch (_) {}
  if (name.isEmpty) {
    final platformName = await StorageBridge.deviceName();
    final suffix = id.isEmpty ? 'Lokal' : id.substring(0, min(4, id.length));
    name = platformName == 'HP' ? 'HP-$suffix' : platformName;
  }
  return DeviceIdentity(
    id: id.isEmpty ? 'device-local' : id,
    name: name.isEmpty ? 'HP-Lokal' : name,
  );
}
