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
  bool _showTextComposer = false;
  TransferChannel? _activeChannel;
  bool _cancelRequested = false;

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
      _cancelRequested = false;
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
      _activeChannel = channel;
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
      _activeChannel = null;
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
      _activeChannel = null;
      final cancelled = _cancelRequested;
      final message = cancelled
          ? 'Pengiriman dibatalkan'
          : error is TransferException
              ? error.message
              : error.toString();
      if (mounted) {
        setState(() {
          _sending = false;
          _transferState =
              cancelled ? TransferState.cancelled : TransferState.failed;
          _statusMessage = message;
        });
      }
      StorageBridge.notify(
        cancelled ? 'Pengiriman dibatalkan' : 'Pengiriman gagal',
        message,
      );
    }
  }

  void _cancelSend() {
    if (!_sending) return;
    _cancelRequested = true;
    try {
      _activeChannel?.close();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _statusMessage = 'Membatalkan pengiriman...');
  }

  void _resetTransfer() {
    setState(() {
      _transferState = null;
      _progress = null;
      _statusMessage = null;
      _statusFileName = null;
    });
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
    final target =
        _devices.where((d) => d.id == _selectedDeviceId).firstOrNull;
    final fullStatus = _sending ||
        _transferState == TransferState.completed ||
        _transferState == TransferState.transferring ||
        _transferState == TransferState.pending;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.swap_horiz,
                size: 16,
                color: AppColors.onPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const Text('FileShare'),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 150),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _deviceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: kAppFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: fullStatus
            ? SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
                child: TransferStatusView(
                  state: _transferState ?? TransferState.pending,
                  progress: _progress,
                  fileName: _statusFileName,
                  message: _transferState == TransferState.completed
                      ? null
                      : _statusMessage,
                  targetName: target?.name,
                  modeLabel: _mode == TransferMode.kilat
                      ? 'Kilat · Wi-Fi Direct'
                      : 'Normal · Wi-Fi yang sama',
                  onCancel: _sending ? _cancelSend : null,
                  onRetry: _transferState == TransferState.completed
                      ? _resetTransfer
                      : null,
                  onOpenInbox: _transferState == TransferState.completed
                      ? _openInbox
                      : null,
                ),
              )
            : _buildHomeBody(context, target),
      ),
      bottomNavigationBar: fullStatus
          ? null
          : NavigationBar(
              selectedIndex: 0,
              onDestinationSelected: (index) {
                if (index == 1) _openInbox();
                if (index == 2) _openTrash();
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.upload_outlined),
                  label: 'Kirim',
                ),
                NavigationDestination(
                  icon: Icon(Icons.inbox_outlined),
                  label: 'Inbox',
                ),
                NavigationDestination(
                  icon: Icon(Icons.delete_outline),
                  label: 'Bersihkan',
                ),
              ],
            ),
    );
  }

  Widget _buildHomeBody(BuildContext context, DiscoveredDevice? target) {
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Kirim langsung\nke HP sebelah.',
            style: textTheme.displaySmall?.copyWith(
              fontFamily: kAppFontFamily,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              height: 1.08,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Tanpa kabel, tanpa akun. Lewat Wi-Fi yang sama atau mode kilat.',
            style: textTheme.bodySmall?.copyWith(fontSize: 13.5, height: 1.5),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _modeCard(
                  mode: TransferMode.normal,
                  title: 'Normal',
                  subtitle: 'Wi-Fi yang sama',
                  icon: Icons.wifi,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _modeCard(
                  mode: TransferMode.kilat,
                  title: 'Kilat',
                  subtitle: 'Wi-Fi Direct',
                  icon: Icons.bolt,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _buildSendCard(context),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Perangkat terdekat',
                  style: textTheme.titleSmall?.copyWith(fontSize: 15),
                ),
              ),
              TextButton.icon(
                onPressed: _searching ? null : _refreshDevices,
                icon: _searching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.search, size: 18),
                label: Text(_searching ? 'Mencari...' : 'Cari perangkat'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_devices.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.surface,
                border: Border.all(color: AppColors.border),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                'Belum ada perangkat terdeteksi. Ketuk Cari perangkat untuk mencari di jaringan ini.',
                style: textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
            )
          else
            for (final device in _devices) _buildDeviceCard(context, device),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _openDevices,
              child: const Text('Kelola perangkat dipercaya'),
            ),
          ),
          if (_statusMessage != null &&
              _transferState != TransferState.failed &&
              _transferState != TransferState.cancelled) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              _statusMessage!,
              style: textTheme.bodySmall?.copyWith(color: AppColors.primary),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          FilledButton.icon(
            onPressed: _send,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(target == null ? 'Kirim' : 'Kirim ke ${target.name}'),
          ),
          if (_transferState == TransferState.failed ||
              _transferState == TransferState.cancelled) ...[
            const SizedBox(height: AppSpacing.md),
            TransferStatusView(
              state: _transferState!,
              progress: _progress,
              fileName: _statusFileName,
              message: _statusMessage,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            'Perangkat ini: $_deviceName ($_deviceId)',
            style: textTheme.bodySmall?.copyWith(fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _modeCard({
    required TransferMode mode,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _mode == mode;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _mode = mode),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.13)
                : AppColors.surface,
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.55)
                  : AppColors.border,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: selected ? AppColors.primary : AppColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: kAppFontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? AppColors.primary : AppColors.text,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: kAppFontFamily,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSendCard(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final totalBytes =
        _items.fold<int>(0, (sum, item) => sum + (item.sizeBytes ?? 0));
    final pillStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 38),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      foregroundColor: AppColors.muted,
      side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      textStyle: const TextStyle(
        fontFamily: kAppFontFamily,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
      ),
    );

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  _items.isEmpty ? Icons.attach_file : _iconFor(_items.first),
                  size: 22,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _items.isEmpty
                          ? 'Belum ada item dipilih.'
                          : 'Siap dikirim',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(fontSize: 13.5),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _items.isEmpty
                          ? 'Pilih file atau tulis pesan untuk mulai.'
                          : '${_items.length} item · ${_formatBytes(totalBytes)}',
                      style:
                          textTheme.bodySmall?.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(_iconFor(item), size: 18, color: AppColors.muted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyMedium
                              ?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          item.type == ItemType.text
                              ? 'Teks · ${item.text ?? ''}'
                              : _formatBytes(item.sizeBytes),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall
                              ?.copyWith(fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hapus dari daftar',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    color: AppColors.muted,
                    onPressed: () => setState(() => _items.remove(item)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: _pickFiles,
                style: pillStyle,
                icon: const Icon(Icons.add, size: 14),
                label: const Text('Tambah file'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _showTextComposer = !_showTextComposer),
                style: pillStyle,
                icon: const Icon(Icons.chat_bubble_outline, size: 14),
                label: const Text('Tulis pesan'),
              ),
            ],
          ),
          if (_showTextComposer) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _textController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Pesan teks',
                hintText: 'Tulis pesan untuk dikirim',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _addTextItem,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: const Text('Tambah teks'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeviceCard(BuildContext context, DiscoveredDevice device) {
    final textTheme = Theme.of(context).textTheme;
    final selected = _selectedDeviceId == device.id;
    final trusted = _trusted.contains(device.id);

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      decoration: BoxDecoration(
        color: selected
            ? AppColors.primary.withValues(alpha: 0.09)
            : AppColors.surface,
        border: Border.all(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.45)
              : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _selectedDeviceId = device.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary
                      : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.smartphone,
                  size: 19,
                  color: selected ? AppColors.onPrimary : AppColors.text,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device.address != null
                          ? 'HP · ${device.address}'
                          : 'HP · Wi-Fi yang sama',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (trusted) ...[
                const Icon(Icons.check, size: 13, color: AppColors.primary),
                const SizedBox(width: 3),
                const Text(
                  'Dipercaya',
                  style: TextStyle(
                    fontFamily: kAppFontFamily,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 2),
              ],
              IconButton(
                tooltip: trusted
                    ? 'Batalkan kepercayaan'
                    : 'Tandai dipercaya',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  trusted ? Icons.verified_user : Icons.shield_outlined,
                  size: 20,
                  color: trusted ? AppColors.primary : AppColors.muted,
                ),
                onPressed: () => _toggleTrust(device.id),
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
