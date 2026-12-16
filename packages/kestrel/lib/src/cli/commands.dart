import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:file/local.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:process/process.dart';

import '../brain/prompt_builder.dart';
import '../brain/qa_brain.dart';
import '../config/environment_resolver.dart';
import '../config/kestrel_config.dart';
import '../device/device_driver.dart';
import '../input/input_driver.dart';
import '../llm/llm_client.dart';
import '../orchestrator/verify_loop.dart';
import '../perception/perceiver.dart';
import '../report/console_reporter.dart';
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
  runner.argParser
    ..addOption(
      'config',
      defaultsTo: 'kestrel.yaml',
      help: 'Path to kestrel.yaml configuration file.',
    )
    ..addFlag(
      'verbose',
      abbr: 'v',
      negatable: false,
      help: 'Show full VLM thoughts and internal debug logs.',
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

bool _isVerbose(Command<int> command) =>
    command.globalResults?['verbose'] as bool? ?? false;

void _configureLogging({required bool verbose}) {
  Logger.root.level = verbose ? Level.INFO : Level.OFF;
}

Future<
  ({
    AppSession session,
    DeviceDriver device,
    String targetSummary,
    String deviceSummary,
  })
>
_openTarget({
  required KestrelConfig config,
  required ConsoleReporter console,
  String? appDir,
  String? deviceId,
  String? vmServiceUriRaw,
  String? platformOverride,
}) async {
  const resolver = EnvironmentResolver();

  final detectedDevice = await resolver.inferDevice(
    explicitDevice: deviceId ?? config.app.device,
    explicitPlatform: platformOverride,
  );
  final resolvedDeviceId = detectedDevice?.id ?? deviceId ?? config.app.device;
  final resolvedPlatform =
      platformOverride ?? detectedDevice?.platform ?? 'ios';
  final deviceInferred =
      deviceId == null && config.app.device == null && detectedDevice != null;
  final deviceSummary = detectedDevice != null
      ? '${detectedDevice.label} ($resolvedPlatform${deviceInferred ? ', inferred' : ''})'
      : '$resolvedPlatform (default)';

  final device = resolvedPlatform == 'android'
      ? AndroidEmulatorDriver(serial: resolvedDeviceId)
      : IosSimulatorDriver(deviceId: resolvedDeviceId ?? 'booted');

  if (vmServiceUriRaw != null && vmServiceUriRaw.isNotEmpty) {
    console.info('Attaching to $vmServiceUriRaw...');
    final session = await AppSession.attach(Uri.parse(vmServiceUriRaw));
    console.ok(
      'Connected to VM Service (kestrel_probe v$kestrelProtocolVersion)',
    );
    return (
      session: session,
      device: device,
      targetSummary: 'attached ($vmServiceUriRaw)',
      deviceSummary: deviceSummary,
    );
  }

  final explicitApp = appDir ?? config.app.dir;
  final resolvedAppDir = resolver.inferAppDir(explicit: explicitApp);
  if (resolvedAppDir == null) {
    throw UsageException(
      'Could not infer a Flutter app in the current directory. '
          'Run inside a Flutter project, pass --app <dir>, or pass --vm-service-uri <ws://...>.',
      '',
    );
  }

  final appInferred = explicitApp == null;
  final displayApp = resolvedAppDir == Directory.current.path
      ? '.'
      : resolvedAppDir;
  console.info('Launching Flutter app "$displayApp" on $deviceSummary...');

  final launcher = FlutterRunLauncher();
  final launched = await launcher.launch(
    appDir: resolvedAppDir,
    deviceId: resolvedDeviceId,
    flavor: config.app.flavor,
  );
  console.ok('App launched (${launched.vmServiceUri})');

  final session = await AppSession.attach(
    launched.vmServiceUri,
    launchedApp: launched,
  );
  console.ok('Attached to VM Service (kestrel_probe v$kestrelProtocolVersion)');

  return (
    session: session,
    device: device,
    targetSummary: '$displayApp${appInferred ? ' (inferred)' : ''}',
    deviceSummary: deviceSummary,
  );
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
    _configureLogging(verbose: _isVerbose(this));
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
      ..addOption(
        'app',
        help: 'Path to Flutter app directory (inferred from CWD if omitted).',
      )
      ..addOption('device', abbr: 'd', help: 'Target Flutter device ID.')
      ..addOption(
        'vm-service-uri',
        help: 'Attach to an existing VM Service URI.',
      )
      ..addOption('platform', allowed: <String>['ios', 'android'])
      ..addFlag(
        'close-app',
        negatable: false,
        help: 'Stop the launched app after capturing (default leaves it open).',
      )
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
    final verbose = _isVerbose(this);
    _configureLogging(verbose: verbose);
    final console = ConsoleReporter(verbose: verbose);
    final config = _loadConfig(this);
    final closeApp = argResults!['close-app'] as bool;
    final outDir = Directory(argResults!['out'] as String)
      ..createSync(recursive: true);

    console.phase(1, 2, 'Launching & attaching...');
    final target = await _openTarget(
      config: config,
      console: console,
      appDir: argResults!['app'] as String?,
      deviceId: argResults!['device'] as String?,
      vmServiceUriRaw: argResults!['vm-service-uri'] as String?,
      platformOverride: argResults!['platform'] as String?,
    );

    final monitor = RuntimeMonitor();
    try {
      await monitor.start(target.session.vmService);
      console.phase(2, 2, 'Capturing snapshot...');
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

      console.ok(
        'Captured ${obs.snapshot.elements.length} elements '
        '(${obs.runtimeAlerts.length} runtime alerts) -> ${outDir.path}',
      );
      return 0;
    } finally {
      await monitor.stop();
      await target.session.close(stopApp: closeApp);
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
      ..addOption(
        'app',
        help: 'Path to Flutter app directory (inferred from CWD if omitted).',
      )
      ..addOption('device', abbr: 'd', help: 'Target Flutter device ID.')
      ..addOption(
        'vm-service-uri',
        help: 'Attach to an existing VM Service URI.',
      )
      ..addOption('platform', allowed: <String>['ios', 'android'])
      ..addOption('llm-url', help: 'Override OpenAI-compatible base URL.')
      ..addOption(
        'model',
        help: 'Override model ID (auto-detected from /models if omitted).',
      )
      ..addOption('max-steps', help: 'Maximum agent steps.')
      ..addOption(
        'max-retries',
        help:
            'Maximum consecutive retries on transient LLM/device/probe errors.',
      )
      ..addFlag(
        'close-app',
        negatable: false,
        help: 'Stop the launched app when finished (default leaves it open).',
      )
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
    final verbose = _isVerbose(this);
    _configureLogging(verbose: verbose);
    final console = ConsoleReporter(verbose: verbose);
    final config = _loadConfig(this);
    const resolver = EnvironmentResolver();

    final goal = argResults!['goal'] as String;
    final mode = QaMode.fromName(argResults!['mode'] as String?);
    final closeApp = argResults!['close-app'] as bool;
    final specPath = argResults!['spec'] as String?;
    final specText = specPath != null && File(specPath).existsSync()
        ? File(specPath).readAsStringSync()
        : null;

    final maxSteps =
        int.tryParse(argResults!['max-steps'] as String? ?? '') ??
        config.budget.maxSteps;
    final maxRetries =
        int.tryParse(argResults!['max-retries'] as String? ?? '') ??
        config.retry.maxRetries;
    final retryConfig = config.retry.copyWith(maxRetries: maxRetries);

    final baseLlmConfig = config.llm.copyWith(
      baseUrl: argResults!['llm-url'] as String?,
    );
    final explicitModel =
        argResults!['model'] as String? ??
        (config.llm.modelExplicit ? config.llm.model : null);

    final probeClient = OpenAiCompatibleClient(
      config: baseLlmConfig.copyWith(timeoutSeconds: 8),
    );
    final modelResolution = await resolver.inferModel(
      llmClient: probeClient,
      explicitModel: explicitModel,
      fallbackModel: baseLlmConfig.model,
    );
    final llmConfig = baseLlmConfig.copyWith(model: modelResolution.model);
    final llmSummary =
        '${llmConfig.model} @ ${llmConfig.baseUrl}'
        '${modelResolution.inferred ? ' (inferred)' : ''}';

    console.phase(1, 3, 'Launching & attaching...');
    final target = await _openTarget(
      config: config,
      console: console,
      appDir: argResults!['app'] as String?,
      deviceId: argResults!['device'] as String?,
      vmServiceUriRaw: argResults!['vm-service-uri'] as String?,
      platformOverride: argResults!['platform'] as String?,
    );

    console.header(
      goal: goal,
      mode: mode.name,
      maxSteps: maxSteps,
      targetSummary: target.targetSummary,
      deviceSummary: target.deviceSummary,
      llmSummary: llmSummary,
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
        llmClient: OpenAiCompatibleClient(
          config: llmConfig,
          retry: retryConfig,
          onRetry: (int attempt, int max, Object error, Duration delay) {
            final sec = (delay.inMilliseconds / 1000).toStringAsFixed(1);
            console.retry(
              'LLM request failed ($error) — retrying $attempt/$max in ${sec}s...',
            );
          },
        ),
        promptBuilder: PromptBuilder(mode: mode),
      );
      final loop = VerifyLoop(
        perceiver: perceiver,
        brain: brain,
        inputDriver: inputDriver,
        budget: config.budget.copyWith(maxSteps: maxSteps),
        retry: retryConfig,
      );

      console.phase(2, 3, 'Running verification loop...');
      final report = await loop.run(
        goal: goal,
        specText: specText,
        onStep: (StepRecord record) async {
          console.step(record, maxSteps: maxSteps);
          await writer.writeStep(runDir, record);
        },
        onRetry:
            (
              int step,
              String phase,
              int attempt,
              int max,
              Object error,
              Duration delay,
            ) {
              final sec = (delay.inMilliseconds / 1000).toStringAsFixed(1);
              console.retry(
                'Step $step ($phase) error ($error) — retrying $attempt/$max in ${sec}s...',
              );
            },
      );

      final files = await writer.writeFinal(runDir, report);
      console.summary(
        report: report,
        reportJsonPath: files.reportJson.path,
        reproPromptPath: files.reproPrompt.path,
        appLeftOpen: !closeApp,
      );

      if (report.stopReason == 'unrecoverable_error') return 2;
      return report.verdict == RunVerdict.pass ? 0 : 1;
    } finally {
      await monitor.stop();
      await target.session.close(stopApp: closeApp);
    }
  }
}
