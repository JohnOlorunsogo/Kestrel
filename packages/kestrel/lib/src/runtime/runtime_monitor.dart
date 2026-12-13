import 'dart:async';
import 'dart:convert';

import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:logging/logging.dart';
import 'package:vm_service/vm_service.dart' hide SourceLocation;

/// Listens to Dart VM Service streams and buffers normalized [RuntimeAlert]s.
final class RuntimeMonitor {
  /// Creates a [RuntimeMonitor].
  RuntimeMonitor({Logger? logger})
    : _logger = logger ?? Logger('kestrel.runtime');

  final Logger _logger;
  final List<RuntimeAlert> _buffer = <RuntimeAlert>[];
  final List<StreamSubscription<Event>> _subscriptions =
      <StreamSubscription<Event>>[];

  /// Subscribes to `Extension` and `Stderr` streams on [vmService].
  Future<void> start(VmService vmService) async {
    await _tryStreamListen(vmService, EventStreams.kExtension);
    await _tryStreamListen(vmService, EventStreams.kStderr);

    _subscriptions.add(vmService.onExtensionEvent.listen(handleExtensionEvent));
    _subscriptions.add(vmService.onStderrEvent.listen(handleStderrEvent));
  }

  /// Handles an incoming VM Service `Extension` event.
  void handleExtensionEvent(Event event) {
    final kind = event.extensionKind;
    final data = event.extensionData?.data;
    if (kind == null || data == null) return;

    if (kind == kestrelErrorEventKind) {
      final alert = RuntimeAlert.fromJson(Map<String, Object?>.from(data));
      _record(alert);
      return;
    }

    if (kind == 'Flutter.Error') {
      final alert = parseFlutterErrorPayload(Map<String, Object?>.from(data));
      if (alert != null) {
        _record(alert);
      }
    }
  }

  /// Handles an incoming VM Service `Stderr` event.
  void handleStderrEvent(Event event) {
    final encoded = event.bytes;
    if (encoded == null || encoded.isEmpty) return;
    final text = utf8
        .decode(base64Decode(encoded), allowMalformed: true)
        .trim();
    if (text.isEmpty) return;
    if (text.contains('RenderFlex overflowed') ||
        text.contains('Unhandled Exception') ||
        text.contains('EXCEPTION CAUGHT BY')) {
      _record(
        RuntimeAlert(
          severity: AlertSeverity.error,
          type: classifyMessage(text),
          message: text.split('\n').first,
          source: parseFirstAppSource(text),
          stackTrace: text.length > 1200 ? text.substring(0, 1200) : text,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  /// Returns and clears all alerts captured since the last drain.
  List<RuntimeAlert> drain() {
    if (_buffer.isEmpty) return const <RuntimeAlert>[];
    final drained = List<RuntimeAlert>.unmodifiable(_buffer);
    _buffer.clear();
    return drained;
  }

  /// Cancels all active stream subscriptions.
  Future<void> stop() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
  }

  /// Converts a `Flutter.Error` structured diagnostics map into a [RuntimeAlert].
  static RuntimeAlert? parseFlutterErrorPayload(Map<String, Object?> data) {
    final description = data['description'] as String?;
    final summary = _extractSummary(data) ?? description;
    if (summary == null || summary.trim().isEmpty) return null;

    final rawDump = jsonEncode(data);
    return RuntimeAlert(
      severity: AlertSeverity.error,
      type: classifyMessage(summary),
      message: summary.trim(),
      source: parseFirstAppSource(rawDump),
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Classifies a raw error string into a [RuntimeAlertType].
  static RuntimeAlertType classifyMessage(String message) {
    if (message.contains('RenderFlex overflowed')) {
      return RuntimeAlertType.renderFlexOverflow;
    }
    if (message.contains('setState() called after dispose()')) {
      return RuntimeAlertType.lifecycleError;
    }
    if (message.contains('Unhandled Exception')) {
      return RuntimeAlertType.uncaughtAsyncError;
    }
    return RuntimeAlertType.flutterError;
  }

  /// Extracts the first non-framework Dart source location from [text].
  static SourceLocation? parseFirstAppSource(String text) {
    final pattern = RegExp(
      r'(package:[^\s\)"\\]+\.dart|lib/[^\s\)"\\]+\.dart):(\d+)(?::(\d+))?',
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

  void _record(RuntimeAlert alert) {
    // Avoid recording identical duplicate alerts within the same step window
    // (e.g., when both kestrel.error and Flutter.Error fire for one overflow).
    final duplicate = _buffer.any(
      (RuntimeAlert existing) =>
          (existing.type == alert.type && existing.message == alert.message) ||
          (existing.type == RuntimeAlertType.renderFlexOverflow &&
              alert.message.contains('thrown during layout')),
    );
    if (!duplicate) {
      _buffer.add(alert);
      _logger.warning('[${alert.type.name}] ${alert.message}');
    }
  }

  Future<void> _tryStreamListen(VmService vmService, String streamId) async {
    try {
      await vmService.streamListen(streamId);
    } on RPCError catch (error) {
      // Stream already subscribed (code 103) is safe to ignore.
      if (error.code != 103) rethrow;
    }
  }

  static String? _extractSummary(Map<String, Object?> data) {
    final properties = data['properties'];
    if (properties is List<Object?>) {
      for (final prop in properties) {
        if (prop is Map<Object?, Object?>) {
          final desc = prop['description'] as String?;
          if (desc != null && desc.trim().isNotEmpty) {
            return desc;
          }
        }
      }
    }
    return null;
  }
}
