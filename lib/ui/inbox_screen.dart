import 'dart:io';

import 'package:flutter/material.dart';

import '../core/model.dart';
import '../inbox/inboxManager.dart';
import '../platform/storageBridge.dart';
import '../theme/appTheme.dart';
import '../transport/transferEngine.dart';

class InboxScreen extends StatefulWidget {
  const InboxScreen({
    super.key,
    this.inboxManager,
    this.initialByDevice,
  });

  final InboxManager? inboxManager;
  final Map<String, List<InboxItem>>? initialByDevice;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  InboxManager? _manager;
  Map<String, List<InboxItem>> _byDevice = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _manager = widget.inboxManager;
    if (widget.initialByDevice != null) {
      _byDevice = Map.of(widget.initialByDevice!);
      _loading = false;
    } else {
      _load();
    }
  }

  Future<InboxManager> _resolveManager() async {
    if (widget.inboxManager != null) return widget.inboxManager!;
    final filesDir = await StorageBridge.filesDir();
    return InboxManager(baseDir: Directory('$filesDir/inbox'));
  }

  Future<void> _load() async {
    final manager = await _resolveManager();
    final result = <String, List<InboxItem>>{};
    try {
      final ids = await manager.deviceIds();
      for (final id in ids) {
        result[id] = await manager.itemsFor(id);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _manager = manager;
      _byDevice = result;
      _loading = false;
    });
  }

  Future<void> _moveToTrash(InboxItem item) async {
    if (_manager == null) return;
    await _manager!.moveToTrash(item.id);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${item.name} dipindah ke tong sampah')),
    );
  }

  Future<void> _openItem(InboxItem item) async {
    if (item.text != null) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(item.name),
          content: SingleChildScrollView(child: SelectableText(item.text!)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tutup'),
            ),
          ],
        ),
      );
      return;
    }
    final uri = item.uri;
    if (uri == null) return;
    final file = File.fromUri(uri);
    final mime = mimeTypeForName(item.name);
    final type = item.type ?? itemTypeForMime(mime);
    if (type == ItemType.image) {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InteractiveViewer(
                maxScale: 4,
                child: Image.file(
                  file,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Text('Gambar tidak bisa dibuka'),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Tutup'),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    final opened = await StorageBridge.openFile(file.path, mime);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tidak ada aplikasi untuk membuka ${item.name}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final deviceIds = _byDevice.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Inbox')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : deviceIds.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'Belum ada berkas masuk.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      for (final deviceId in deviceIds) ...[
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppSpacing.sm,
                            top: AppSpacing.xs,
                          ),
                          child: Text(
                            'Dari $deviceId',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: AppColors.muted,
                                ),
                          ),
                        ),
                        for (final item in _byDevice[deviceId] ?? const <InboxItem>[])
                          Card(
                            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: ListTile(
                              onTap: () => _openItem(item),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceHigh,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  _iconFor(item),
                                  size: 19,
                                  color: AppColors.primary,
                                ),
                              ),
                              title: Text(item.name),
                              subtitle: Text(_subtitleFor(item)),
                              trailing: IconButton(
                                tooltip: 'Buang ke tong sampah',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _moveToTrash(item),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
    );
  }

  IconData _iconFor(InboxItem item) {
    final type = item.type ??
        (item.text != null
            ? ItemType.text
            : itemTypeForMime(mimeTypeForName(item.name)));
    switch (type) {
      case ItemType.image:
        return Icons.image_outlined;
      case ItemType.video:
        return Icons.videocam_outlined;
      case ItemType.music:
        return Icons.audiotrack_outlined;
      case ItemType.text:
        return Icons.notes_outlined;
      case ItemType.file:
        return Icons.insert_drive_file_outlined;
    }
  }

  String _subtitleFor(InboxItem item) {
    if (item.text != null) {
      final lines = item.text!.trim().split('\n');
      return lines.isEmpty ? 'Teks' : lines.first;
    }
    final uri = item.uri;
    if (uri == null) return 'Berkas';
    final file = File.fromUri(uri);
    return file.existsSync() ? 'Ketuk untuk membuka' : 'Berkas tidak ditemukan';
  }
}
