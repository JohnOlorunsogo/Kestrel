import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:logging/logging.dart';

import '../llm/llm_client.dart';
import '../perception/perceiver.dart';
import 'action_parser.dart';
import 'prompt_builder.dart';

/// Result of a single QA brain turn including token usage and latency.
final class BrainTurnResult {
  /// Creates a [BrainTurnResult].
  const BrainTurnResult({
    required this.decision,
    required this.usage,
    required this.latencyMs,
  });

  /// Parsed, validated decision.
  final AgentDecision decision;

  /// Token usage across the turn (including any retry).
  final LlmUsage usage;

  /// Total latency in milliseconds.
  final int latencyMs;
}

/// Calls the configured [LlmClient] and parses a valid [AgentDecision].
final class QaBrain {
  /// Creates a [QaBrain].
  QaBrain({
    required this.llmClient,
    required this.promptBuilder,
    Logger? logger,
  }) : _logger = logger ?? Logger('kestrel.brain');

  /// Multimodal LLM client.
  final LlmClient llmClient;

  /// System/user prompt builder.
  final PromptBuilder promptBuilder;

  final Logger _logger;

  /// Decides the next action for [observation], retrying once on invalid JSON.
  Future<BrainTurnResult> decide({
    required String goal,
    required StepObservation observation,
    required List<StepHistoryEntry> history,
    String? specText,
  }) async {
    final systemPrompt = promptBuilder.buildSystemPrompt();
    final userPrompt = promptBuilder.buildUserPrompt(
      goal: goal,
      observation: observation,
      history: history,
      specText: specText,
    );

    final first = await llmClient.complete(
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      imagePng: observation.somScreenshot,
    );

    try {
      final decision = ActionParser.parse(
        first.content,
        step: observation.step,
      );
      return BrainTurnResult(
        decision: decision,
        usage: first.usage,
        latencyMs: first.latencyMs,
      );
    } on FormatException catch (error) {
      _logger.warning(
        'Invalid VLM JSON on step ${observation.step}, retrying: $error',
      );
      final retryPrompt =
          '$userPrompt\n\nPREVIOUS RESPONSE WAS INVALID JSON ($error). '
          'Return ONLY a valid JSON object with keys "thought", "findings", "action".';
      final second = await llmClient.complete(
        systemPrompt: systemPrompt,
        userPrompt: retryPrompt,
        imagePng: observation.somScreenshot,
      );
      final decision = ActionParser.parse(
        second.content,
        step: observation.step,
      );
      return BrainTurnResult(
        decision: decision,
        usage: LlmUsage(
          promptTokens: first.usage.promptTokens + second.usage.promptTokens,
          completionTokens:
              first.usage.completionTokens + second.usage.completionTokens,
          totalTokens: first.usage.totalTokens + second.usage.totalTokens,
        ),
        latencyMs: first.latencyMs + second.latencyMs,
      );
    }
  }
}
