import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kestrel/src/brain/action_parser.dart';
import 'package:kestrel/src/brain/prompt_builder.dart';
import 'package:kestrel/src/brain/qa_brain.dart';
import 'package:kestrel/src/config/kestrel_config.dart';
import 'package:kestrel/src/llm/llm_client.dart';
import 'package:kestrel/src/perception/perceiver.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('ActionParser', () {
    test('extracts JSON wrapped in think tags and markdown fences', () {
      const raw = '''
<think>
Let me inspect element 3.
</think>
```json
{
  "thought": "Clicking Pay with empty address.",
  "findings": [
    {
      "severity": "medium",
      "category": "visual",
      "title": "Clipped banner",
      "evidence": "Promo text truncated on right edge"
    },
    {
      "severity": "low",
      "category": "vague",
      "title": "Unsupported claim",
      "evidence": ""
    }
  ],
  "action": {
    "type": "tap",
    "elementId": 3,
    "expectation": "Validation error appears"
  }
}
```
''';
      final decision = ActionParser.parse(raw, step: 2);
      expect(
        decision.action,
        const TapAction(elementId: 3, expectation: 'Validation error appears'),
      );
      // Finding with empty evidence must be dropped.
      expect(decision.findings, hasLength(1));
      expect(decision.findings.first.title, 'Clipped banner');
      expect(decision.findings.first.step, 2);
    });

    test('throws FormatException when no JSON object is present', () {
      expect(
        () => ActionParser.parse('Sorry, I cannot help.', step: 1),
        throwsFormatException,
      );
    });
  });

  group('OpenAiCompatibleClient', () {
    test('falls back from json_schema to json_object on HTTP 400', () async {
      var calls = 0;
      final mockHttp = MockClient((http.Request request) async {
        calls += 1;
        final body = jsonDecode(request.body) as Map<String, Object?>;
        final format = body['response_format'] as Map<String, Object?>?;
        if (format?['type'] == 'json_schema') {
          return http.Response('json_schema unsupported', 400);
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'choices': <Object?>[
              <String, Object?>{
                'message': <String, Object?>{
                  'content':
                      '{"thought":"ok","findings":[],"action":{"type":"back"}}',
                },
              },
            ],
            'usage': <String, Object?>{
              'prompt_tokens': 120,
              'completion_tokens': 25,
              'total_tokens': 145,
            },
          }),
          200,
        );
      });

      final client = OpenAiCompatibleClient(
        config: const LlmConfig(baseUrl: 'http://localhost:1234/v1'),
        httpClient: mockHttp,
        environment: const <String, String>{},
      );

      final response = await client.complete(
        systemPrompt: 'sys',
        userPrompt: 'usr',
        imagePng: Uint8List.fromList(<int>[1, 2, 3]),
      );

      expect(calls, 2);
      expect(response.usage.totalTokens, 145);
      expect(
        ActionParser.parse(response.content, step: 1).action,
        isA<BackAction>(),
      );
    });

    test(
      'retries and recovers from Connection closed ClientException',
      () async {
        var calls = 0;
        var retryNotices = 0;
        final mockHttp = MockClient((http.Request request) async {
          calls += 1;
          if (calls <= 2) {
            throw http.ClientException(
              'Connection closed before full header was received',
              request.url,
            );
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'choices': <Object?>[
                <String, Object?>{
                  'message': <String, Object?>{
                    'content': '{"thought":"recovered","findings":[],"action":{"type":"done","verdict":"pass","summary":"OK"}}',
                  },
                },
              ],
              'usage': <String, Object?>{'total_tokens': 50},
            }),
            200,
          );
        });

        final client = OpenAiCompatibleClient(
          config: const LlmConfig(baseUrl: 'http://localhost:1234/v1'),
          retry: const RetryConfig(
            maxRetries: 3,
            baseDelayMs: 1,
            maxDelayMs: 5,
          ),
          onRetry: (_, _, _, _) => retryNotices += 1,
          httpClient: mockHttp,
          environment: const <String, String>{},
        );

        final response = await client.complete(
          systemPrompt: 'sys',
          userPrompt: 'usr',
        );
        expect(calls, 3);
        expect(retryNotices, 2);
        expect(
          ActionParser.parse(response.content, step: 1).action,
          isA<DoneAction>(),
        );
      },
    );
  });

  group('QaBrain', () {
    test('retries once when first VLM output is malformed JSON', () async {
      final fake = _QueuedLlmClient(<String>[
        'not json at all',
        '{"thought":"recovered","findings":[],"action":{"type":"done","verdict":"pass","summary":"OK"}}',
      ]);
      final brain = QaBrain(
        llmClient: fake,
        promptBuilder: const PromptBuilder(mode: QaMode.smoke),
      );
      final obs = StepObservation(
        step: 1,
        platform: 'ios',
        snapshot: const UiSnapshot(
          snapshotId: 1,
          viewport: ViewportInfo(width: 400, height: 800, devicePixelRatio: 3),
          elements: <UiElement>[],
          visibleText: <String>['Home'],
        ),
        fingerprint: 'abc',
        rawScreenshot: Uint8List(0),
        somScreenshot: Uint8List(0),
        runtimeAlerts: const <RuntimeAlert>[],
        settled: true,
      );

      final result = await brain.decide(
        goal: 'Verify home',
        observation: obs,
        history: const <StepHistoryEntry>[],
      );
      expect(fake.callCount, 2);
      expect(result.decision.action, isA<DoneAction>());
      expect(result.usage.totalTokens, 200);
    });
  });
}

final class _QueuedLlmClient implements LlmClient {
  _QueuedLlmClient(this._responses);

  final List<String> _responses;
  int callCount = 0;

  @override
  Future<LlmResponse> complete({
    required String systemPrompt,
    required String userPrompt,
    Uint8List? imagePng,
  }) async {
    final content = _responses[callCount];
    callCount += 1;
    return LlmResponse(
      content: content,
      usage: const LlmUsage(
        promptTokens: 80,
        completionTokens: 20,
        totalTokens: 100,
      ),
    );
  }

  @override
  Future<List<String>> listModels() async => const <String>['gemma-4'];
}
