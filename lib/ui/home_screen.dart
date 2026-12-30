import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/model.dart';
import '../core/progress.dart';
import '../inbox/inboxManager.dart';
import '../platform/deviceIdentity.dart';
import '../platform/storageBridge.dart';
import '../theme/appTheme.dart';
import '../transport/localTcpTransport.dart';
import '../transport/normalDiscovery.dart';
import '../transport/receiverService.dart';
import '../transport/transferEngine.dart';
import '../transport/transferTransport.dart';
import '../transport/wifiDirectTransport.dart';
import '../trust/trustStore.dart';
import 'device_screen.dart';
import 'inbox_screen.dart';
import 'transfer_status.dart';
import 'trash_screen.dart';

enum TransferMode { normal, kilat }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.trustStore,
    this.inboxManager,
    this.enableDiscovery = true,
  });

  final TrustStore? trustStore;
  final InboxManager? inboxManager;
  final bool enableDiscovery;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TrustStore _trustStore;
  final TextEditingController _textController = TextEditingController();
  final List<ShareItem> _items = [];
  final List<DiscoveredDevice> _devices = [];
  final Set<String> _trusted = {};
  TransferMode _mode = TransferMode.normal;
  String? _selectedDeviceId;
  bool _searching = false;
  bool _sending = false;
  String _deviceId = 'device-local';
  String _deviceName = 'HP-Lokal';
  TransferState? _transferState;
  TransferProgress? _progress;
  String? _statusMessage;
  String? _statusFileName;
  ReceiverService? _receiverService;

  @override
  void initState() {
    super.initState();
    _trustStore = widget.trustStore ?? TrustStore();
    _loadInitial();
  }

  @override
  void dispose() {
    _textController.dispose();
    _receiverService?.stop();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    final identity = await loadDeviceIdentity();
    List<String> trusted = [];
    try {
      trusted = await _trustStore.trustedDeviceIds();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _deviceId = identity.id;
      _deviceName = identity.name;
      _trusted
        ..clear()
        ..addAll(trusted);
    });
    if (widget.enableDiscovery) {
      await _startReceiver(identity);
    }
  }

  Future<void> _startReceiver(DeviceIdentity identity) async {
    if (_receiverService != null) return;
    try {
      final manager = await _resolveInboxManager();
      final service = ReceiverService(
        inboxManager: manager,
        trustStore: _trustStore,
        deviceId: identity.id,
        deviceName: identity.name,
        confirm: _confirmReceive,
      );
      _receiverService = service;
      await service.start();
    } catch (_) {}
  }

  Future<bool> _confirmReceive(
    String senderId,
    String senderName,
    ShareItem preview,
  ) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Terima kiriman?'),
        content: Text(
          '$senderName ($senderId) ingin mengirim berkas ke perangkat ini.\n'
          'Setujui untuk menerima dan menyimpannya di Inbox.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Terima'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<InboxManager> _resolveInboxManager() async {
    if (widget.inboxManager != null) return widget.inboxManager!;
    final filesDir = await StorageBridge.filesDir();
    return InboxManager(baseDir: Directory('$filesDir/inbox'));
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        withData: false,
      );
      if (result == null) return;
      var rejected = 0;
      for (final picked in result.files) {
        final path = picked.path;
        if (path == null) continue;
        final file = File(path);
        var size = picked.size;
        if (size <= 0 && await file.exists()) {
          size = await file.length();
        }
        final mime = mimeTypeForName(picked.name);
        final item = ShareItem(
          id: '${DateTime.now().microsecondsSinceEpoch}-${picked.name}',
          name: picked.name,
          type: itemTypeForMime(mime),
          sizeBytes: size,
          uri: Uri.file(path),
        );
        try {
          item.validate();
          if (!await file.exists()) throw ArgumentError('File tidak ditemukan');
          if (mounted) setState(() => _items.add(item));
        } on ArgumentError {
          rejected++;
        }
      }
      if (rejected > 0) {
        _showSnack('$rejected file ditolak (kosong/tidak aman)');
      }
    } catch (error) {
      _showSnack('Gagal memilih file: $error');
    }
  }

  void _addTextItem() {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      _showSnack('Tulis pesan teks dulu');
      return;
    }
    final item = ShareItem(
      id: '${DateTime.now().microsecondsSinceEpoch}-text',
      name: 'pesan-${_items.length + 1}.txt',
      type: ItemType.text,
      text: text,
    );
    try {
      item.validate();
      setState(() {
        _items.add(item);
        _textController.clear();
      });
    } on ArgumentError catch (error) {
      _showSnack(error.message.toString());
    }
  }

  Future<void> _refreshDevices() async {
    if (!widget.enableDiscovery) return;
    if (_searching) return;
    setState(() {
      _searching = true;
      _statusMessage = null;
    });
    List<DiscoveredDevice> found = [];
    var kilatFallback = false;
    try {
      if (_mode == TransferMode.kilat) {
        final wifi = WifiDirectTransport();
        if (await wifi.isSupported()) {
          found = await wifi.discoverPeers();
        }
        if (found.isEmpty) {
          kilatFallback = true;
        }
      }
      if (_mode == TransferMode.normal || found.isEmpty) {
        found = await discoverDevices(
          timeout: const Duration(seconds: 3),
          id: _deviceId,
          name: _deviceName,
        );
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _searching = false;
      for (final device in found) {
        final index = _devices.indexWhere((d) => d.id == device.id);
        if (index >= 0) {
          _devices[index] = device;
        } else {
          _devices.add(device);
        }
      }
      if (found.isEmpty) {
        _statusMessage = 'Tidak ada perangkat ditemukan di jaringan ini';
      } else if (kilatFallback && _mode == TransferMode.kilat) {
        _statusMessage = 'Mode kilat belum menemukan peer; menampilkan hasil mode normal';
      }
    });
  }

  Future<void> _toggleTrust(String deviceId) async {
    final next = !_trusted.contains(deviceId);
    try {
      await _trustStore.setTrusted(deviceId, next);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (next) {
        _trusted.add(deviceId);
      } else {
        _trusted.remove(deviceId);
      }
    });
  }

  Future<void> _send() async {
    if (_sending) return;
    if (_items.isEmpty) {
      _showSnack('Pilih file atau tambah teks dulu');
      return;
    }
    final target = _devices.where((d) => d.id == _selectedDeviceId).firstOrNull;
    if (target == null) {
      _showSnack('Pilih perangkat tujuan dulu');
      return;
    }
    final totalBytes = _items.fold<int>(0, (sum, item) => sum + (item.sizeBytes ?? 0));
    setState(() {
      _sending = true;
      _transferState = TransferState.pending;
      _progress = TransferProgress(totalBytes: totalBytes, receivedBytes: 0);
      _statusMessage = 'Menyiapkan pengiriman';
      _statusFileName = _items.map((e) => e.name).join(', ');
    });
    TransferChannel? channel;
    try {
      final plan = TransferPlan(items: List.of(_items), targetDeviceId: target.id);
      plan.validate();
      if (_mode == TransferMode.kilat) {
        final wifi = WifiDirectTransport();
        if (!(await wifi.isSupported())) {
          throw const TransferException(
            'Mode kilat tidak didukung perangkat ini; pakai mode Normal',
          );
        }
        final ok = await wifi.connect(target.id);
        if (!ok) {
          throw const TransferException('Gagal terhubung lewat Wi-Fi Direct');
        }
        channel = await wifi.open(plan);
      } else {
        final address = target.address;
        if (address == null) {
          throw const TransferException('Alamat perangkat belum diketahui; cari ulang perangkat');
        }
        final transport = LocalTcpTransport.connect(
          address: InternetAddress(address),
          port: defaultTransferPort,
        );
        channel = await transport.open(plan);
      }
      if (mounted) {
        setState(() {
          _transferState = TransferState.transferring;
          _statusMessage = 'Menunggu konfirmasi penerima';
        });
      }
      final engine = TransferEngine();
      await engine.sendPlan(
        plan,
        channel,
        senderId: _deviceId,
        senderName: _deviceName,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() => _progress = progress);
        },
      );
      channel.close();
      channel = null;
      if (!mounted) return;
      setState(() {
        _sending = false;
        _transferState = TransferState.completed;
        _progress = TransferProgress(
          totalBytes: totalBytes,
          receivedBytes: totalBytes,
        );
        _statusMessage = 'Terkirim';
      });
      StorageBridge.notify(
        'Pengiriman selesai',
        '${_statusFileName ?? 'Item'} terkirim ke ${target.name}',
      );
    } catch (error) {
      channel?.close();
      final message = error is TransferException
          ? error.message
          : error.toString();
      if (mounted) {
        setState(() {
          _sending = false;
          _transferState = TransferState.failed;
          _statusMessage = message;
        });
      }
      StorageBridge.notify('Pengiriman gagal', message);
    }
  }

  Future<void> _openDevices() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceScreen(
          devices: List.of(_devices),
          trustStore: _trustStore,
        ),
      ),
    );
    await _loadTrustedOnly();
  }

  Future<void> _loadTrustedOnly() async {
    try {
      final ids = await _trustStore.trustedDeviceIds();
      if (!mounted) return;
      setState(() {
        _trusted
          ..clear()
          ..addAll(ids);
      });
    } catch (_) {}
  }

  Future<void> _openInbox() async {
    final manager = await _resolveInboxManager();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => InboxScreen(inboxManager: manager)),
    );
  }

  Future<void> _openTrash() async {
    final manager = await _resolveInboxManager();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => TrashScreen(inboxManager: manager)),
    );
  }

  String _formatBytes(int? bytes) {
    if (bytes == null) return 'Teks';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('FileShare'),
        actions: [
          IconButton(
            tooltip: 'Perangkat',
            icon: const Icon(Icons.devices_outlined),
            onPressed: _openDevices,
          ),
          IconButton(
            tooltip: 'Inbox',
            icon: const Icon(Icons.inbox_outlined),
            onPressed: _openInbox,
          ),
          IconButton(
            tooltip: 'Bersihkan',
            icon: const Icon(Icons.delete_outline),
            onPressed: _openTrash,
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Mode', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              SegmentedButton<TransferMode>(
                segments: const [
                  ButtonSegment<TransferMode>(
                    value: TransferMode.normal,
                    icon: Icon(Icons.wifi, size: 20),
                    label: Text('Normal'),
                  ),
                  ButtonSegment<TransferMode>(
                    value: TransferMode.kilat,
                    icon: Icon(Icons.bolt, size: 20),
                    label: Text('Kilat'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: _sending
                    ? null
                    : (selection) => setState(() => _mode = selection.first),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                _mode == TransferMode.normal
                    ? 'Satu Wi-Fi dengan perangkat tujuan.'
                    : 'Wi-Fi Direct langsung antar perangkat; turun ke Normal jika tidak didukung.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text('Item', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: _sending ? null : _pickFiles,
                    icon: const Icon(Icons.attach_file, size: 20),
                    label: const Text('Pilih file'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _textController,
                enabled: !_sending,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Pesan teks',
                  hintText: 'Tulis pesan untuk dikirim',
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _sending ? null : _addTextItem,
                  icon: const Icon(Icons.add_comment_outlined, size: 20),
                  label: const Text('Tambah teks'),
                ),
              ),
              if (_items.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Text('Belum ada item dipilih.', style: textTheme.bodySmall),
                )
              else
                for (final item in _items)
                  Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: ListTile(
                      leading: Icon(_iconFor(item)),
                      title: Text(item.name),
                      subtitle: Text(
                        item.type == ItemType.text
                            ? 'Teks • ${item.text ?? ''}'
                            : _formatBytes(item.sizeBytes),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: 'Hapus dari daftar',
                        icon: const Icon(Icons.close),
                        onPressed: _sending
                            ? null
                            : () => setState(() => _items.remove(item)),
                      ),
                    ),
                  ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(child: Text('Tujuan', style: textTheme.titleSmall)),
                  TextButton.icon(
                    onPressed: _searching || _sending ? null : _refreshDevices,
                    icon: _searching
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.search, size: 20),
                    label: Text(_searching ? 'Mencari...' : 'Cari perangkat'),
                  ),
                ],
              ),
              if (_devices.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(
                    'Belum ada perangkat terdeteksi.',
                    style: textTheme.bodySmall,
                  ),
                )
              else
                for (final device in _devices)
                  Card(
                    margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: _selectedDeviceId == device.id
                            ? AppColors.primary
                            : AppColors.border,
                        width: _selectedDeviceId == device.id ? 1.5 : 1,
                      ),
                    ),
                    child: ListTile(
                      onTap: _sending
                          ? null
                          : () => setState(() => _selectedDeviceId = device.id),
                      leading: Icon(
                        _selectedDeviceId == device.id
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: _selectedDeviceId == device.id
                            ? AppColors.primary
                            : AppColors.muted,
                      ),
                      title: Text(device.name),
                      subtitle: Text(
                        '${device.id}${_trusted.contains(device.id) ? ' • Dipercaya' : ' • Belum dikonfirmasi'}',
                      ),
                      trailing: IconButton(
                        tooltip: _trusted.contains(device.id)
                            ? 'Batalkan kepercayaan'
                            : 'Tandai dipercaya',
                        icon: Icon(
                          _trusted.contains(device.id)
                              ? Icons.verified_user
                              : Icons.shield_outlined,
                          color: _trusted.contains(device.id)
                              ? AppColors.accent
                              : AppColors.muted,
                        ),
                        onPressed: () => _toggleTrust(device.id),
                      ),
                    ),
                  ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.onPrimary,
                        ),
                      )
                    : const Icon(Icons.send, size: 20),
                label: Text(_sending ? 'Mengirim...' : 'Kirim'),
              ),
              if (_transferState != null) ...[
                const SizedBox(height: AppSpacing.lg),
                TransferStatusView(
                  state: _transferState!,
                  progress: _progress,
                  fileName: _statusFileName,
                  message: _statusMessage,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Text('Menu', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: _openDevices,
                    icon: const Icon(Icons.devices_outlined, size: 20),
                    label: const Text('Perangkat'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openInbox,
                    icon: const Icon(Icons.inbox_outlined, size: 20),
                    label: const Text('Inbox'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openTrash,
                    icon: const Icon(Icons.delete_outline, size: 20),
                    label: const Text('Bersihkan'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Perangkat ini: $_deviceName ($_deviceId)',
                style: textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(ShareItem item) {
    switch (item.type) {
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
}
