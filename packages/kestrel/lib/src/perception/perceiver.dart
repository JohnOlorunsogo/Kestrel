import 'dart:typed_data';

import 'package:kestrel_protocol/kestrel_protocol.dart';

import '../device/device_driver.dart';
import '../input/input_driver.dart';
import '../runtime/runtime_monitor.dart';
import 'screen_fingerprint.dart';
import 'som_annotator.dart';

/// Complete multimodal observation captured at the start of a loop step.
final class StepObservation {
  /// Creates a [StepObservation].
  const StepObservation({
    required this.step,
    required this.platform,
    required this.snapshot,
    required this.fingerprint,
    required this.rawScreenshot,
    required this.somScreenshot,
    required this.runtimeAlerts,
    required this.settled,
  });

  /// 1-based step index.
  final int step;

  /// Platform name (`ios` or `android`).
  final String platform;

  /// Live UI snapshot from the probe.
  final UiSnapshot snapshot;

  /// Deterministic structural screen fingerprint.
  final String fingerprint;

  /// Full-resolution OS screenshot PNG bytes.
  final Uint8List rawScreenshot;

  /// Set-of-Mark annotated, downscaled PNG bytes sent to the VLM.
  final Uint8List somScreenshot;

  /// Runtime alerts drained since the previous step.
  final List<RuntimeAlert> runtimeAlerts;

  /// Whether the Flutter scheduler settled before timeout.
  final bool settled;

  /// Serializes the compact text payload sent alongside [somScreenshot].
  Map<String, Object?> toVlmPayload() => <String, Object?>{
    'step': step,
    'snapshotId': snapshot.snapshotId,
    'platform': platform,
    if (snapshot.route != null) 'route': snapshot.route,
    'viewport': snapshot.viewport.toJson(),
    'settled': settled,
    'runtimeAlerts': runtimeAlerts.map((RuntimeAlert a) => a.toJson()).toList(),
    'elements': snapshot.elements.map((UiElement e) => e.toJson()).toList(),
    'visibleText': snapshot.visibleText,
  };
}

/// Coordinates idle settlement, snapshotting, screenshots, SoM, and alerts.
final class Perceiver {
  /// Creates a [Perceiver].
  const Perceiver({
    required this.inputDriver,
    required this.deviceDriver,
    required this.runtimeMonitor,
    this.annotator = const SomAnnotator(),
  });

  /// Probe or UI input driver.
  final InputDriver inputDriver;

  /// OS-level screenshot driver.
  final DeviceDriver deviceDriver;

  /// Live VM runtime alert monitor.
  final RuntimeMonitor runtimeMonitor;

  /// Set-of-Mark image annotator.
  final SomAnnotator annotator;

  /// Waits for UI settlement and captures a unified [StepObservation].
  Future<StepObservation> observe(int step) async {
    final settled = await inputDriver.waitForIdle();
    final snapshot = await inputDriver.snapshot();
    final rawPng = await deviceDriver.takeScreenshot();
    final somPng = annotator.annotate(rawPng, snapshot);
    final alerts = runtimeMonitor.drain();

    return StepObservation(
      step: step,
      platform: deviceDriver.platform,
      snapshot: snapshot,
      fingerprint: ScreenFingerprint.compute(snapshot),
      rawScreenshot: rawPng,
      somScreenshot: somPng,
      runtimeAlerts: alerts,
      settled: settled,
    );
  }
}
