import 'geometry.dart';

/// Severity of a runtime alert captured from the Flutter VM.
enum AlertSeverity {
  /// Non-fatal diagnostic warning.
  warning,

  /// Runtime error or exception.
  error,

  /// Fatal crash or unrecoverable failure.
  fatal;

  /// Parses an [AlertSeverity] by name, defaulting to [error].
  static AlertSeverity fromName(String? value) =>
      AlertSeverity.values.firstWhere(
        (AlertSeverity s) => s.name == value,
        orElse: () => AlertSeverity.error,
      );
}

/// Classification of runtime errors captured during a Kestrel run.
enum RuntimeAlertType {
  /// Flutter layout overflow (`RenderFlex overflowed by ...`).
  renderFlexOverflow,

  /// Synchronous Flutter framework error (`FlutterError`).
  flutterError,

  /// Uncaught asynchronous Dart error (`PlatformDispatcher.onError`).
  uncaughtAsyncError,

  /// `setState() called after dispose()` or lifecycle violation.
  lifecycleError,

  /// Unclassified stderr or VM error output.
  other;

  /// Parses a [RuntimeAlertType] by name, defaulting to [other].
  static RuntimeAlertType fromName(String? value) =>
      RuntimeAlertType.values.firstWhere(
        (RuntimeAlertType t) => t.name == value,
        orElse: () => RuntimeAlertType.other,
      );
}

/// A normalized runtime error or warning observed during a step.
final class RuntimeAlert {
  /// Creates a [RuntimeAlert].
  const RuntimeAlert({
    required this.severity,
    required this.type,
    required this.message,
    this.source,
    this.stackTrace,
    this.timestampMs,
  });

  /// Parses a [RuntimeAlert] from JSON.
  factory RuntimeAlert.fromJson(Map<String, Object?> json) => RuntimeAlert(
    severity: AlertSeverity.fromName(json['severity'] as String?),
    type: RuntimeAlertType.fromName(json['type'] as String?),
    message: json['message'] as String,
    source: json['source'] == null
        ? null
        : SourceLocation.fromJson(json['source'] as Map<String, Object?>),
    stackTrace: json['stackTrace'] as String?,
    timestampMs: (json['timestampMs'] as num?)?.toInt(),
  );

  /// Severity level.
  final AlertSeverity severity;

  /// Normalized error classification.
  final RuntimeAlertType type;

  /// Short human-readable error message.
  final String message;

  /// First in-app Dart source location parsed from the error or stack trace.
  final SourceLocation? source;

  /// Optional truncated stack trace.
  final String? stackTrace;

  /// Epoch timestamp in milliseconds when the alert was captured.
  final int? timestampMs;

  /// Serializes this alert to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'severity': severity.name,
    'type': type.name,
    'message': message,
    if (source != null) 'source': source!.toJson(),
    if (stackTrace != null) 'stackTrace': stackTrace,
    if (timestampMs != null) 'timestampMs': timestampMs,
  };

  /// Returns a copy with updated fields.
  RuntimeAlert copyWith({
    AlertSeverity? severity,
    RuntimeAlertType? type,
    String? message,
    SourceLocation? source,
    String? stackTrace,
    int? timestampMs,
  }) => RuntimeAlert(
    severity: severity ?? this.severity,
    type: type ?? this.type,
    message: message ?? this.message,
    source: source ?? this.source,
    stackTrace: stackTrace ?? this.stackTrace,
    timestampMs: timestampMs ?? this.timestampMs,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RuntimeAlert &&
          severity == other.severity &&
          type == other.type &&
          message == other.message &&
          source == other.source &&
          stackTrace == other.stackTrace &&
          timestampMs == other.timestampMs;

  @override
  int get hashCode =>
      Object.hash(severity, type, message, source, stackTrace, timestampMs);
}
