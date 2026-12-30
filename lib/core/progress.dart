class TransferProgress {
  const TransferProgress({
    required this.totalBytes,
    required this.receivedBytes,
    this.speedBps,
    this.etaSeconds,
  });

  final int totalBytes;
  final int receivedBytes;
  final double? speedBps;
  final double? etaSeconds;

  double get fraction {
    if (totalBytes <= 0) return 1.0;
    final value = receivedBytes / totalBytes;
    if (value < 0) return 0.0;
    if (value > 1) return 1.0;
    return value;
  }
}

class _Sample {
  const _Sample(this.bytes, this.at);
  final int bytes;
  final DateTime at;
}

class ProgressTracker {
  ProgressTracker({required this.totalBytes});

  final int totalBytes;
  final List<_Sample> _samples = [];

  /// Records a receiver-confirmed byte count at [at].
  void record(int receivedBytes, DateTime at) {
    _samples.add(_Sample(receivedBytes, at));
  }

  TransferProgress current() {
    if (_samples.isEmpty) {
      return TransferProgress(totalBytes: totalBytes, receivedBytes: 0);
    }
    final latest = _samples.last;
    double? speed;
    if (_samples.length >= 2) {
      final first = _samples.first;
      final seconds = latest.at.difference(first.at).inMicroseconds / 1e6;
      final deltaBytes = latest.bytes - first.bytes;
      if (seconds > 0 && deltaBytes >= 0) {
        speed = deltaBytes / seconds;
      }
    }
    double? eta;
    if (speed != null && speed > 0) {
      final remaining = totalBytes - latest.bytes;
      eta = remaining <= 0 ? 0.0 : remaining / speed;
    }
    return TransferProgress(
      totalBytes: totalBytes,
      receivedBytes: latest.bytes,
      speedBps: speed,
      etaSeconds: eta,
    );
  }
}
