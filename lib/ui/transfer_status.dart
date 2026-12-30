import 'package:flutter/material.dart';

import '../core/progress.dart';
import '../theme/appTheme.dart';

enum TransferState { pending, transferring, completed, failed, cancelled }

class TransferStatusView extends StatelessWidget {
  const TransferStatusView({
    super.key,
    required this.state,
    this.progress,
    this.fileName,
    this.message,
  });

  final TransferState state;
  final TransferProgress? progress;
  final String? fileName;
  final String? message;

  String get _label {
    switch (state) {
      case TransferState.pending:
        return 'Menunggu';
      case TransferState.transferring:
        return 'Mengirim';
      case TransferState.completed:
        return 'Selesai';
      case TransferState.failed:
        return 'Gagal';
      case TransferState.cancelled:
        return 'Dibatalkan';
    }
  }

  IconData get _icon {
    switch (state) {
      case TransferState.pending:
        return Icons.schedule;
      case TransferState.transferring:
        return Icons.upload_file;
      case TransferState.completed:
        return Icons.check_circle_outline;
      case TransferState.failed:
        return Icons.error_outline;
      case TransferState.cancelled:
        return Icons.cancel_outlined;
    }
  }

  Color get _tone {
    switch (state) {
      case TransferState.completed:
        return AppColors.success;
      case TransferState.failed:
        return AppColors.destructive;
      case TransferState.cancelled:
        return AppColors.muted;
      case TransferState.pending:
      case TransferState.transferring:
        return AppColors.primary;
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String? _speedText() {
    final speed = progress?.speedBps;
    if (speed == null || speed <= 0) return null;
    return '${_formatBytes(speed.round())}/s';
  }

  String? _etaText() {
    final eta = progress?.etaSeconds;
    if (eta == null) return null;
    if (eta < 1) return '<1 dtk';
    if (eta < 60) return '${eta.round()} dtk';
    final minutes = eta / 60;
    return '${minutes.toStringAsFixed(1)} mnt';
  }

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final percent = p == null ? null : (p.fraction * 100).round();
    final bytesText = p == null
        ? null
        : '${_formatBytes(p.receivedBytes)} dari ${_formatBytes(p.totalBytes)} terkonfirmasi';
    final speed = _speedText();
    final eta = _etaText();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(_icon, color: _tone, size: 24),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _label,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: _tone),
                  ),
                ),
                if (percent != null)
                  Text(
                    '$percent%',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
              ],
            ),
            if (fileName != null && fileName!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(fileName!, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if (p != null) ...[
              const SizedBox(height: AppSpacing.sm),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: p.fraction.clamp(0.0, 1.0),
                  minHeight: 6,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (bytesText != null)
                Text(bytesText, style: Theme.of(context).textTheme.bodySmall),
              if (speed != null || eta != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (speed != null)
                      Text('Kecepatan $speed', style: Theme.of(context).textTheme.bodySmall),
                    if (eta != null)
                      Text('Sisa $eta', style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ],
            ],
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                message!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: state == TransferState.failed
                          ? AppColors.destructive
                          : AppColors.muted,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
