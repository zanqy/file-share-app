import 'package:shared_preferences/shared_preferences.dart';

/// Per-device trust persisted locally with SharedPreferences.
///
/// Trusted device IDs are stored once; future sends can target them directly
/// and incoming requests auto-accept.
class TrustStore {
  static const String _key = 'trusted_device_ids';

  Future<List<String>> trustedDeviceIds() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_key);
    if (stored == null) return const [];
    return List<String>.from(stored);
  }

  Future<bool> isTrusted(String deviceId) async {
    if (deviceId.trim().isEmpty) return false;
    final ids = await trustedDeviceIds();
    return ids.contains(deviceId);
  }

  Future<void> setTrusted(String deviceId, bool value) async {
    if (deviceId.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final ids = List<String>.from(prefs.getStringList(_key) ?? const []);
    if (value) {
      if (!ids.contains(deviceId)) ids.add(deviceId);
    } else {
      ids.remove(deviceId);
    }
    await prefs.setStringList(_key, ids);
  }
}
