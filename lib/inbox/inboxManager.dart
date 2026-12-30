import 'dart:convert';
import 'dart:io';

import '../core/model.dart';
import '../core/trashValidator.dart' as validator;

class InboxItem {
  const InboxItem({
    required this.id,
    required this.name,
    required this.uri,
    required this.text,
    this.type,
  });

  final String id;
  final String name;
  final Uri? uri;
  final String? text;
  final ItemType? type;
}

/// Stores received items per source device under [baseDir]/<deviceId>/<itemId>,
/// and moves deleted items to [baseDir]/.trash/<itemId>.
class InboxManager {
  InboxManager({required this.baseDir});

  final Directory baseDir;

  Directory get _trashDir => Directory('${baseDir.path}/.trash');

  Future<void> saveItem({required ShareItem item, required String deviceId}) async {
    item.validate();
    final deviceKey = _safeSegment(deviceId);
    final deviceDir = Directory('${baseDir.path}/$deviceKey');
    await deviceDir.create(recursive: true);

    final baseId = _safeSegment(item.id);
    var id = baseId;
    var suffix = 1;
    while (await Directory('${deviceDir.path}/$id').exists()) {
      id = '$baseId-$suffix';
      suffix++;
    }
    final itemDir = Directory('${deviceDir.path}/$id');
    await itemDir.create(recursive: true);

    var hasContent = false;
    if (item.type != ItemType.text) {
      final source = item.uri == null ? null : _fileForUri(item.uri!);
      if (source == null) {
        await itemDir.delete(recursive: true);
        throw ArgumentError('URI item tidak ada');
      }
      await source.copy('${itemDir.path}/content');
      hasContent = true;
    }

    final meta = <String, dynamic>{
      'id': id,
      'name': item.name,
      'type': item.type.name,
      'text': item.text,
      'hasContent': hasContent,
      'deviceId': deviceKey,
    };
    await File('${itemDir.path}/meta.json').writeAsString(jsonEncode(meta));
  }

  /// Lists device folders that contain at least one item.
  Future<List<String>> deviceIds() async {
    if (!await baseDir.exists()) return const [];
    final ids = <String>[];
    await for (final entry in baseDir.list()) {
      if (entry is! Directory) continue;
      if (entry.path == _trashDir.path) continue;
      var hasItem = false;
      await for (final child in entry.list()) {
        if (child is Directory && await File('${child.path}/meta.json').exists()) {
          hasItem = true;
          break;
        }
      }
      if (hasItem) {
        ids.add(entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty));
      }
    }
    ids.sort();
    return ids;
  }

  Future<List<InboxItem>> itemsFor(String deviceId) async {
    final deviceDir = Directory('${baseDir.path}/${_safeSegment(deviceId)}');
    if (!await deviceDir.exists()) return const [];
    final result = <InboxItem>[];
    await for (final entry in deviceDir.list()) {
      if (entry is! Directory) continue;
      final metaFile = File('${entry.path}/meta.json');
      if (!await metaFile.exists()) continue;
      final item = await _readMeta(metaFile);
      if (item != null) result.add(item);
    }
    result.sort((a, b) => b.id.compareTo(a.id));
    return result;
  }

  Future<void> moveToTrash(String id) async {
    final source = await _findItemDir(id, includeTrash: false);
    if (source == null) return;
    await _trashDir.create(recursive: true);
    var target = Directory('${_trashDir.path}/${source.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}');
    var suffix = 1;
    while (await target.exists()) {
      target = Directory('${_trashDir.path}/${source.uri.pathSegments.lastWhere((s) => s.isNotEmpty)}-$suffix');
      suffix++;
    }
    await source.rename(target.path);
  }

  Future<List<InboxItem>> trashItems() async {
    if (!await _trashDir.exists()) return const [];
    final result = <InboxItem>[];
    await for (final entry in _trashDir.list()) {
      if (entry is! Directory) continue;
      final metaFile = File('${entry.path}/meta.json');
      if (!await metaFile.exists()) continue;
      final item = await _readMeta(metaFile);
      if (item != null) result.add(item);
    }
    result.sort((a, b) => b.id.compareTo(a.id));
    return result;
  }

  Future<bool> isConfirmedPermanentDelete(String entered, String actual) async {
    return validator.isConfirmedPermanentDelete(entered, actual);
  }

  /// Permanently deletes [id] only if [enteredName] exactly matches its name.
  Future<bool> deletePermanently(String id, String enteredName) async {
    final dir = await _findItemDir(id, includeTrash: true);
    if (dir == null) return false;
    final metaFile = File('${dir.path}/meta.json');
    if (!await metaFile.exists()) return false;
    final item = await _readMeta(metaFile);
    if (item == null) return false;
    if (!validator.isConfirmedPermanentDelete(enteredName, item.name)) {
      return false;
    }
    await dir.delete(recursive: true);
    return true;
  }

  Future<void> restoreFromTrash(String id) async {
    final source = await _findItemDir(id, includeTrash: true);
    if (source == null || !source.path.startsWith(_trashDir.path)) return;
    final metaFile = File('${source.path}/meta.json');
    if (!await metaFile.exists()) return;
    final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
    final deviceKey = _safeSegment(meta['deviceId'] as String? ?? 'unknown');
    final deviceDir = Directory('${baseDir.path}/$deviceKey');
    await deviceDir.create(recursive: true);
    final name = source.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
    var target = Directory('${deviceDir.path}/$name');
    var suffix = 1;
    while (await target.exists()) {
      target = Directory('${deviceDir.path}/$name-$suffix');
      suffix++;
    }
    await source.rename(target.path);
  }

  Future<Directory?> _findItemDir(String id, {required bool includeTrash}) async {
    if (!await baseDir.exists()) return null;
    final safeId = _safeSegment(id);
    final candidates = <Directory>[];
    await for (final entry in baseDir.list()) {
      if (entry is! Directory) continue;
      final isTrash = entry.path == _trashDir.path;
      if (isTrash) {
        if (!includeTrash) continue;
        candidates.add(entry);
      } else {
        candidates.add(entry);
      }
    }
    for (final candidate in candidates) {
      if (candidate.path == _trashDir.path) {
        final direct = Directory('${candidate.path}/$safeId');
        if (await direct.exists()) return direct;
        await for (final entry in candidate.list()) {
          if (entry is Directory && entry.path.endsWith('/$safeId')) return entry;
        }
      } else {
        final direct = Directory('${candidate.path}/$safeId');
        if (await direct.exists()) return direct;
      }
    }
    return null;
  }

  Future<InboxItem?> _readMeta(File metaFile) async {
    try {
      final meta = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      final id = meta['id'] as String;
      final name = meta['name'] as String;
      final hasContent = meta['hasContent'] == true;
      final content = File('${metaFile.parent.path}/content');
      final typeName = meta['type'] as String?;
      ItemType? type;
      for (final value in ItemType.values) {
        if (value.name == typeName) {
          type = value;
          break;
        }
      }
      return InboxItem(
        id: id,
        name: name,
        uri: hasContent ? content.uri : null,
        text: meta['text'] as String?,
        type: type,
      );
    } catch (_) {
      return null;
    }
  }

  File _fileForUri(Uri uri) {
    if (uri.scheme == 'file') return File.fromUri(uri);
    if (uri.scheme.isEmpty) return File(uri.path);
    return File(uri.toFilePath());
  }

  String _safeSegment(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Nilai identitas tidak boleh kosong');
    }
    final safe = trimmed.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (safe == '.' || safe == '..') {
      throw ArgumentError('Nilai identitas tidak aman: $value');
    }
    return safe;
  }
}
