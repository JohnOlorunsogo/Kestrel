import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:process/process.dart';

/// Parsed debug connection details from `flutter run --machine`.
final class LaunchedApp {
  /// Creates a [LaunchedApp].
  const LaunchedApp({
    required this.vmServiceUri,
    required this.process,
    this.appId,
    this.deviceId,
  });

  /// WebSocket URI of the Dart VM Service (`ws://127.0.0.1:<port>/.../ws`).
  final Uri vmServiceUri;

  /// Running `flutter run` subprocess.
  final Process process;

  /// Flutter daemon application ID, if reported.
  final String? appId;

  /// Flutter device ID, if reported.
  final String? deviceId;

  /// Detaches `flutter run` cleanly while leaving the app open on the device.
  Future<void> detach() async {
    try {
      if (appId != null) {
        process.stdin.writeln(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'id': 1,
              'method': 'app.detach',
              'params': <String, Object?>{'appId': appId},
            },
          ]),
        );
        await process.stdin.flush();
      }
    } on Object {
      // Ignore stdin write failures during detach.
    }
    await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        process.kill(ProcessSignal.sigterm);
        return -1;
      },
    );
  }

  /// Gracefully terminates the launched `flutter run` process and closes the app.
  Future<void> stop() async {
    try {
      if (appId != null) {
        process.stdin.writeln(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'id': 1,
              'method': 'app.stop',
              'params': <String, Object?>{'appId': appId},
            },
          ]),
        );
        await process.stdin.flush();
      }
    } on Object {
      // Ignore stdin write failures during teardown.
    }
    process.kill(ProcessSignal.sigterm);
    await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
  }
}

/// Parses a single stdout line from `flutter run --machine`.
final class FlutterMachineEvent {
  /// Creates a [FlutterMachineEvent].
  const FlutterMachineEvent({required this.event, required this.params});

  /// Event name (e.g., `app.debugPort`, `app.started`, `app.start`).
  final String event;

  /// Event parameters map.
  final Map<String, Object?> params;

  /// Attempts to parse a JSON-array line emitted by `flutter run --machine`.
  static FlutterMachineEvent? tryParse(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('[{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List<Object?> && decoded.isNotEmpty) {
        final first = decoded.first;
        if (first is Map<String, Object?>) {
          final event = first['event'];
          final params = first['params'];
          if (event is String && params is Map<String, Object?>) {
            return FlutterMachineEvent(event: event, params: params);
          }
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

/// Launches a Flutter app via `flutter run --machine` and waits for its VM URI.
final class FlutterRunLauncher {
  /// Creates a [FlutterRunLauncher].
  FlutterRunLauncher({
    this.processManager = const LocalProcessManager(),
    Logger? logger,
  }) : _logger = logger ?? Logger('kestrel.launcher');

  final ProcessManager processManager;
  final Logger _logger;

  /// Spawns `flutter run --machine` in [appDir] and resolves when ready.
  Future<LaunchedApp> launch({
    required String appDir,
    String? deviceId,
    String? flavor,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final args = <String>[
      'run',
      '--machine',
      '--no-pub',
      if (deviceId != null) ...<String>['-d', deviceId],
      if (flavor != null) ...<String>['--flavor', flavor],
    ];

    _logger.info('Launching flutter ${args.join(' ')} in $appDir');
    final process = await processManager.start(
      <String>['flutter', ...args],
      workingDirectory: appDir,
      environment: <String, String>{
        ...Platform.environment,
        'NO_PROXY': '127.0.0.1,localhost',
      },
    );

    final completer = Completer<LaunchedApp>();
    Uri? wsUri;
    String? appId;
    String? resolvedDeviceId = deviceId;
    final stderrBuffer = StringBuffer();

    final stdoutSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((String line) {
          final evt = FlutterMachineEvent.tryParse(line);
          if (evt == null) {
            _logger.fine('flutter stdout: $line');
            return;
          }
          if (evt.event == 'app.start') {
            appId = evt.params['appId'] as String?;
            resolvedDeviceId =
                evt.params['deviceId'] as String? ?? resolvedDeviceId;
          } else if (evt.event == 'app.debugPort') {
            final rawUri = evt.params['wsUri'] as String?;
            if (rawUri != null) {
              wsUri = Uri.parse(rawUri);
              _logger.info('VM Service URI ready: $wsUri');
            }
          } else if (evt.event == 'app.started' && wsUri != null) {
            if (!completer.isCompleted) {
              completer.complete(
                LaunchedApp(
                  vmServiceUri: wsUri!,
                  process: process,
                  appId: appId,
                  deviceId: resolvedDeviceId,
                ),
              );
            }
          } else if (evt.event == 'app.stop') {
            if (!completer.isCompleted) {
              completer.completeError(
                StateError('Flutter app stopped before startup completed.'),
              );
            }
          }
        });

    final stderrSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((String line) {
          stderrBuffer.writeln(line);
          _logger.warning('flutter stderr: $line');
        });

    unawaited(
      process.exitCode.then((int code) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError(
              'flutter run exited with code $code before app started.\n'
              '$stderrBuffer',
            ),
          );
        }
      }),
    );

    try {
      return await completer.future.timeout(timeout);
    } on Object {
      process.kill(ProcessSignal.sigterm);
      await stdoutSub.cancel();
      await stderrSub.cancel();
      rethrow;
    }
  }
}
