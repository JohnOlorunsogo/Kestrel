import 'dart:convert';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:path/path.dart' as p;
import 'package:process/process.dart';

import '../llm/llm_client.dart';

/// Auto-detected device target when `-d` / `--platform` are omitted.
final class DetectedDevice {
  /// Creates a [DetectedDevice].
  const DetectedDevice({
    required this.id,
    required this.platform,
    required this.label,
  });

  /// Flutter device identifier (iOS Simulator UDID or adb serial).
  final String id;

  /// Platform (`ios` or `android`).
  final String platform;

  /// Human-readable device description.
  final String label;
}

/// Infers sensible defaults for app directory, device/platform, and LLM model.
final class EnvironmentResolver {
  /// Creates an [EnvironmentResolver].
  const EnvironmentResolver({
    this.fileSystem = const LocalFileSystem(),
    this.processManager = const LocalProcessManager(),
  });

  /// File system used to inspect `pubspec.yaml`.
  final FileSystem fileSystem;

  /// Process manager used to query booted simulators / connected emulators.
  final ProcessManager processManager;

  /// Infers the Flutter app directory.
  ///
  /// Uses [explicit] if provided; otherwise checks if [workingDir] (defaulting
  /// to `Directory.current.path`) is a Flutter project containing a
  /// `pubspec.yaml` with a `flutter:` dependency.
  String? inferAppDir({String? explicit, String? workingDir}) {
    if (explicit != null && explicit.trim().isNotEmpty) {
      return explicit.trim();
    }
    final dirPath = workingDir ?? fileSystem.currentDirectory.path;
    final pubspec = fileSystem.file(p.join(dirPath, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return null;

    final content = pubspec.readAsStringSync();
    final isFlutterProject = RegExp(
      r'^\s*flutter:\s*$',
      multiLine: true,
    ).hasMatch(content);
    return isFlutterProject ? dirPath : null;
  }

  /// Detects a booted iOS Simulator or connected Android emulator/device.
  Future<DetectedDevice?> inferDevice({
    String? explicitDevice,
    String? explicitPlatform,
  }) async {
    if (explicitDevice != null && explicitDevice.isNotEmpty) {
      final platform =
          explicitPlatform ??
          (explicitDevice.startsWith('emulator-') ? 'android' : 'ios');
      return DetectedDevice(
        id: explicitDevice,
        platform: platform,
        label: explicitDevice,
      );
    }

    if (explicitPlatform != 'android') {
      final ios = await _detectBootedIosSimulator();
      if (ios != null) return ios;
    }

    if (explicitPlatform != 'ios') {
      final android = await _detectAndroidDevice();
      if (android != null) return android;
    }

    return null;
  }

  /// Selects a usable model ID when [explicitModel] is omitted.
  ///
  /// Queries [llmClient.listModels] and prefers the first non-embedding model
  /// (ignoring `embedding` / `embed` / `nomic` models). Falls back to
  /// [fallbackModel] if the endpoint cannot be queried.
  Future<({String model, bool inferred})> inferModel({
    required LlmClient llmClient,
    String? explicitModel,
    String fallbackModel = 'gemma-4',
  }) async {
    if (explicitModel != null && explicitModel.trim().isNotEmpty) {
      return (model: explicitModel.trim(), inferred: false);
    }

    try {
      final models = await llmClient.listModels();
      final usable = models
          .where((String id) => !_looksLikeEmbeddingModel(id))
          .toList(growable: false);
      if (usable.isNotEmpty) {
        return (model: usable.first, inferred: true);
      }
    } on Object {
      // Fall back to default model if /models is unreachable or unsupported.
    }
    return (model: fallbackModel, inferred: false);
  }

  Future<DetectedDevice?> _detectBootedIosSimulator() async {
    try {
      final result = await processManager.run(<String>[
        'xcrun',
        'simctl',
        'list',
        'devices',
        'booted',
        '-j',
      ]);
      if (result.exitCode != 0) return null;
      final decoded = jsonDecode('${result.stdout}') as Map<String, Object?>;
      final devicesByRuntime =
          decoded['devices'] as Map<String, Object?>? ??
          const <String, Object?>{};
      for (final entry in devicesByRuntime.values) {
        if (entry is! List<Object?>) continue;
        for (final raw in entry) {
          if (raw is! Map<String, Object?>) continue;
          if (raw['state'] == 'Booted') {
            final udid = raw['udid'] as String?;
            final name = raw['name'] as String? ?? 'iOS Simulator';
            if (udid != null && udid.isNotEmpty) {
              return DetectedDevice(
                id: udid,
                platform: 'ios',
                label: '$name ($udid)',
              );
            }
          }
        }
      }
    } on Object {
      return null;
    }
    return null;
  }

  Future<DetectedDevice?> _detectAndroidDevice() async {
    try {
      final result = await processManager.run(<String>['adb', 'devices']);
      if (result.exitCode != 0) return null;
      final lines = '${result.stdout}'.split('\n').skip(1);
      for (final line in lines) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length >= 2 && parts[1] == 'device') {
          final serial = parts.first;
          return DetectedDevice(
            id: serial,
            platform: 'android',
            label: 'Android ($serial)',
          );
        }
      }
    } on Object {
      return null;
    }
    return null;
  }

  static bool _looksLikeEmbeddingModel(String id) {
    final lower = id.toLowerCase();
    return lower.contains('embed') ||
        lower.contains('rerank') ||
        lower.contains('whisper') ||
        lower.contains('tts');
  }
}
