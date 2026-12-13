import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Dispatches synthetic pointer events through Flutter's [GestureBinding].
final class GestureInjector {
  int _nextPointer = 10000;

  int _allocatePointer() => _nextPointer++;

  Duration _now() => SchedulerBinding.instance.currentSystemFrameTimeStamp;

  /// Dispatches a synthetic tap at logical [position].
  Future<void> tap(Offset position, {int viewId = 0}) async {
    final pointer = _allocatePointer();
    final binding = GestureBinding.instance;
    final start = _now();

    binding.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: position,
        timeStamp: start,
        viewId: viewId,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    binding.handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: position,
        timeStamp: start + const Duration(milliseconds: 40),
        viewId: viewId,
      ),
    );
  }

  /// Dispatches a synthetic scroll drag starting at [origin].
  Future<void> scroll({
    required Offset origin,
    required ScrollDirection direction,
    double distance = 300.0,
    int steps = 10,
    int viewId = 0,
  }) async {
    final pointer = _allocatePointer();
    final binding = GestureBinding.instance;
    final start = _now();
    // Finger drags opposite to the direction of revealed content.
    final totalDelta = switch (direction) {
      ScrollDirection.down => Offset(0, -distance),
      ScrollDirection.up => Offset(0, distance),
      ScrollDirection.right => Offset(-distance, 0),
      ScrollDirection.left => Offset(distance, 0),
    };
    final stepDelta = totalDelta / steps.toDouble();

    binding.handlePointerEvent(
      PointerDownEvent(
        pointer: pointer,
        position: origin,
        timeStamp: start,
        viewId: viewId,
      ),
    );

    var current = origin;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      current += stepDelta;
      binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          position: current,
          delta: stepDelta,
          timeStamp: start + Duration(milliseconds: 16 * i),
          viewId: viewId,
        ),
      );
    }

    await Future<void>.delayed(const Duration(milliseconds: 16));
    binding.handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        position: current,
        timeStamp: start + Duration(milliseconds: 16 * (steps + 1)),
        viewId: viewId,
      ),
    );
  }
}
