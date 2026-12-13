/// Lightweight debug/profile Flutter probe for Kestrel.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';

import 'src/element_collector.dart';
import 'src/element_registry.dart';
import 'src/error_tap.dart';
import 'src/extensions.dart';
import 'src/gesture_injector.dart';
import 'src/idle_detector.dart';
import 'src/route_observer.dart';
import 'src/text_injector.dart';

export 'src/route_observer.dart' show KestrelRouteObserver;

/// Configuration options for [KestrelProbe].
final class KestrelProbeConfig {
  /// Creates a [KestrelProbeConfig].
  const KestrelProbeConfig({this.captureErrors = true});

  /// Whether to hook `FlutterError.onError` and `PlatformDispatcher.onError`.
  final bool captureErrors;
}

/// Entry point for installing Kestrel's in-app probe.
///
/// Call [KestrelProbe.install] once after `WidgetsFlutterBinding.ensureInitialized()`.
/// In release builds (`kReleaseMode`), this is a complete no-op.
abstract final class KestrelProbe {
  static SemanticsHandle? _semanticsHandle;
  static ProbeExtensions? _extensions;
  static final ErrorTap _errorTap = ErrorTap();

  /// Optional [NavigatorObserver] to pass to `MaterialApp` or `GoRouter`
  /// so snapshots include the active route name.
  static final KestrelRouteObserver navigatorObserver = KestrelRouteObserver();

  /// Installs Kestrel's VM service extensions and error hooks.
  static void install({
    KestrelProbeConfig config = const KestrelProbeConfig(),
  }) {
    if (kReleaseMode) return;

    _semanticsHandle ??= SemanticsBinding.instance.ensureSemantics();

    final gestures = GestureInjector();
    _extensions ??= ProbeExtensions(
      collector: ElementCollector(),
      registry: ElementRegistry(),
      gestures: gestures,
      textInjector: TextInjector(gestures),
      idleDetector: IdleDetector(),
      routeObserver: navigatorObserver,
    );
    _extensions!.register();

    if (config.captureErrors) {
      _errorTap.install();
    }
  }

  /// Internal access to the registered extension controller for testing.
  @visibleForTesting
  static ProbeExtensions? get debugExtensions => _extensions;

  /// Disposes the retained semantics handle between widget tests.
  @visibleForTesting
  static void disposeForTesting() {
    _semanticsHandle?.dispose();
    _semanticsHandle = null;
  }
}
