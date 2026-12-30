import 'dart:io';

import 'package:flutter/material.dart';

import '../inbox/inboxManager.dart';
import '../platform/storageBridge.dart';
import '../theme/appTheme.dart';

class TrashScreen extends StatefulWidget {
  const TrashScreen({
    super.key,
    this.inboxManager,
    this.initialItems,
  });

  final InboxManager? inboxManager;
  final List<InboxItem>? initialItems;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  InboxManager? _manager;
  List<InboxItem> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _manager = widget.inboxManager;
    if (widget.initialItems != null) {
      _items = List.of(widget.initialItems!);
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
    List<InboxItem> items;
    try {
      items = await manager.trashItems();
    } catch (_) {
      items = const [];
    }
    if (!mounted) return;
    setState(() {
      _manager = manager;
      _items = items;
      _loading = false;
    });
  }

  Future<void> _confirmDelete(InboxItem item) async {
    final manager = _manager;
    if (manager == null) return;
    final controller = TextEditingController();
    String? error;
    final deleted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Hapus permanen?'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Ketik nama file persis di bawah ini untuk konfirmasi:'),
                    const SizedBox(height: AppSpacing.sm),
                    SelectableText(
                      item.name,
                      style: Theme.of(dialogContext)
                          .textTheme
                          .titleMedium
                          ?.copyWith(color: AppColors.accent),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: controller,
                      decoration: InputDecoration(
                        labelText: 'Nama file',
                        errorText: error,
                      ),
                      onChanged: (_) {
                        if (error != null) {
                          setDialogState(() => error = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Batalkan'),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.destructive,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    final matches = await manager.isConfirmedPermanentDelete(
                      controller.text,
                      item.name,
                    );
                    if (!matches) {
                      setDialogState(() => error = 'Nama tidak cocok');
                      return;
                    }
                    final ok = await manager.deletePermanently(
                      item.id,
                      controller.text,
                    );
                    if (!dialogContext.mounted) return;
                    Navigator.pop(dialogContext, ok);
                  },
                  child: const Text('Hapus permanen'),
                ),
              ],
            );
          },
        );
      },
    );
    if (deleted == true) {
      if (!mounted) return;
      setState(() => _items.removeWhere((entry) => entry.id == item.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${item.name} dihapus permanen')),
      );
    }
  }

  Future<void> _restore(InboxItem item) async {
    final manager = _manager;
    if (manager == null) return;
    await manager.restoreFromTrash(item.id);
    if (!mounted) return;
    setState(() => _items.removeWhere((entry) => entry.id == item.id));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${item.name} dipulihkan')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bersihkan')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'Tong sampah kosong.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final item = _items[index];
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.delete_outline, color: AppColors.muted),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    item.name,
                                    style: Theme.of(context).textTheme.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                TextButton.icon(
                                  onPressed: () => _restore(item),
                                  icon: const Icon(Icons.restore, size: 20),
                                  label: const Text('Pulihkan'),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.destructive,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: () => _confirmDelete(item),
                                  icon: const Icon(Icons.delete_forever_outlined, size: 20),
                                  label: const Text('Hapus permanen'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
