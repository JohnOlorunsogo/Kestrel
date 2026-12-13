import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Computes a deterministic structural fingerprint for a [UiSnapshot].
///
/// Used by `DeadControlDetector` to detect actions that yield zero UI change.
abstract final class ScreenFingerprint {
  /// Returns a canonical fingerprint string for [snapshot].
  static String compute(UiSnapshot snapshot) {
    final buffer = StringBuffer()
      ..write('route=')
      ..write(snapshot.route ?? '')
      ..write(';elements=');

    for (final e in snapshot.elements) {
      buffer
        ..write(e.kind.name)
        ..write(':')
        ..write(e.label ?? '')
        ..write(':')
        ..write(e.value ?? '')
        ..write(':')
        ..write(e.enabled ? '1' : '0')
        ..write(':')
        ..write(e.checked?.toString() ?? '')
        ..write('|');
    }

    buffer.write(';text=');
    for (final t in snapshot.visibleText) {
      buffer
        ..write(t)
        ..write('|');
    }
    return _fnv1a64(buffer.toString());
  }

  static String _fnv1a64(String input) {
    var hash = 0xcbf29ce484222325;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
