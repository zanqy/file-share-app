import 'package:flutter/material.dart';

import '../theme/appTheme.dart';
import '../transport/normalDiscovery.dart';
import '../trust/trustStore.dart';

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({
    super.key,
    this.devices = const [],
    this.trustStore,
  });

  final List<DiscoveredDevice> devices;
  final TrustStore? trustStore;

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  late final TrustStore _store;
  List<String> _trusted = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _store = widget.trustStore ?? TrustStore();
    _load();
  }

  Future<void> _load() async {
    List<String> ids;
    try {
      ids = await _store.trustedDeviceIds();
    } catch (_) {
      ids = const [];
    }
    if (!mounted) return;
    setState(() {
      _trusted = List<String>.of(ids);
      _loading = false;
    });
  }

  Future<void> _setTrusted(String deviceId, bool value) async {
    try {
      await _store.setTrusted(deviceId, value);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      if (value) {
        if (!_trusted.contains(deviceId)) _trusted.add(deviceId);
      } else {
        _trusted.remove(deviceId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = <DiscoveredDevice>[
      ...widget.devices,
      for (final id in _trusted)
        if (!widget.devices.any((d) => d.id == id))
          DiscoveredDevice(id: id, name: 'Perangkat $id'),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Perangkat')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : entries.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      'Belum ada perangkat terdeteksi.\nCari perangkat dari layar Kirim.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                  itemBuilder: (context, index) {
                    final device = entries[index];
                    final trusted = _trusted.contains(device.id);
                    return Card(
                      child: SwitchListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        title: Text(device.name),
                        subtitle: Text(
                          '${device.id}'
                          '${device.address != null ? ' • ${device.address}' : ''}\n'
                          '${trusted ? 'Dipercaya — kiriman otomatis diterima' : 'Belum dikonfirmasi — perlu izin terima'}',
                        ),
                        isThreeLine: true,
                        value: trusted,
                        onChanged: (value) => _setTrusted(device.id, value),
                      ),
                    );
                  },
                ),
    );
  }
}
