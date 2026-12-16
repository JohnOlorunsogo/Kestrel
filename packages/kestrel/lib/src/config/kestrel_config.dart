import 'package:file/file.dart';
import 'package:yaml/yaml.dart';

/// LLM endpoint configuration (OpenAI-compatible; defaults to LM Studio).
final class LlmConfig {
  /// Creates an [LlmConfig].
  const LlmConfig({
    this.baseUrl = 'http://localhost:1234/v1',
    this.model = 'gemma-4',
    this.modelExplicit = false,
    this.apiKeyEnv = 'KESTREL_LLM_API_KEY',
    this.temperature = 0.2,
    this.timeoutSeconds = 120,
  });

  /// Base URL of the OpenAI-compatible API.
  final String baseUrl;

  /// Model identifier to pass in `/chat/completions`.
  final String model;

  /// Whether [model] was explicitly specified in config or CLI flags.
  final bool modelExplicit;

  /// Environment variable name holding the optional Bearer token.
  final String apiKeyEnv;

  /// Sampling temperature.
  final double temperature;

  /// Per-request HTTP timeout in seconds.
  final int timeoutSeconds;

  /// Returns a copy with overridden fields.
  LlmConfig copyWith({
    String? baseUrl,
    String? model,
    bool? modelExplicit,
    String? apiKeyEnv,
    double? temperature,
    int? timeoutSeconds,
  }) => LlmConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    modelExplicit: modelExplicit ?? (model != null ? true : this.modelExplicit),
    apiKeyEnv: apiKeyEnv ?? this.apiKeyEnv,
    temperature: temperature ?? this.temperature,
    timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
  );
}

/// Budget guard limits for a verification run.
final class BudgetConfig {
  /// Creates a [BudgetConfig].
  const BudgetConfig({
    this.maxSteps = 20,
    this.maxTokens = 120000,
    this.timeoutSeconds = 300,
    this.deadControlThreshold = 3,
  });

  /// Maximum agent turns before halting.
  final int maxSteps;

  /// Maximum cumulative VLM tokens before halting.
  final int maxTokens;

  /// Maximum total wall-clock run time in seconds.
  final int timeoutSeconds;

  /// Consecutive no-change steps that trigger a dead-control defect.
  final int deadControlThreshold;

  /// Returns a copy with overridden fields.
  BudgetConfig copyWith({
    int? maxSteps,
    int? maxTokens,
    int? timeoutSeconds,
    int? deadControlThreshold,
  }) => BudgetConfig(
    maxSteps: maxSteps ?? this.maxSteps,
    maxTokens: maxTokens ?? this.maxTokens,
    timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
    deadControlThreshold: deadControlThreshold ?? this.deadControlThreshold,
  );
}

/// Target Flutter application launch configuration.
final class AppConfig {
  /// Creates an [AppConfig].
  const AppConfig({this.dir, this.device, this.flavor});

  /// Path to the Flutter app directory.
  final String? dir;

  /// Target Flutter device ID (e.g., iOS Simulator UDID or Android emulator ID).
  final String? device;

  /// Optional Flutter build flavor.
  final String? flavor;
}

/// Retry policy for transient LLM, device, and probe failures.
final class RetryConfig {
  /// Creates a [RetryConfig].
  const RetryConfig({
    this.maxRetries = 3,
    this.baseDelayMs = 1500,
    this.maxDelayMs = 15000,
  });

  /// Maximum consecutive retry attempts before failing.
  final int maxRetries;

  /// Initial backoff delay in milliseconds (doubles each retry).
  final int baseDelayMs;

  /// Maximum backoff delay cap in milliseconds.
  final int maxDelayMs;

  /// Computes the backoff delay for 1-based retry [attempt].
  Duration delayForAttempt(int attempt) {
    final shift = (attempt - 1).clamp(0, 10);
    final ms = (baseDelayMs * (1 << shift)).clamp(0, maxDelayMs);
    return Duration(milliseconds: ms);
  }

  /// Returns a copy with overridden fields.
  RetryConfig copyWith({int? maxRetries, int? baseDelayMs, int? maxDelayMs}) =>
      RetryConfig(
        maxRetries: maxRetries ?? this.maxRetries,
        baseDelayMs: baseDelayMs ?? this.baseDelayMs,
        maxDelayMs: maxDelayMs ?? this.maxDelayMs,
      );
}

/// Top-level configuration loaded from `kestrel.yaml` and CLI flags.
final class KestrelConfig {
  /// Creates a [KestrelConfig].
  const KestrelConfig({
    this.llm = const LlmConfig(),
    this.budget = const BudgetConfig(),
    this.retry = const RetryConfig(),
    this.app = const AppConfig(),
    this.preRunHooks = const <String>[],
  });

  /// Loads configuration from [file], or returns defaults if missing.
  factory KestrelConfig.fromFile(File file) {
    if (!file.existsSync()) return const KestrelConfig();
    return KestrelConfig.fromYamlString(file.readAsStringSync());
  }

  /// Parses configuration from a YAML string.
  factory KestrelConfig.fromYamlString(String content) {
    final doc = loadYaml(content);
    if (doc is! YamlMap) return const KestrelConfig();

    final llmMap = doc['llm'] as YamlMap?;
    final budgetMap = doc['budget'] as YamlMap?;
    final retryMap = doc['retry'] as YamlMap?;
    final appMap = doc['app'] as YamlMap?;
    final hooksMap = doc['hooks'] as YamlMap?;

    final preRunRaw = hooksMap?['preRun'] as YamlList?;
    final preRun = preRunRaw == null
        ? const <String>[]
        : preRunRaw.map((Object? e) => e.toString()).toList(growable: false);

    final configuredModel = llmMap?['model'] as String?;
    return KestrelConfig(
      llm: LlmConfig(
        baseUrl: llmMap?['baseUrl'] as String? ?? 'http://localhost:1234/v1',
        model: configuredModel ?? 'gemma-4',
        modelExplicit: configuredModel != null && configuredModel.isNotEmpty,
        apiKeyEnv: llmMap?['apiKeyEnv'] as String? ?? 'KESTREL_LLM_API_KEY',
        temperature: (llmMap?['temperature'] as num?)?.toDouble() ?? 0.2,
        timeoutSeconds: (llmMap?['timeoutSeconds'] as num?)?.toInt() ?? 120,
      ),
      budget: BudgetConfig(
        maxSteps: (budgetMap?['maxSteps'] as num?)?.toInt() ?? 20,
        maxTokens: (budgetMap?['maxTokens'] as num?)?.toInt() ?? 120000,
        timeoutSeconds: (budgetMap?['timeoutSeconds'] as num?)?.toInt() ?? 300,
        deadControlThreshold:
            (budgetMap?['deadControlThreshold'] as num?)?.toInt() ?? 3,
      ),
      retry: RetryConfig(
        maxRetries: (retryMap?['maxRetries'] as num?)?.toInt() ?? 3,
        baseDelayMs: (retryMap?['baseDelayMs'] as num?)?.toInt() ?? 1500,
        maxDelayMs: (retryMap?['maxDelayMs'] as num?)?.toInt() ?? 15000,
      ),
      app: AppConfig(
        dir: appMap?['dir'] as String?,
        device: appMap?['device'] as String?,
        flavor: appMap?['flavor'] as String?,
      ),
      preRunHooks: preRun,
    );
  }

  /// LLM client configuration.
  final LlmConfig llm;

  /// Loop budget limits.
  final BudgetConfig budget;

  /// Retry policy for transient network, model, or device errors.
  final RetryConfig retry;

  /// Flutter app launch configuration.
  final AppConfig app;

  /// Shell commands executed before launching a verification run.
  final List<String> preRunHooks;
}
