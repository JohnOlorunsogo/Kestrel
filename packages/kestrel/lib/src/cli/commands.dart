import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:file/local.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:process/process.dart';

import '../brain/prompt_builder.dart';
import '../brain/qa_brain.dart';
import '../config/kestrel_config.dart';
import '../device/device_driver.dart';
import '../input/input_driver.dart';
import '../llm/llm_client.dart';
import '../orchestrator/verify_loop.dart';
import '../perception/perceiver.dart';
import '../report/report_writer.dart';
import '../runtime/runtime_monitor.dart';
import '../session/app_session.dart';
import '../session/flutter_run_launcher.dart';

/// Builds the top-level `kestrel` [CommandRunner].
CommandRunner<int> buildKestrelRunner() {
  final runner = CommandRunner<int>(
    'kestrel',
    'Independent adversarial QA agent for Flutter applications.',
  );
  runner.argParser.addOption(
    'config',
    defaultsTo: 'kestrel.yaml',
    help: 'Path to kestrel.yaml configuration file.',
  );
  runner
    ..addCommand(DoctorCommand())
    ..addCommand(SnapshotCommand())
    ..addCommand(VerifyCommand());
  return runner;
}

KestrelConfig _loadConfig(Command<int> command) {
  final configPath =
      command.globalResults?['config'] as String? ?? 'kestrel.yaml';
  const fs = LocalFileSystem();
  return KestrelConfig.fromFile(fs.file(configPath));
}

Future<({AppSession session, DeviceDriver device})> _openTarget({
  required KestrelConfig config,
  String? appDir,
  String? deviceId,
  String? vmServiceUriRaw,
  String? platformOverride,
}) async {
  final effectiveAppDir = appDir ?? config.app.dir;
  final effectiveDevice = deviceId ?? config.app.device;

  AppSession session;
  String? resolvedDeviceId = effectiveDevice;

  if (vmServiceUriRaw != null && vmServiceUriRaw.isNotEmpty) {
    session = await AppSession.attach(Uri.parse(vmServiceUriRaw));
  } else if (effectiveAppDir != null && effectiveAppDir.isNotEmpty) {
    final launcher = FlutterRunLauncher();
    final launched = await launcher.launch(
      appDir: effectiveAppDir,
      deviceId: effectiveDevice,
      flavor: config.app.flavor,
    );
    resolvedDeviceId = launched.deviceId ?? resolvedDeviceId;
    session = await AppSession.attach(
      launched.vmServiceUri,
      launchedApp: launched,
    );
  } else {
    throw UsageException(
      'Specify either --app <dir> or --vm-service-uri <ws://...>.',
      '',
    );
  }

  final device = _resolveDeviceDriver(
    platformOverride: platformOverride,
    deviceId: resolvedDeviceId,
  );
  return (session: session, device: device);
}

DeviceDriver _resolveDeviceDriver({
  String? platformOverride,
  String? deviceId,
}) {
  if (platformOverride == 'android' ||
      (deviceId != null && deviceId.startsWith('emulator-'))) {
    return AndroidEmulatorDriver(serial: deviceId);
  }
  return IosSimulatorDriver(deviceId: deviceId ?? 'booted');
}

/// Checks local toolchain, simulators/emulators, and LLM endpoint readiness.
final class DoctorCommand extends Command<int> {
  /// Creates a [DoctorCommand].
  DoctorCommand() {
    argParser.addOption(
      'llm-url',
      help: 'Override OpenAI-compatible base URL.',
    );
  }

  @override
  String get name => 'doctor';

  @override
  String get description =>
      'Check Flutter, iOS/Android tools, and OpenAI-compatible LLM connectivity.';

  @override
  Future<int> run() async {
    const pm = LocalProcessManager();
    final config = _loadConfig(this);
    final baseUrl = argResults?['llm-url'] as String? ?? config.llm.baseUrl;
    var ok = true;

    ok &= await _checkBinary(pm, 'flutter', <String>['--version']);
    ok &= await _checkBinary(pm, 'xcrun', <String>[
      'simctl',
      'list',
      'devices',
      'booted',
    ]);
    await _checkBinary(pm, 'adb', <String>['devices'], required: false);

    try {
      final llm = OpenAiCompatibleClient(
        config: config.llm.copyWith(baseUrl: baseUrl, timeoutSeconds: 8),
      );
      final models = await llm.listModels();
      stdout.writeln(
        '[OK] LLM endpoint $baseUrl reachable '
        '(${models.isEmpty ? "no models loaded" : models.join(", ")})',
      );
    } on Object catch (error) {
      stderr.writeln('[WARN] LLM endpoint $baseUrl not reachable: $error');
    }

    return ok ? 0 : 2;
  }

  Future<bool> _checkBinary(
    ProcessManager pm,
    String binary,
    List<String> args, {
    bool required = true,
  }) async {
    try {
      final result = await pm.run(<String>[binary, ...args]);
      if (result.exitCode == 0) {
        final firstLine = '${result.stdout}'.trim().split('\n').first;
        stdout.writeln('[OK] $binary: $firstLine');
        return true;
      }
      final tag = required ? 'FAIL' : 'WARN';
      stderr.writeln('[$tag] $binary exited ${result.exitCode}');
      return !required;
    } on Object catch (error) {
      final tag = required ? 'FAIL' : 'WARN';
      stderr.writeln('[$tag] $binary not available: $error');
      return !required;
    }
  }
}

/// Captures a single raw screenshot, SoM annotated PNG, and snapshot JSON.
final class SnapshotCommand extends Command<int> {
  /// Creates a [SnapshotCommand].
  SnapshotCommand() {
    argParser
      ..addOption('app', help: 'Path to Flutter app directory to launch.')
      ..addOption('device', abbr: 'd', help: 'Target Flutter device ID.')
      ..addOption(
        'vm-service-uri',
        help: 'Attach to an existing VM Service URI.',
      )
      ..addOption('platform', allowed: <String>['ios', 'android'])
      ..addOption(
        'out',
        defaultsTo: '.kestrel/snapshot',
        help: 'Output directory for raw.png, som.png, and snapshot.json.',
      );
  }

  @override
  String get name => 'snapshot';

  @override
  String get description =>
      'Capture a single screenshot, Set-of-Mark overlay, and UI snapshot JSON.';

  @override
  Future<int> run() async {
    final config = _loadConfig(this);
    final outDir = Directory(argResults!['out'] as String)
      ..createSync(recursive: true);

    final target = await _openTarget(
      config: config,
      appDir: argResults!['app'] as String?,
      deviceId: argResults!['device'] as String?,
      vmServiceUriRaw: argResults!['vm-service-uri'] as String?,
      platformOverride: argResults!['platform'] as String?,
    );

    final monitor = RuntimeMonitor();
    try {
      await monitor.start(target.session.vmService);
      final perceiver = Perceiver(
        inputDriver: ProbeInputDriver(target.session),
        deviceDriver: target.device,
        runtimeMonitor: monitor,
      );
      final obs = await perceiver.observe(1);

      await File(p.join(outDir.path, 'raw.png'))
          .writeAsBytes(obs.rawScreenshot);
      await File(p.join(outDir.path, 'som.png'))
          .writeAsBytes(obs.somScreenshot);
      await File(p.join(outDir.path, 'snapshot.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert(obs.toVlmPayload()),
      );

      stdout.writeln(
        'Captured ${obs.snapshot.elements.length} elements '
        '(${obs.runtimeAlerts.length} runtime alerts) -> ${outDir.path}',
      );
      return 0;
    } finally {
      await monitor.stop();
      await target.session.close();
    }
  }
}

/// Runs the bounded adversarial or smoke verification loop against an app.
final class VerifyCommand extends Command<int> {
  /// Creates a [VerifyCommand].
  VerifyCommand() {
    argParser
      ..addOption('goal', mandatory: true, help: 'User flow goal to verify.')
      ..addOption('spec', help: 'Optional Markdown specification file.')
      ..addOption(
        'mode',
        allowed: <String>['smoke', 'adversarial'],
        defaultsTo: 'smoke',
      )
      ..addOption('app', help: 'Path to Flutter app directory to launch.')
      ..addOption('device', abbr: 'd', help: 'Target Flutter device ID.')
      ..addOption(
        'vm-service-uri',
        help: 'Attach to an existing VM Service URI.',
      )
      ..addOption('platform', allowed: <String>['ios', 'android'])
      ..addOption('llm-url', help: 'Override OpenAI-compatible base URL.')
      ..addOption('model', help: 'Override model identifier (e.g., gemma-4).')
      ..addOption('max-steps', help: 'Maximum agent steps.')
      ..addOption(
        'out',
        defaultsTo: '.kestrel/runs',
        help: 'Base output directory for run artifacts.',
      );
  }

  @override
  String get name => 'verify';

  @override
  String get description =>
      'Run Kestrel QA verification loop and write report.json + repro-prompt.md.';

  @override
  Future<int> run() async {
    final config = _loadConfig(this);
    final goal = argResults!['goal'] as String;
    final mode = QaMode.fromName(argResults!['mode'] as String?);
    final specPath = argResults!['spec'] as String?;
    final specText = specPath != null && File(specPath).existsSync()
        ? File(specPath).readAsStringSync()
        : null;

    final maxSteps =
        int.tryParse(argResults!['max-steps'] as String? ?? '') ??
        config.budget.maxSteps;
    final llmConfig = config.llm.copyWith(
      baseUrl: argResults!['llm-url'] as String?,
      model: argResults!['model'] as String?,
    );

    final target = await _openTarget(
      config: config,
      appDir: argResults!['app'] as String?,
      deviceId: argResults!['device'] as String?,
      vmServiceUriRaw: argResults!['vm-service-uri'] as String?,
      platformOverride: argResults!['platform'] as String?,
    );

    final monitor = RuntimeMonitor();
    const writer = ReportWriter();
    final runDir = writer.createRunDirectory(argResults!['out'] as String);

    try {
      await monitor.start(target.session.vmService);
      final inputDriver = ProbeInputDriver(target.session);
      final perceiver = Perceiver(
        inputDriver: inputDriver,
        deviceDriver: target.device,
        runtimeMonitor: monitor,
      );
      final brain = QaBrain(
        llmClient: OpenAiCompatibleClient(config: llmConfig),
        promptBuilder: PromptBuilder(mode: mode),
      );
      final loop = VerifyLoop(
        perceiver: perceiver,
        brain: brain,
        inputDriver: inputDriver,
        budget: config.budget.copyWith(maxSteps: maxSteps),
      );

      final report = await loop.run(
        goal: goal,
        specText: specText,
        onStep: (StepRecord record) => writer.writeStep(runDir, record),
      );

      final files = await writer.writeFinal(runDir, report);
      stdout
        ..writeln('')
        ..writeln('=== Kestrel Summary ===')
        ..writeln(
          'Verdict : ${report.verdict.name.toUpperCase()} (${report.stopReason})',
        )
        ..writeln('Findings: ${report.findings.length}')
        ..writeln(
          'Steps   : ${report.steps.length} · Tokens: ${report.totalTokens}',
        )
        ..writeln('Report  : ${files.reportJson.path}')
        ..writeln('Repro   : ${files.reproPrompt.path}');

      for (final f in report.findings) {
        stdout.writeln(
          '  - [${f.severity.name.toUpperCase()}] (${f.origin.name}) ${f.title}'
          '${f.source != null ? ' @ ${f.source!.formatted}' : ''}',
        );
      }

      return report.verdict == RunVerdict.pass ? 0 : 1;
    } finally {
      await monitor.stop();
      await target.session.close();
    }
  }
}
