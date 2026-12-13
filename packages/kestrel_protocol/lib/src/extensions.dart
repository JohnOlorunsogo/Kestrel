/// Current Kestrel probe-to-CLI protocol version.
const int kestrelProtocolVersion = 1;

/// Event kind posted over `dart:developer.postEvent` for captured errors.
const String kestrelErrorEventKind = 'kestrel.error';

/// Dart VM service extension names shared by `kestrel_probe` and `kestrel`.
abstract final class KestrelExtensions {
  /// Common prefix for all Kestrel service extensions.
  static const String prefix = 'ext.kestrel';

  /// Returns protocol version and probe capabilities.
  static const String version = '$prefix.version';

  /// Captures the current interactive element snapshot and visible text.
  static const String snapshot = '$prefix.snapshot';

  /// Dispatches a synthetic tap on an element or logical coordinates.
  static const String tap = '$prefix.tap';

  /// Enters text into a target editable text element.
  static const String enterText = '$prefix.enterText';

  /// Scrolls a target scrollable element or the viewport.
  static const String scroll = '$prefix.scroll';

  /// Triggers a system or navigator back action.
  static const String back = '$prefix.back';

  /// Waits until the Flutter scheduler has been idle for a quiet window.
  static const String waitForIdle = '$prefix.waitForIdle';
}
