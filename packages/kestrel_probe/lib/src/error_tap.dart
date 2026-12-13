import 'dart:developer' as developer;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Chains Flutter and Dart async error handlers and posts `kestrel.error`.
final class ErrorTap {
  bool _installed = false;
  FlutterExceptionHandler? _previousFlutterOnError;
  ErrorCallback? _previousPlatformOnError;

  /// Installs the error hooks once, preserving existing handlers.
  void install() {
    if (_installed) return;
    _installed = true;

    _previousFlutterOnError = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      _emitFlutterError(details);
      _previousFlutterOnError?.call(details);
    };

    _previousPlatformOnError = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      _emitAsyncError(error, stack);
      return _previousPlatformOnError?.call(error, stack) ?? false;
    };
  }

  void _emitFlutterError(FlutterErrorDetails details) {
    final message = details.exceptionAsString();
    final stack = details.stack?.toString();
    final type = _classifyFlutterMessage(message);
    final alert = RuntimeAlert(
      severity: AlertSeverity.error,
      type: type,
      message: message,
      source: _parseFirstAppSource(
        '${details.toStringShort()}\n$message\n${stack ?? ''}',
      ),
      stackTrace: _truncate(stack),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    developer.postEvent(kestrelErrorEventKind, alert.toJson());
  }

  void _emitAsyncError(Object error, StackTrace stack) {
    final stackStr = stack.toString();
    final alert = RuntimeAlert(
      severity: AlertSeverity.error,
      type: RuntimeAlertType.uncaughtAsyncError,
      message: error.toString(),
      source: _parseFirstAppSource(stackStr),
      stackTrace: _truncate(stackStr),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
    developer.postEvent(kestrelErrorEventKind, alert.toJson());
  }

  RuntimeAlertType _classifyFlutterMessage(String message) {
    if (message.contains('RenderFlex overflowed')) {
      return RuntimeAlertType.renderFlexOverflow;
    }
    if (message.contains('setState() called after dispose()')) {
      return RuntimeAlertType.lifecycleError;
    }
    return RuntimeAlertType.flutterError;
  }

  SourceLocation? _parseFirstAppSource(String text) {
    final pattern = RegExp(
      r'(package:[^\s\)]+\.dart|lib/[^\s\)]+\.dart):(\d+)(?::(\d+))?',
    );
    for (final match in pattern.allMatches(text)) {
      final file = match.group(1)!;
      if (file.startsWith('package:flutter/') ||
          file.startsWith('package:kestrel_probe/')) {
        continue;
      }
      final line = int.tryParse(match.group(2) ?? '');
      final column = int.tryParse(match.group(3) ?? '');
      if (line != null) {
        return SourceLocation(file: file, line: line, column: column);
      }
    }
    return null;
  }

  String? _truncate(String? text, {int maxChars = 1500}) {
    if (text == null || text.isEmpty) return null;
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}\n...<truncated>';
  }
}
