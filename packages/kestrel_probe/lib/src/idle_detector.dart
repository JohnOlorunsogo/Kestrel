import 'package:flutter/scheduler.dart';

/// Result of waiting for the Flutter UI scheduler to settle.
final class IdleResult {
  /// Creates an [IdleResult].
  const IdleResult({required this.settled, required this.elapsedMs});

  /// Whether the scheduler stayed idle for the full quiet window.
  final bool settled;

  /// Total elapsed wait time in milliseconds.
  final int elapsedMs;

  /// Serializes this result to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'settled': settled,
    'elapsedMs': elapsedMs,
  };
}

/// Detects when Flutter has no scheduled frames or active ticker callbacks.
final class IdleDetector {
  /// Waits until the scheduler is idle for [quietMs], up to [timeoutMs].
  Future<IdleResult> waitForIdle({
    int quietMs = 250,
    int timeoutMs = 4000,
    int pollMs = 40,
  }) async {
    final stopwatch = Stopwatch()..start();
    var quietElapsed = 0;

    while (stopwatch.elapsedMilliseconds < timeoutMs) {
      final scheduler = SchedulerBinding.instance;
      final isBusy =
          scheduler.hasScheduledFrame || scheduler.transientCallbackCount > 0;
      if (isBusy) {
        quietElapsed = 0;
      } else {
        quietElapsed += pollMs;
        if (quietElapsed >= quietMs) {
          return IdleResult(
            settled: true,
            elapsedMs: stopwatch.elapsedMilliseconds,
          );
        }
      }
      await Future<void>.delayed(Duration(milliseconds: pollMs));
    }

    return IdleResult(settled: false, elapsedMs: stopwatch.elapsedMilliseconds);
  }
}
