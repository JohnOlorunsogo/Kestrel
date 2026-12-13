import 'dart:convert';

import '../perception/perceiver.dart';

/// Verification mode for the QA agent.
enum QaMode {
  /// Verify the stated user journey end to end and flag any bugs encountered.
  smoke,

  /// Actively probe edge cases (empty inputs, rapid taps, back navigation).
  adversarial;

  /// Parses a [QaMode] by name, defaulting to [smoke].
  static QaMode fromName(String? value) => QaMode.values.firstWhere(
    (QaMode m) => m.name == value,
    orElse: () => QaMode.smoke,
  );
}

/// Summary of a prior step included in the rolling text history.
final class StepHistoryEntry {
  /// Creates a [StepHistoryEntry].
  const StepHistoryEntry({
    required this.step,
    required this.route,
    required this.actionSummary,
    required this.runtimeAlertCount,
    required this.fingerprintChanged,
  });

  /// Step number.
  final int step;

  /// Route name during the step.
  final String? route;

  /// Short description of the action taken.
  final String actionSummary;

  /// Number of runtime alerts seen on this step.
  final int runtimeAlertCount;

  /// Whether the screen fingerprint changed after the previous step.
  final bool fingerprintChanged;
}

/// Builds system and user prompts for the skeptical QA VLM.
final class PromptBuilder {
  /// Creates a [PromptBuilder].
  const PromptBuilder({required this.mode});

  /// Active QA mode.
  final QaMode mode;

  /// Returns the system prompt framing the model as a skeptical senior QA.
  String buildSystemPrompt() {
    final modeInstructions = switch (mode) {
      QaMode.smoke =>
        'Mode: SMOKE. Complete the goal end to end. Report any visual overflow, '
            'dead control, broken state, or runtime error you observe along the way.',
      QaMode.adversarial =>
        'Mode: ADVERSARIAL. Your primary objective is to uncover real user-facing '
            'defects while pursuing the goal. Probe edge cases on forms and flows: '
            'try empty submissions, test promo/secondary buttons, navigate back after '
            'confirmation to verify state cleanup, and check for duplicate actions.',
    };

    return '''
You are Kestrel, an independent, skeptical senior QA engineer testing a running Flutter mobile app.
Your job is to FIND REAL USER-FACING DEFECTS, not to assume the app works.

$modeInstructions

You are given:
1. A Set-of-Mark (SoM) screenshot with numbered bounding boxes [1], [2], ...
2. A compact JSON observation containing the interactive elements, visible text, and any runtime alerts captured from the Dart VM.

Rules:
- Respond ONLY with a single JSON object matching:
  {"thought": string, "findings": [{"severity": "low|medium|high|critical", "category": string, "title": string, "evidence": string, "elementId"?: int}], "action": {...}}
- Valid actions:
  - {"type": "tap", "elementId": <int>, "expectation": "<string>"}
  - {"type": "enterText", "elementId": <int>, "text": "<string>", "expectation": "<string>"}
  - {"type": "scroll", "direction": "up|down|left|right", "elementId"?: <int>, "distance"?: 300, "expectation": "<string>"}
  - {"type": "back", "expectation": "<string>"}
  - {"type": "wait", "durationMs": 1000, "expectation": "<string>"}
  - {"type": "done", "verdict": "pass|fail|blocked", "summary": "<string>"}
- Runtime alerts from the Dart VM are already recorded deterministically; do not repeat them unless adding visual context.
- Every finding MUST cite concrete evidence (visible text, element ID, or observed mismatch). Never invent defects.
- Always select elementId from the current observation's `elements` list.
''';
  }

  /// Builds the per-step user prompt combining goal, spec, history, and payload.
  String buildUserPrompt({
    required String goal,
    required StepObservation observation,
    required List<StepHistoryEntry> history,
    String? specText,
    int maxHistory = 6,
  }) {
    final buffer = StringBuffer()..writeln('GOAL: $goal');
    if (specText != null && specText.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('SPECIFICATION:')
        ..writeln(specText.trim());
    }

    if (history.isNotEmpty) {
      final recent = history.length > maxHistory
          ? history.sublist(history.length - maxHistory)
          : history;
      buffer
        ..writeln()
        ..writeln('RECENT STEPS:');
      for (final h in recent) {
        buffer.writeln(
          '- Step ${h.step} (route=${h.route ?? "?"}): ${h.actionSummary} '
          '[changed=${h.fingerprintChanged}, alerts=${h.runtimeAlertCount}]',
        );
      }
    }

    buffer
      ..writeln()
      ..writeln('CURRENT OBSERVATION JSON:')
      ..writeln(jsonEncode(observation.toVlmPayload()));
    return buffer.toString();
  }
}
