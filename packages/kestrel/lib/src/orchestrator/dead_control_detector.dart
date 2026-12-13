import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Tracks consecutive actions that produce zero UI fingerprint change.
final class DeadControlDetector {
  /// Creates a [DeadControlDetector] triggering after [threshold] stagnant steps.
  DeadControlDetector({this.threshold = 3});

  /// Number of consecutive unchanged steps before flagging a dead control.
  final int threshold;

  String? _lastFingerprint;
  int _stagnantCount = 0;

  /// Records [fingerprint] after executing [lastAction] and returns a
  /// deterministic [Finding] if the stagnation threshold is reached.
  ({bool changed, Finding? finding}) observe({
    required int step,
    required String fingerprint,
    required AgentAction? lastAction,
    UiElement? targetElement,
  }) {
    final previous = _lastFingerprint;
    _lastFingerprint = fingerprint;

    if (previous == null) {
      return (changed: true, finding: null);
    }

    if (fingerprint != previous) {
      _stagnantCount = 0;
      return (changed: true, finding: null);
    }

    // Waiting intentionally is not a dead-control failure.
    if (lastAction is WaitAction || lastAction == null) {
      return (changed: false, finding: null);
    }

    _stagnantCount += 1;
    if (_stagnantCount >= threshold) {
      final label =
          targetElement?.label ?? targetElement?.widgetType ?? 'control';
      return (
        changed: false,
        finding: Finding(
          severity: FindingSeverity.medium,
          category: 'dead_control',
          title: 'Unresponsive control "$label" produced no UI change',
          evidence:
              '$_stagnantCount consecutive actions (last: ${lastAction.type}) '
              'yielded identical screen fingerprint $fingerprint.',
          step: step,
          origin: FindingOrigin.detector,
          source: targetElement?.source,
          elementId: targetElement?.id,
        ),
      );
    }

    return (changed: false, finding: null);
  }
}
