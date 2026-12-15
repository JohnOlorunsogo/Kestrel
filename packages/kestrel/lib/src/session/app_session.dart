import 'dart:async';
import 'dart:convert';

import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:logging/logging.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

import 'flutter_run_launcher.dart';

/// Active connection to a running Flutter app's Dart VM Service and probe.
final class AppSession {
  /// Creates an [AppSession].
  AppSession({
    required this.vmService,
    required this.isolateId,
    required this.vmServiceUri,
    this.launchedApp,
    Logger? logger,
  }) : _logger = logger ?? Logger('kestrel.session');

  /// Underlying Dart VM Service client.
  final VmService vmService;

  /// Main Flutter isolate ID.
  final String isolateId;

  /// Connected WebSocket URI.
  final Uri vmServiceUri;

  /// Optional subprocess handle if Kestrel launched the app itself.
  final LaunchedApp? launchedApp;

  final Logger _logger;

  /// Attaches to [vmServiceUri], enables structured errors, and verifies probe.
  static Future<AppSession> attach(
    Uri vmServiceUri, {
    LaunchedApp? launchedApp,
    Logger? logger,
  }) async {
    final log = logger ?? Logger('kestrel.session');
    final wsUri = _normalizeWsUri(vmServiceUri);
    log.info('Connecting to Dart VM Service at $wsUri');
    final service = await vmServiceConnectUri(wsUri.toString());

    final isolateId = await _waitForMainIsolate(service);
    final session = AppSession(
      vmService: service,
      isolateId: isolateId,
      vmServiceUri: wsUri,
      launchedApp: launchedApp,
      logger: log,
    );

    await session._enableStructuredErrors();
    await session.verifyProbe();
    return session;
  }

  /// Verifies that `kestrel_probe` is installed and compatible.
  Future<Map<String, Object?>> verifyProbe() async {
    try {
      final response = await callExtension(KestrelExtensions.version);
      final version = (response['protocolVersion'] as num?)?.toInt();
      if (version != kestrelProtocolVersion) {
        throw StateError(
          'Probe protocol mismatch: expected $kestrelProtocolVersion, '
          'got $version.',
        );
      }
      return response;
    } on RPCError catch (error) {
      throw StateError(
        'kestrel_probe is not installed in the running Flutter app '
        '(${error.message}). Add `KestrelProbe.install();` in main().',
      );
    }
  }

  /// Calls a VM service extension on the main isolate and returns its JSON map.
  Future<Map<String, Object?>> callExtension(
    String method, {
    Map<String, String>? args,
  }) async {
    final response = await vmService.callServiceExtension(
      method,
      isolateId: isolateId,
      args: args,
    );
    return Map<String, Object?>.from(
      response.json ?? const <String, Object?>{},
    );
  }

  /// Disposes the VM Service connection and detaches (or stops) the app.
  ///
  /// By default (`stopApp: false`), detaches `flutter run` so the app stays
  /// open on the simulator/emulator.
  Future<void> close({bool stopApp = false}) async {
    try {
      await vmService.dispose();
    } on Object catch (error) {
      _logger.fine('Ignoring VM service dispose error: $error');
    }
    if (launchedApp != null) {
      if (stopApp) {
        await launchedApp!.stop();
      } else {
        await launchedApp!.detach();
      }
    }
  }

  Future<void> _enableStructuredErrors() async {
    try {
      await vmService.callServiceExtension(
        'ext.flutter.inspector.structuredErrors',
        isolateId: isolateId,
        args: const <String, String>{'enabled': 'true'},
      );
    } on Object catch (error) {
      _logger.warning('Could not enable structuredErrors: $error');
    }
  }

  static Future<String> _waitForMainIsolate(VmService service) async {
    for (var attempt = 0; attempt < 25; attempt++) {
      final vm = await service.getVM();
      final isolates = vm.isolates ?? const <IsolateRef>[];
      if (isolates.isNotEmpty) {
        final mainIsolate = isolates.firstWhere(
          (IsolateRef iso) => iso.name == 'main',
          orElse: () => isolates.first,
        );
        if (mainIsolate.id != null) {
          return mainIsolate.id!;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    throw StateError('Timed out waiting for main Dart isolate.');
  }

  static Uri _normalizeWsUri(Uri uri) {
    if (uri.scheme == 'http') {
      final path = uri.path.endsWith('/ws')
          ? uri.path
          : (uri.path.endsWith('/') ? '${uri.path}ws' : '${uri.path}/ws');
      return uri.replace(scheme: 'ws', path: path);
    }
    return uri;
  }

  /// Decodes a JSON response string if an extension wraps it in `result`.
  static Map<String, Object?> unwrapJson(Map<String, Object?> raw) {
    final nested = raw['result'];
    if (nested is String) {
      return jsonDecode(nested) as Map<String, Object?>;
    }
    return raw;
  }
}
