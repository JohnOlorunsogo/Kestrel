import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:process/process.dart';

/// Platform-specific OS operations (screenshots and video evidence).
///
/// Touch/text input lives separately in `InputDriver` so in-app injection
/// works identically across iOS and Android.
abstract interface class DeviceDriver {
  /// Short platform identifier (`ios` or `android`).
  String get platform;

  /// Captures a real OS PNG screenshot of the device viewport.
  Future<Uint8List> takeScreenshot();
}

/// iOS Simulator driver backed by `xcrun simctl`.
final class IosSimulatorDriver implements DeviceDriver {
  /// Creates an [IosSimulatorDriver] targeting [deviceId] (defaults to `booted`).
  const IosSimulatorDriver({
    this.deviceId = 'booted',
    this.processManager = const LocalProcessManager(),
  });

  /// Simulator UDID or `'booted'`.
  final String deviceId;

  /// Process manager for invoking `xcrun`.
  final ProcessManager processManager;

  @override
  String get platform => 'ios';

  @override
  Future<Uint8List> takeScreenshot() async {
    final tempDir = await Directory.systemTemp.createTemp('kestrel_shot_');
    final outPath = p.join(tempDir.path, 'screen.png');
    try {
      final result = await processManager.run(<String>[
        'xcrun',
        'simctl',
        'io',
        deviceId,
        'screenshot',
        '--type=png',
        outPath,
      ]);
      if (result.exitCode != 0) {
        throw ProcessException(
          'xcrun',
          <String>['simctl', 'io', deviceId, 'screenshot'],
          '${result.stderr}',
          result.exitCode,
        );
      }
      return await File(outPath).readAsBytes();
    } finally {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    }
  }
}

/// Android Emulator / device driver backed by `adb`.
final class AndroidEmulatorDriver implements DeviceDriver {
  /// Creates an [AndroidEmulatorDriver].
  const AndroidEmulatorDriver({
    this.serial,
    this.processManager = const LocalProcessManager(),
  });

  /// Optional adb device serial (`-s <serial>`).
  final String? serial;

  /// Process manager for invoking `adb`.
  final ProcessManager processManager;

  @override
  String get platform => 'android';

  @override
  Future<Uint8List> takeScreenshot() async {
    final args = <String>[
      'adb',
      if (serial != null) ...<String>['-s', serial!],
      'exec-out',
      'screencap',
      '-p',
    ];
    final process = await processManager.start(args);
    final bytes = BytesBuilder(copy: false);
    await process.stdout.forEach(bytes.add);
    final exitCode = await process.exitCode;
    if (exitCode != 0) {
      throw ProcessException(
        'adb',
        args.sublist(1),
        'screencap failed',
        exitCode,
      );
    }
    return bytes.takeBytes();
  }
}
