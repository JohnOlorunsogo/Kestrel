import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:logging/logging.dart';

import '../brain/prompt_builder.dart';
import '../brain/qa_brain.dart';
import '../config/kestrel_config.dart';
import '../input/input_driver.dart';
import '../perception/perceiver.dart';
import 'dead_control_detector.dart';

/// Recorded trace of one completed verification step.
final class StepRecord {
  /// Creates a [StepRecord].
  const StepRecord({
    required this.observation,
    required this.decision,
    required this.latencyMs,
    required this.tokensUsed,
    required this.fingerprintChanged,
  });

  /// Captured observation.
  final StepObservation observation;

  /// VLM decision for this step.
  final AgentDecision decision;

  /// VLM round-trip latency in milliseconds.
  final int latencyMs;

  /// Total tokens consumed on this step.
  final int tokensUsed;

  /// Whether the screen fingerprint changed relative to the prior step.
  final bool fingerprintChanged;
}

/// Returns `true` if [finding] should cause a passing run to fail.
///
/// Authoritative deterministic detector findings (runtime errors, layout
/// overflows, dead controls) and `high`/`critical` VLM findings are blocking;
/// `low`/`medium` VLM observations are kept as non-blocking notes.
bool isBlockingFinding(Finding finding) =>
    finding.origin == FindingOrigin.detector ||
    finding.severity == FindingSeverity.high ||
    finding.severity == FindingSeverity.critical;

/// Final outcome and collected defects of a Kestrel verification run.
final class RunReport {
  /// Creates a [RunReport].
  const RunReport({
    required this.goal,
    required this.mode,
    required this.verdict,
    required this.verdictReason,
    required this.summary,
    required this.steps,
    required this.findings,
    required this.totalTokens,
    required this.elapsedMs,
    required this.stopReason,
  });

  /// User goal verified.
  final String goal;

  /// QA mode used.
  final QaMode mode;

  /// Final verdict.
  final RunVerdict verdict;

  /// Human-readable explanation of why [verdict] was chosen.
  final String verdictReason;

  /// Concise run summary.
  final String summary;

  /// All executed steps.
  final List<StepRecord> steps;

  /// Deduplicated findings (authoritative detectors first, then VLM).
  final List<Finding> findings;

  /// Total LLM tokens consumed.
  final int totalTokens;

  /// Total wall-clock elapsed duration in milliseconds.
  final int elapsedMs;

  /// Why the loop terminated (`done`, `max_steps`, `max_tokens`, `timeout`, `dead_control`).
  final String stopReason;

  /// Serializes this report to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'goal': goal,
    'mode': mode.name,
    'verdict': verdict.name,
    'verdictReason': verdictReason,
    'summary': summary,
    'stopReason': stopReason,
    'stepCount': steps.length,
    'totalTokens': totalTokens,
    'elapsedMs': elapsedMs,
    'findings': findings.map((Finding f) => f.toJson()).toList(),
    'steps': steps
        .map(
          (StepRecord s) => <String, Object?>{
            'step': s.observation.step,
            'route': s.observation.routeOrUnknown,
            'thought': s.decision.thought,
            'action': s.decision.action.toJson(),
            'runtimeAlertCount': s.observation.runtimeAlerts.length,
            'fingerprintChanged': s.fingerprintChanged,
            'latencyMs': s.latencyMs,
            'tokensUsed': s.tokensUsed,
          },
        )
        .toList(),
  };
}

extension on StepObservation {
  String get routeOrUnknown => snapshot.route ?? '(unknown)';
}

/// Callback invoked when a step hits a transient failure and is retried.
typedef StepRetryCallback = void Function(
  int step,
  String phase,
  int attempt,
  int maxRetries,
  Object error,
  Duration delay,
);

/// Bounded Observe → Reason → Act → Detect verification loop.
final class VerifyLoop {
  /// Creates a [VerifyLoop].
  VerifyLoop({
    required this.perceiver,
    required this.brain,
    required this.inputDriver,
    this.budget = const BudgetConfig(),
    this.retry = const RetryConfig(),
    Logger? logger,
  }) : _logger = logger ?? Logger('kestrel.loop');

  /// Observation capturer.
  final Perceiver perceiver;

  /// VLM decision engine.
  final QaBrain brain;

  /// UI action executor.
  final InputDriver inputDriver;

  /// Step, token, time, and dead-control limits.
  final BudgetConfig budget;

  /// Retry policy for transient step/device/probe/LLM errors.
  final RetryConfig retry;

  final Logger _logger;

  /// Executes the verification loop for [goal] and returns a [RunReport].
  Future<RunReport> run({
    required String goal,
    String? specText,
    Future<void> Function(StepRecord record)? onStep,
    StepRetryCallback? onRetry,
  }) async {
    final stopwatch = Stopwatch()..start();
    final deadControl = DeadControlDetector(
      threshold: budget.deadControlThreshold,
    );
    final steps = <StepRecord>[];
    final history = <StepHistoryEntry>[];
    final findingsByKey = <String, Finding>{};

    var totalTokens = 0;
    var stopReason = 'max_steps';
    var verdict = RunVerdict.fail;
    var verdictReason = 'reached max steps (${budget.maxSteps}) without done';
    var summary = 'Reached maximum step limit (${budget.maxSteps}).';

    AgentAction? previousAction;
    UiElement? previousTarget;
    var consecutiveErrors = 0;

    var step = 1;
    while (step <= budget.maxSteps) {
      if (stopwatch.elapsed.inSeconds >= budget.timeoutSeconds) {
        stopReason = 'timeout';
        verdictReason = 'timed out after ${budget.timeoutSeconds}s';
        summary = 'Run timed out after ${budget.timeoutSeconds}s.';
        break;
      }

      var currentPhase = 'observe';
      try {
        final observation = await perceiver.observe(step);

        // 1. Convert deterministic runtime alerts into authoritative findings.
        for (final alert in observation.runtimeAlerts) {
          final finding = _findingFromAlert(alert, step: step);
          findingsByKey.putIfAbsent(finding.dedupKey, () => finding);
        }

        // 2. Check for dead/unresponsive controls via fingerprint stagnation.
        final stagnation = deadControl.observe(
          step: step,
          fingerprint: observation.fingerprint,
          lastAction: previousAction,
          targetElement: previousTarget,
        );
        if (stagnation.finding != null) {
          findingsByKey.putIfAbsent(
            stagnation.finding!.dedupKey,
            () => stagnation.finding!,
          );
          stopReason = 'dead_control';
          verdict = RunVerdict.fail;
          verdictReason = 'dead control detected';
          summary = stagnation.finding!.title;
          break;
        }

        // 3. Ask QA brain for next action.
        currentPhase = 'decide';
        final turn = await brain.decide(
          goal: goal,
          observation: observation,
          history: history,
          specText: specText,
        );
        totalTokens += turn.usage.totalTokens;

        for (final vlmFinding in turn.decision.findings) {
          findingsByKey.putIfAbsent(vlmFinding.dedupKey, () => vlmFinding);
        }

        final record = StepRecord(
          observation: observation,
          decision: turn.decision,
          latencyMs: turn.latencyMs,
          tokensUsed: turn.usage.totalTokens,
          fingerprintChanged: stagnation.changed,
        );
        steps.add(record);
        if (onStep != null) {
          await onStep(record);
        }

        final action = turn.decision.action;
        _logger.info('Step $step: ${action.type} — ${turn.decision.thought}');

        history.add(
          StepHistoryEntry(
            step: step,
            route: observation.snapshot.route,
            actionSummary: _summarizeAction(action),
            runtimeAlertCount: observation.runtimeAlerts.length,
            fingerprintChanged: stagnation.changed,
          ),
        );

        if (action is DoneAction) {
          stopReason = 'done';
          verdict = action.verdict;
          verdictReason = action.verdict == RunVerdict.pass
              ? 'goal completed'
              : 'agent reported ${action.verdict.name}';
          summary = action.summary;
          break;
        }

        if (totalTokens >= budget.maxTokens) {
          stopReason = 'max_tokens';
          verdictReason =
              'reached token budget ($totalTokens >= ${budget.maxTokens})';
          summary =
              'Reached token budget ($totalTokens >= ${budget.maxTokens}).';
          break;
        }

        // 4. Execute chosen action.
        currentPhase = 'execute';
        previousAction = action;
        previousTarget = _lookupTarget(observation.snapshot, action);
        await inputDriver.execute(
          action,
          snapshotId: observation.snapshot.snapshotId,
        );

        consecutiveErrors = 0;
        step += 1;
      } on Object catch (error) {
        consecutiveErrors += 1;
        if (consecutiveErrors > retry.maxRetries) {
          stopReason = 'unrecoverable_error';
          verdict = RunVerdict.blocked;
          verdictReason =
              'unrecoverable $currentPhase error after '
              '${retry.maxRetries} retries';
          summary = 'Aborted on step $step ($currentPhase): $error';
          _logger.severe(summary);
          break;
        }
        final delay = retry.delayForAttempt(consecutiveErrors);
        _logger.warning(
          'Step $step ($currentPhase) failed ($error); '
          'retrying $consecutiveErrors/${retry.maxRetries} '
          'in ${delay.inMilliseconds}ms',
        );
        onRetry?.call(
          step,
          currentPhase,
          consecutiveErrors,
          retry.maxRetries,
          error,
          delay,
        );
        await Future<void>.delayed(delay);
      }
    }

    stopwatch.stop();
    final orderedFindings = findingsByKey.values.toList()
      ..sort((Finding a, Finding b) {
        if (a.origin != b.origin) {
          return a.origin == FindingOrigin.detector ? -1 : 1;
        }
        return a.step.compareTo(b.step);
      });

    final blockingCount = orderedFindings.where(isBlockingFinding).length;
    final noteCount = orderedFindings.length - blockingCount;
    if (verdict == RunVerdict.pass) {
      if (blockingCount > 0) {
        verdict = RunVerdict.fail;
        verdictReason =
            'downgraded from PASS by $blockingCount blocking '
            'finding${blockingCount == 1 ? '' : 's'}';
      } else if (noteCount > 0) {
        verdictReason =
            'goal completed with $noteCount non-blocking '
            'note${noteCount == 1 ? '' : 's'}';
      }
    }

    return RunReport(
      goal: goal,
      mode: brain.promptBuilder.mode,
      verdict: verdict,
      verdictReason: verdictReason,
      summary: summary,
      steps: steps,
      findings: orderedFindings,
      totalTokens: totalTokens,
      elapsedMs: stopwatch.elapsedMilliseconds,
      stopReason: stopReason,
    );
  }

  Finding _findingFromAlert(RuntimeAlert alert, {required int step}) {
    final category = switch (alert.type) {
      RuntimeAlertType.renderFlexOverflow => 'layout_overflow',
      RuntimeAlertType.uncaughtAsyncError => 'async_error',
      RuntimeAlertType.lifecycleError => 'lifecycle_error',
      RuntimeAlertType.flutterError => 'flutter_error',
      RuntimeAlertType.other => 'runtime_error',
    };
    final severity = switch (alert.type) {
      RuntimeAlertType.uncaughtAsyncError => FindingSeverity.high,
      RuntimeAlertType.lifecycleError => FindingSeverity.high,
      RuntimeAlertType.renderFlexOverflow => FindingSeverity.medium,
      _ => FindingSeverity.medium,
    };
    return Finding(
      severity: severity,
      category: category,
      title: alert.message,
      evidence: alert.stackTrace ?? alert.message,
      step: step,
      origin: FindingOrigin.detector,
      source: alert.source,
    );
  }

  UiElement? _lookupTarget(UiSnapshot snapshot, AgentAction action) {
    final int? targetId = switch (action) {
      TapAction(:final elementId) => elementId,
      EnterTextAction(:final elementId) => elementId,
      ScrollAction(:final elementId) => elementId,
      _ => null,
    };
    if (targetId == null) return null;
    for (final element in snapshot.elements) {
      if (element.id == targetId) return element;
    }
    return null;
  }

  String _summarizeAction(AgentAction action) => switch (action) {
    TapAction(:final elementId) => 'tap(#$elementId)',
    EnterTextAction(:final elementId, :final text) =>
      'enterText(#$elementId, "${text.length > 24 ? '${text.substring(0, 24)}...' : text}")',
    ScrollAction(:final direction) => 'scroll(${direction.name})',
    BackAction() => 'back()',
    WaitAction(:final durationMs) => 'wait(${durationMs}ms)',
    DoneAction(:final verdict) => 'done(${verdict.name})',
  };
}
