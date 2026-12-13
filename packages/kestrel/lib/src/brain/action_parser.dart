import 'dart:convert';

import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Extracts and validates [AgentDecision] JSON from raw VLM output.
abstract final class ActionParser {
  /// Parses [rawOutput] into an [AgentDecision] for [step].
  ///
  /// Strips optional Markdown code fences and drops VLM findings lacking
  /// concrete evidence.
  static AgentDecision parse(String rawOutput, {required int step}) {
    final cleaned = _extractJsonObject(rawOutput);
    final decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException(
        'VLM output did not decode to a JSON object.',
      );
    }

    final decision = AgentDecision.fromJson(decoded, step: step);
    final verifiedFindings = decision.findings
        .where(
          (Finding f) =>
              f.title.trim().isNotEmpty && f.evidence.trim().isNotEmpty,
        )
        .toList(growable: false);

    return AgentDecision(
      thought: decision.thought,
      findings: verifiedFindings,
      action: decision.action,
    );
  }

  static String _extractJsonObject(String raw) {
    var text = raw.trim();
    // Strip optional <think>...</think> blocks emitted by reasoning models.
    text = text.replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '').trim();

    final fenceMatch = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    if (fenceMatch != null) {
      text = fenceMatch.group(1)!.trim();
    }

    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      throw FormatException('No JSON object found in VLM response: $raw');
    }
    return text.substring(start, end + 1);
  }
}
