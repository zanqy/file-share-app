import 'package:fileshareapp/core/progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('initial progress has no speed or eta', () {
    final tracker = ProgressTracker(totalBytes: 100);
    final p = tracker.current();
    expect(p.totalBytes, 100);
    expect(p.receivedBytes, 0);
    expect(p.fraction, 0.0);
    expect(p.speedBps, isNull);
    expect(p.etaSeconds, isNull);
  });

  test('one sample still has no speed or eta', () {
    final tracker = ProgressTracker(totalBytes: 100);
    tracker.record(50, DateTime.utc(2026, 1, 1, 0, 0, 0));
    final p = tracker.current();
    expect(p.fraction, closeTo(0.5, 1e-9));
    expect(p.speedBps, isNull);
    expect(p.etaSeconds, isNull);
  });

  test('speed and eta derive from samples', () {
    final tracker = ProgressTracker(totalBytes: 200);
    tracker.record(0, DateTime.utc(2026, 1, 1, 0, 0, 0));
    tracker.record(100, DateTime.utc(2026, 1, 1, 0, 0, 2));
    final p = tracker.current();
    expect(p.receivedBytes, 100);
    expect(p.fraction, closeTo(0.5, 1e-9));
    expect(p.speedBps, closeTo(50, 1e-9));
    expect(p.etaSeconds, closeTo(2, 1e-9));
  });

  test('zero total is complete', () {
    final tracker = ProgressTracker(totalBytes: 0);
    expect(tracker.current().fraction, 1.0);
  });

  test('fraction clamps between 0 and 1', () {
    final tracker = ProgressTracker(totalBytes: 100);
    tracker.record(150, DateTime.utc(2026, 1, 1, 0, 0, 1));
    expect(tracker.current().fraction, 1.0);
  });
}
