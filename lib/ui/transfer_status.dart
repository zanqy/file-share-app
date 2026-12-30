import 'package:flutter/material.dart';

import '../core/progress.dart';
import '../theme/appTheme.dart';

enum TransferState { pending, transferring, completed, failed, cancelled }

// Design 1: ring progress saat mengirim, receipt saat selesai.
class TransferStatusView extends StatelessWidget {
  const TransferStatusView({
    super.key,
    required this.state,
    this.progress,
    this.fileName,
    this.message,
    this.targetName,
    this.modeLabel,
    this.onCancel,
    this.onRetry,
    this.onOpenInbox,
  });

  final TransferState state;
  final TransferProgress? progress;
  final String? fileName;
  final String? message;
  final String? targetName;
  final String? modeLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenInbox;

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

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _speedText() {
    final speed = progress?.speedBps;
    if (speed == null || speed <= 0) return '—';
    return '${_formatBytes(speed.round())}/s';
  }

  String _etaText() {
    final eta = progress?.etaSeconds;
    if (eta == null) return '—';
    if (eta < 1) return '<1 dtk';
    if (eta < 60) return '${eta.round()} dtk';
    final minutes = eta / 60;
    return '${minutes.toStringAsFixed(1)} mnt';
  }

  @override
  Widget build(BuildContext context) {
    switch (state) {
      case TransferState.completed:
        return _buildCompleted(context);
      case TransferState.failed:
      case TransferState.cancelled:
        return _buildFailed(context);
      case TransferState.pending:
      case TransferState.transferring:
        return _buildProgress(context);
    }
  }

  Widget _buildProgress(BuildContext context) {
    final p = progress;
    final fraction = (p?.fraction ?? 0).clamp(0.0, 1.0);
    final percent = (fraction * 100).round();
    final received = p?.receivedBytes ?? 0;
    final total = p?.totalBytes ?? 0;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (targetName != null && targetName!.isNotEmpty) ...[
          Center(
            child: Text(
              'Ke $targetName',
              style: textTheme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Center(
          child: Text(
            _label,
            style: textTheme.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: SizedBox(
            width: 200,
            height: 200,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 200,
                  height: 200,
                  child: CircularProgressIndicator(
                    value: fraction,
                    strokeWidth: 10,
                    backgroundColor: Colors.white.withValues(alpha: 0.07),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$percent%',
                      style: const TextStyle(
                        fontFamily: kAppFontFamily,
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatBytes(received)} dari ${_formatBytes(total)} terkonfirmasi',
                      style: textTheme.bodySmall?.copyWith(fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 340),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.upload_file_outlined, size: 16, color: AppColors.primary),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    fileName ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
                if (total > 0) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '· ${_formatBytes(total)}',
                    style: textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(child: _statCard(context, 'Kecepatan', _speedText())),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: _statCard(context, 'Sisa waktu', _etaText())),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: _statCard(context, 'Sudah diterima', _formatBytes(received))),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              received > 0 ? Icons.check_circle_outline : Icons.schedule,
              size: 16,
              color: AppColors.primary,
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                received > 0
                    ? 'Penerima sudah konfirmasi bagian ini'
                    : 'Menunggu konfirmasi penerima',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
        if (message != null && message!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Center(child: Text(message!, style: textTheme.bodySmall, textAlign: TextAlign.center)),
        ],
        if (onCancel != null) ...[
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(
            onPressed: onCancel,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
            child: const Text('Batalkan pengiriman'),
          ),
        ],
      ],
    );
  }

  Widget _statCard(BuildContext context, String label, String value) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.bodySmall?.copyWith(fontSize: 10.5, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: kAppFontFamily,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: AppColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompleted(BuildContext context) {
    final p = progress;
    final total = p?.totalBytes ?? 0;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.lg),
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary.withValues(alpha: 0.14),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
            ),
            child: const Icon(Icons.check, size: 44, color: AppColors.primary),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        if (targetName != null && targetName!.isNotEmpty)
          Center(
            child: Text(
              'Ke $targetName',
              style: textTheme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        Center(
          child: Text(
            'Terkirim.',
            style: textTheme.displaySmall?.copyWith(
              fontFamily: kAppFontFamily,
              fontSize: 36,
              fontWeight: FontWeight.w800,
              letterSpacing: -1,
              height: 1.05,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: Text(
            message != null && message!.isNotEmpty ? message! : 'Dikonfirmasi penerima.',
            style: textTheme.bodySmall?.copyWith(fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              _receiptRow(context, 'File', fileName ?? '—'),
              _receiptRow(context, 'Ukuran', total > 0 ? _formatBytes(total) : '—'),
              _receiptRow(context, 'Mode', modeLabel ?? '—'),
              _receiptRow(
                context,
                'Status',
                'Dikonfirmasi penerima',
                valueColor: AppColors.primary,
                showCheck: true,
                last: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (onRetry != null)
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            child: const Text('Kirim lagi'),
          ),
        if (onRetry != null && onOpenInbox != null) const SizedBox(height: AppSpacing.sm),
        if (onOpenInbox != null)
          OutlinedButton(
            onPressed: onOpenInbox,
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
            child: const Text('Buka Inbox'),
          ),
      ],
    );
  }

  Widget _receiptRow(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
    bool showCheck = false,
    bool last = false,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Text(label, style: textTheme.bodySmall?.copyWith(fontSize: 12.5)),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (showCheck) ...[
                  const Icon(Icons.check, size: 14, color: AppColors.primary),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: valueColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFailed(BuildContext context) {
    final failed = state == TransferState.failed;
    final tone = failed ? AppColors.destructive : AppColors.muted;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  failed ? Icons.error_outline : Icons.cancel_outlined,
                  color: tone,
                  size: 24,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    _label,
                    style: textTheme.titleMedium?.copyWith(color: tone),
                  ),
                ),
              ],
            ),
            if (fileName != null && fileName!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(fileName!, style: textTheme.bodyMedium),
            ],
            if (message != null && message!.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                message!,
                style: textTheme.bodySmall?.copyWith(color: tone, fontSize: 12.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
