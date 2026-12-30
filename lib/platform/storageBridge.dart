import 'dart:io';

import 'package:flutter/services.dart';

/// Thin bridge to Android for app storage path, device name, and opening files.
/// Falls back gracefully when the platform channel is unavailable (e.g. tests).
class StorageBridge {
  static const MethodChannel _storage = MethodChannel('fileshare/storage');
  static const MethodChannel _opener = MethodChannel('fileshare/openFile');
  static const MethodChannel _notifier = MethodChannel('fileshare/notify');

  static Future<String> filesDir() async {
    try {
      final value = await _storage.invokeMethod<String>('filesDir');
      if (value != null && value.isNotEmpty) return value;
    } catch (_) {}
    return '${Directory.systemTemp.path}/fileshare';
  }

  static Future<String> deviceName() async {
    try {
      final value = await _storage.invokeMethod<String>('deviceName');
      if (value != null && value.trim().isNotEmpty) return value.trim();
    } catch (_) {}
    return 'HP';
  }

  static Future<void> notify(String title, String body) async {
    try {
      await _notifier.invokeMethod<bool>('notify', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  static Future<bool> openFile(String path, String mimeType) async {
    try {
      final result = await _opener.invokeMethod<bool>('open', {
        'path': path,
        'mimeType': mimeType,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
