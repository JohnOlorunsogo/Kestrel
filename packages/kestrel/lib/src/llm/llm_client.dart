import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import '../config/kestrel_config.dart';

/// Callback invoked before sleeping for a retry attempt.
typedef RetryCallback = void Function(
  int attempt,
  int maxRetries,
  Object error,
  Duration delay,
);

/// Token usage reported by an LLM completion response.
final class LlmUsage {
  /// Creates an [LlmUsage].
  const LlmUsage({
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
  });

  /// Parses usage statistics from an OpenAI-compatible `usage` object.
  factory LlmUsage.fromJson(Map<String, Object?>? json) {
    if (json == null) return const LlmUsage();
    final prompt = (json['prompt_tokens'] as num?)?.toInt() ?? 0;
    final completion = (json['completion_tokens'] as num?)?.toInt() ?? 0;
    final total =
        (json['total_tokens'] as num?)?.toInt() ?? (prompt + completion);
    return LlmUsage(
      promptTokens: prompt,
      completionTokens: completion,
      totalTokens: total,
    );
  }

  /// Input prompt tokens.
  final int promptTokens;

  /// Generated completion tokens.
  final int completionTokens;

  /// Total tokens billed/consumed.
  final int totalTokens;
}

/// Raw text response and usage returned by [LlmClient.complete].
final class LlmResponse {
  /// Creates an [LlmResponse].
  const LlmResponse({
    required this.content,
    this.usage = const LlmUsage(),
    this.latencyMs = 0,
  });

  /// Assistant text content.
  final String content;

  /// Token usage.
  final LlmUsage usage;

  /// Round-trip latency in milliseconds.
  final int latencyMs;
}

/// Abstract multimodal LLM client for the QA brain.
abstract interface class LlmClient {
  /// Sends [systemPrompt], [userPrompt], and optional [imagePng] to the VLM.
  Future<LlmResponse> complete({
    required String systemPrompt,
    required String userPrompt,
    Uint8List? imagePng,
  });

  /// Checks whether the configured endpoint responds to `/models`.
  Future<List<String>> listModels();
}

/// OpenAI-compatible `/chat/completions` client supporting LM Studio, Ollama,
/// Gemini, OpenAI, and OpenRouter.
final class OpenAiCompatibleClient implements LlmClient {
  /// Creates an [OpenAiCompatibleClient].
  OpenAiCompatibleClient({
    required this.config,
    this.retry = const RetryConfig(),
    this.onRetry,
    http.Client? httpClient,
    Map<String, String>? environment,
    Logger? logger,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _environment = environment ?? Platform.environment,
       _logger = logger ?? Logger('kestrel.llm');

  /// Endpoint and model configuration.
  final LlmConfig config;

  /// Retry policy for transient network, socket, and 5xx/429 failures.
  final RetryConfig retry;

  /// Optional hook invoked whenever a transient LLM failure triggers a retry.
  final RetryCallback? onRetry;

  http.Client _httpClient;
  final bool _ownsHttpClient;
  final Map<String, String> _environment;
  final Logger _logger;

  /// JSON Schema passed in `response_format` when supported by the server.
  static const Map<String, Object?> decisionJsonSchema = <String, Object?>{
    'name': 'kestrel_agent_decision',
    'strict': false,
    'schema': <String, Object?>{
      'type': 'object',
      'required': <String>['thought', 'findings', 'action'],
      'properties': <String, Object?>{
        'thought': <String, Object?>{'type': 'string'},
        'findings': <String, Object?>{
          'type': 'array',
          'items': <String, Object?>{
            'type': 'object',
            'required': <String>['severity', 'category', 'title', 'evidence'],
            'properties': <String, Object?>{
              'severity': <String, Object?>{'type': 'string'},
              'category': <String, Object?>{'type': 'string'},
              'title': <String, Object?>{'type': 'string'},
              'evidence': <String, Object?>{'type': 'string'},
              'elementId': <String, Object?>{'type': 'integer'},
            },
          },
        },
        'action': <String, Object?>{
          'type': 'object',
          'required': <String>['type'],
          'properties': <String, Object?>{
            'type': <String, Object?>{'type': 'string'},
            'elementId': <String, Object?>{'type': 'integer'},
            'text': <String, Object?>{'type': 'string'},
            'direction': <String, Object?>{'type': 'string'},
            'distance': <String, Object?>{'type': 'number'},
            'durationMs': <String, Object?>{'type': 'integer'},
            'verdict': <String, Object?>{'type': 'string'},
            'summary': <String, Object?>{'type': 'string'},
            'expectation': <String, Object?>{'type': 'string'},
          },
        },
      },
    },
  };

  @override
  Future<List<String>> listModels() async {
    final uri = _endpoint('/models');
    return _withRetry<List<String>>(() async {
      final response = await _httpClient
          .get(uri, headers: _headers())
          .timeout(Duration(seconds: config.timeoutSeconds));
      if (_isRetryableStatus(response.statusCode)) {
        throw _RetryableHttpException(response.statusCode, response.body, uri);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'GET $uri failed with HTTP ${response.statusCode}: ${response.body}',
          uri: uri,
        );
      }
      final decoded = jsonDecode(response.body) as Map<String, Object?>;
      final data = decoded['data'] as List<Object?>? ?? const <Object?>[];
      return data
          .whereType<Map<String, Object?>>()
          .map((Map<String, Object?> item) => item['id'] as String? ?? '')
          .where((String id) => id.isNotEmpty)
          .toList(growable: false);
    });
  }

  @override
  Future<LlmResponse> complete({
    required String systemPrompt,
    required String userPrompt,
    Uint8List? imagePng,
  }) async {
    final formats = <Map<String, Object?>?>[
      <String, Object?>{
        'type': 'json_schema',
        'json_schema': decisionJsonSchema,
      },
      <String, Object?>{'type': 'json_object'},
      null,
    ];

    Object? lastError;
    for (final format in formats) {
      try {
        return await _withRetry<LlmResponse>(
          () => _postCompletion(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            imagePng: imagePng,
            responseFormat: format,
          ),
        );
      } on _UnsupportedResponseFormatException catch (error) {
        _logger.fine('Falling back from response_format: ${error.message}');
        lastError = error;
      }
    }
    throw StateError('All response_format modes failed: $lastError');
  }

  Future<LlmResponse> _postCompletion({
    required String systemPrompt,
    required String userPrompt,
    required Uint8List? imagePng,
    required Map<String, Object?>? responseFormat,
  }) async {
    final uri = _endpoint('/chat/completions');
    final Object userContent = imagePng == null
        ? userPrompt
        : <Map<String, Object?>>[
            <String, Object?>{'type': 'text', 'text': userPrompt},
            <String, Object?>{
              'type': 'image_url',
              'image_url': <String, Object?>{
                'url': 'data:image/png;base64,${base64Encode(imagePng)}',
              },
            },
          ];

    final body = <String, Object?>{
      'model': config.model,
      'temperature': config.temperature,
      'response_format': ?responseFormat,
      'messages': <Map<String, Object?>>[
        <String, Object?>{'role': 'system', 'content': systemPrompt},
        <String, Object?>{'role': 'user', 'content': userContent},
      ],
    };

    final stopwatch = Stopwatch()..start();
    final response = await _httpClient
        .post(uri, headers: _headers(), body: jsonEncode(body))
        .timeout(Duration(seconds: config.timeoutSeconds));
    stopwatch.stop();

    if (response.statusCode == 400 || response.statusCode == 422) {
      if (responseFormat != null) {
        throw _UnsupportedResponseFormatException(response.body);
      }
    }
    if (_isRetryableStatus(response.statusCode)) {
      throw _RetryableHttpException(response.statusCode, response.body, uri);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'POST $uri failed with HTTP ${response.statusCode}: ${response.body}',
        uri: uri,
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, Object?>;
    final choices = decoded['choices'] as List<Object?>? ?? const <Object?>[];
    if (choices.isEmpty) {
      throw const FormatException('LLM response contained no choices.');
    }
    final first = choices.first as Map<String, Object?>;
    final message = first['message'] as Map<String, Object?>?;
    final content = _extractContent(message?['content']);
    final usage = LlmUsage.fromJson(decoded['usage'] as Map<String, Object?>?);

    return LlmResponse(
      content: content,
      usage: usage,
      latencyMs: stopwatch.elapsedMilliseconds,
    );
  }

  String _extractContent(Object? raw) {
    if (raw is String) return raw;
    if (raw is List<Object?>) {
      return raw
          .whereType<Map<String, Object?>>()
          .map((Map<String, Object?> part) => part['text'] as String? ?? '')
          .join('\n');
    }
    return '';
  }

  Uri _endpoint(String suffix) {
    final trimmed = config.baseUrl.endsWith('/')
        ? config.baseUrl.substring(0, config.baseUrl.length - 1)
        : config.baseUrl;
    return Uri.parse('$trimmed$suffix');
  }

  Map<String, String> _headers() {
    final apiKey = _environment[config.apiKeyEnv];
    final uri = Uri.tryParse(config.baseUrl);
    final isLocal = uri?.host == 'localhost' || uri?.host == '127.0.0.1';
    return <String, String>{
      'Content-Type': 'application/json',
      // Avoid stale keep-alive sockets against local servers (e.g. LM Studio).
      if (isLocal) 'Connection': 'close',
      if (apiKey != null && apiKey.isNotEmpty)
        'Authorization': 'Bearer $apiKey',
    };
  }

  Future<T> _withRetry<T>(Future<T> Function() action) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await action();
      } on Object catch (error) {
        if (!_isTransientError(error) || attempt >= retry.maxRetries) {
          rethrow;
        }
        final nextAttempt = attempt + 1;
        final delay = retry.delayForAttempt(nextAttempt);
        _logger.warning(
          'Transient LLM error ($error); retrying $nextAttempt/${retry.maxRetries} '
          'in ${delay.inMilliseconds}ms',
        );
        onRetry?.call(nextAttempt, retry.maxRetries, error, delay);
        _resetClientIfOwned();
        await Future<void>.delayed(delay);
      }
    }
  }

  void _resetClientIfOwned() {
    if (!_ownsHttpClient) return;
    try {
      _httpClient.close();
    } on Object {
      // Ignore close errors on broken sockets.
    }
    _httpClient = http.Client();
  }

  static bool _isRetryableStatus(int code) =>
      code == 408 || code == 429 || (code >= 500 && code <= 599);

  static bool _isTransientError(Object error) =>
      error is http.ClientException ||
      error is SocketException ||
      error is HandshakeException ||
      error is TimeoutException ||
      error is _RetryableHttpException;
}

final class _UnsupportedResponseFormatException implements Exception {
  const _UnsupportedResponseFormatException(this.message);
  final String message;
}

final class _RetryableHttpException extends HttpException {
  _RetryableHttpException(this.statusCode, String body, Uri uri)
    : super('HTTP $statusCode from $uri: $body', uri: uri);

  final int statusCode;
}
