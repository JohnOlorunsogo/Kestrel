import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/rendering.dart' hide ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

import 'element_collector.dart';
import 'element_registry.dart';
import 'gesture_injector.dart';
import 'idle_detector.dart';
import 'route_observer.dart';
import 'text_injector.dart';

/// Handles all `ext.kestrel.*` Dart VM service extension calls.
final class ProbeExtensions {
  /// Creates a [ProbeExtensions] controller.
  ProbeExtensions({
    required this.collector,
    required this.registry,
    required this.gestures,
    required this.textInjector,
    required this.idleDetector,
    required this.routeObserver,
  });

  final ElementCollector collector;
  final ElementRegistry registry;
  final GestureInjector gestures;
  final TextInjector textInjector;
  final IdleDetector idleDetector;
  final KestrelRouteObserver routeObserver;

  bool _registered = false;

  /// Registers all Kestrel VM service extensions once.
  void register() {
    if (_registered) return;
    _registered = true;

    _register(KestrelExtensions.version, _handleVersion);
    _register(KestrelExtensions.snapshot, _handleSnapshot);
    _register(KestrelExtensions.tap, _handleTap);
    _register(KestrelExtensions.enterText, _handleEnterText);
    _register(KestrelExtensions.scroll, _handleScroll);
    _register(KestrelExtensions.back, _handleBack);
    _register(KestrelExtensions.waitForIdle, _handleWaitForIdle);
  }

  /// Captures a live [UiSnapshot] directly (useful in widget tests).
  UiSnapshot captureSnapshot() {
    final collected = collector.collect();
    final snapshotId = registry.record(collected.tracked);
    return UiSnapshot(
      snapshotId: snapshotId,
      route: routeObserver.currentRoute,
      viewport: collected.viewport,
      elements: collected.tracked
          .map((TrackedElement item) => item.model)
          .toList(growable: false),
      visibleText: collected.visibleText,
    );
  }

  /// Executes a tap by element ID (useful in widget tests).
  Future<void> tapElement(int elementId, {int? snapshotId}) async {
    final tracked = registry.resolve(elementId, snapshotId: snapshotId);
    final bounds = tracked.model.bounds;
    await gestures.tap(Offset(bounds.centerX, bounds.centerY));
  }

  /// Executes text entry by element ID (useful in widget tests).
  Future<void> enterTextForElement(
    int elementId,
    String text, {
    int? snapshotId,
  }) async {
    final tracked = registry.resolve(elementId, snapshotId: snapshotId);
    await textInjector.enterText(tracked, text);
  }

  /// Executes a scroll gesture (useful in widget tests).
  Future<void> scrollView({
    required ScrollDirection direction,
    int? elementId,
    int? snapshotId,
    double distance = 300.0,
  }) async {
    final Offset origin;
    if (elementId != null) {
      final tracked = registry.resolve(elementId, snapshotId: snapshotId);
      origin = Offset(
        tracked.model.bounds.centerX,
        tracked.model.bounds.centerY,
      );
    } else {
      final view = RendererBinding.instance.renderViews.first;
      origin = Offset(view.size.width / 2, view.size.height / 2);
    }
    await gestures.scroll(
      origin: origin,
      direction: direction,
      distance: distance,
    );
  }

  /// Triggers a back navigation pop.
  Future<bool> navigateBack() async {
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) {
      NavigatorState? navigator;
      void visit(Element element) {
        if (element is StatefulElement && element.state is NavigatorState) {
          navigator = element.state as NavigatorState;
        }
        element.visitChildren(visit);
      }

      visit(root);
      if (navigator != null && await navigator!.maybePop()) {
        return true;
      }
    }
    await SystemNavigator.pop();
    return false;
  }

  void _register(
    String name,
    Future<Map<String, Object?>> Function(Map<String, String> params) handler,
  ) {
    developer.registerExtension(name, (
      String method,
      Map<String, String> parameters,
    ) async {
      try {
        final payload = await handler(parameters);
        return developer.ServiceExtensionResponse.result(jsonEncode(payload));
      } on Object catch (error, stack) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          jsonEncode(<String, Object?>{
            'error': error.toString(),
            'stack': stack.toString(),
          }),
        );
      }
    });
  }

  Future<Map<String, Object?>> _handleVersion(
    Map<String, String> params,
  ) async => <String, Object?>{
    'protocolVersion': kestrelProtocolVersion,
    'capabilities': <String>[
      'snapshot',
      'tap',
      'enterText',
      'scroll',
      'back',
      'waitForIdle',
      'errorTap',
    ],
  };

  Future<Map<String, Object?>> _handleSnapshot(
    Map<String, String> params,
  ) async => captureSnapshot().toJson();

  Future<Map<String, Object?>> _handleTap(Map<String, String> params) async {
    final elementId = int.tryParse(params['elementId'] ?? '');
    final snapshotId = int.tryParse(params['snapshotId'] ?? '');
    if (elementId != null) {
      await tapElement(elementId, snapshotId: snapshotId);
      return <String, Object?>{'ok': true, 'elementId': elementId};
    }
    final x = double.parse(params['x']!);
    final y = double.parse(params['y']!);
    await gestures.tap(Offset(x, y));
    return <String, Object?>{'ok': true, 'x': x, 'y': y};
  }

  Future<Map<String, Object?>> _handleEnterText(
    Map<String, String> params,
  ) async {
    final elementId = int.parse(params['elementId']!);
    final snapshotId = int.tryParse(params['snapshotId'] ?? '');
    final text = params['text'] ?? '';
    await enterTextForElement(elementId, text, snapshotId: snapshotId);
    return <String, Object?>{'ok': true, 'elementId': elementId};
  }

  Future<Map<String, Object?>> _handleScroll(Map<String, String> params) async {
    final direction = ScrollDirection.fromName(params['direction']);
    final elementId = int.tryParse(params['elementId'] ?? '');
    final snapshotId = int.tryParse(params['snapshotId'] ?? '');
    final distance = double.tryParse(params['distance'] ?? '') ?? 300.0;
    await scrollView(
      direction: direction,
      elementId: elementId,
      snapshotId: snapshotId,
      distance: distance,
    );
    return <String, Object?>{'ok': true, 'direction': direction.name};
  }

  Future<Map<String, Object?>> _handleBack(Map<String, String> params) async {
    final popped = await navigateBack();
    return <String, Object?>{'ok': true, 'popped': popped};
  }

  Future<Map<String, Object?>> _handleWaitForIdle(
    Map<String, String> params,
  ) async {
    final quietMs = int.tryParse(params['quietMs'] ?? '') ?? 250;
    final timeoutMs = int.tryParse(params['timeoutMs'] ?? '') ?? 4000;
    final result = await idleDetector.waitForIdle(
      quietMs: quietMs,
      timeoutMs: timeoutMs,
    );
    return result.toJson();
  }
}
