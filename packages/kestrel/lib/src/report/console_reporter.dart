import 'dart:io';

import 'package:kestrel_protocol/kestrel_protocol.dart';

import '../orchestrator/verify_loop.dart';

/// Structured, human-readable terminal progress logger for Kestrel runs.
final class ConsoleReporter {
  /// Creates a [ConsoleReporter].
  ConsoleReporter({StringSink? out, bool? ansi, this.verbose = false})
    : _out = out ?? stdout,
      _ansi =
          ansi ??
          (stdout.supportsAnsiEscapes &&
              !Platform.environment.containsKey('NO_COLOR'));

  final StringSink _out;
  final bool _ansi;

  /// Whether to print full untruncated thoughts and extra diagnostic details.
  final bool verbose;

  static const String _rule =
      '────────────────────────────────────────────────────────────';

  /// Prints the run configuration header.
  void header({
    required String goal,
    required String mode,
    required int maxSteps,
    required String targetSummary,
    required String deviceSummary,
    required String llmSummary,
  }) {
    _out
      ..writeln('')
      ..writeln(_bold('Kestrel QA Verification'))
      ..writeln(_dim(_rule))
      ..writeln('  ${_dim('Goal  :')} $goal')
      ..writeln('  ${_dim('Mode  :')} $mode (max $maxSteps steps)')
      ..writeln('  ${_dim('Target:')} $targetSummary')
      ..writeln('  ${_dim('Device:')} $deviceSummary')
      ..writeln('  ${_dim('LLM   :')} $llmSummary')
      ..writeln('');
  }

  /// Prints a numbered phase heading (e.g. `[1/3] Launching & attaching...`).
  void phase(int index, int total, String title) {
    _out.writeln(_bold('[$index/$total] $title'));
  }

  /// Prints an indented success line under the current phase.
  void ok(String message) {
    _out.writeln('  ${_green('✓')} $message');
  }

  /// Prints an indented informational line under the current phase.
  void info(String message) {
    _out.writeln('  ${_dim('•')} $message');
  }

  /// Prints a transient-error retry notice so recovery is visible live.
  void retry(String message) {
    _out.writeln('  ${_yellow('↻')} ${_yellow(message)}');
  }

  /// Prints a structured per-step trace line after each VLM turn.
  void step(StepRecord record, {required int maxSteps}) {
    final obs = record.observation;
    final stepNum = obs.step.toString().padLeft(2, '0');
    final route = obs.snapshot.route ?? '(unknown)';
    final elements = obs.snapshot.elements.length;
    final settleTag = obs.settled ? 'settled' : 'timeout';
    final changeTag = obs.step == 1
        ? ''
        : (record.fingerprintChanged ? '' : ' · ${_yellow('no change')}');

    _out.writeln(
      '  ${_cyan('Step $stepNum/$maxSteps')}  '
      '${_dim('route=')}$route  '
      '${_dim('elements=')}$elements  '
      '${_dim(settleTag)}$changeTag',
    );

    for (final alert in obs.runtimeAlerts) {
      final src = alert.source == null ? '' : ' @ ${alert.source!.formatted}';
      _out.writeln(
        '    ${_red('!')} ${_red('[RUNTIME]')} [${alert.type.name}] '
        '${_compact(alert.message, maxChars: 110)}$src',
      );
    }

    for (final finding in record.decision.findings) {
      _out.writeln(
        '    ${_yellow('!')} ${_yellow('[VLM ${finding.severity.name.toUpperCase()}]')} '
        '${_compact(finding.title, maxChars: 110)}',
      );
    }

    final actionLabel = _formatAction(
      record.decision.action,
      obs.snapshot.elements,
    );
    final sec = (record.latencyMs / 1000).toStringAsFixed(1);
    final tok = _formatInt(record.tokensUsed);
    _out.writeln(
      '    ${_bold('->')} $actionLabel  ${_dim('[${sec}s · $tok tok]')}',
    );

    final thought = record.decision.thought.trim();
    if (thought.isNotEmpty) {
      final display = verbose ? thought : _compact(thought, maxChars: 120);
      _out.writeln('       ${_dim('"$display"')}');
    }
  }

  /// Prints the final verification summary and artifact paths.
  void summary({
    required RunReport report,
    required String reportJsonPath,
    required String reproPromptPath,
    required bool appLeftOpen,
  }) {
    final verdictBadge = switch (report.verdict) {
      RunVerdict.pass => _green('PASS'),
      RunVerdict.fail => _red('FAIL'),
      RunVerdict.blocked => _yellow('BLOCKED'),
    };
    final duration = (report.elapsedMs / 1000).toStringAsFixed(1);
    final blocking = report.findings.where(isBlockingFinding).length;
    final notes = report.findings.length - blocking;

    _out
      ..writeln('')
      ..writeln(_bold('[3/3] Summary'))
      ..writeln(_dim(_rule))
      ..writeln(
        '  ${_dim('Verdict :')} $verdictBadge '
        '${_dim('(${report.verdictReason})')}',
      )
      ..writeln(
        '  ${_dim('Metrics :')} ${report.steps.length} steps · '
        '${_formatInt(report.totalTokens)} tok · ${duration}s',
      )
      ..writeln(
        '  ${_dim('Findings:')} $blocking blocking'
        '${notes > 0 ? ', $notes non-blocking note${notes == 1 ? '' : 's'}' : ''}',
      )
      ..writeln(
        '  ${_dim('App     :')} '
        '${appLeftOpen ? 'left open (pass --close-app to stop on exit)' : 'stopped'}',
      )
      ..writeln('  ${_dim('Report  :')} $reportJsonPath')
      ..writeln('  ${_dim('Repro   :')} $reproPromptPath');

    if (report.findings.isNotEmpty) {
      _out.writeln('');
      for (final f in report.findings) {
        final sev = f.severity.name.toUpperCase();
        final coloredSev = isBlockingFinding(f)
            ? _red('[$sev]')
            : _yellow('[$sev]');
        final src = f.source == null ? '' : ' @ ${f.source!.formatted}';
        _out.writeln('  $coloredSev (${f.origin.name}) ${f.title}$src');
      }
    }
    _out.writeln('');
  }

  String _formatAction(AgentAction action, List<UiElement> elements) {
    String labelFor(int id) {
      for (final e in elements) {
        if (e.id == id) {
          final text = e.label ?? e.hint ?? e.widgetType;
          return '#$id "${_compact(text, maxChars: 28)}"';
        }
      }
      return '#$id';
    }

    return switch (action) {
      TapAction(:final elementId) => 'tap(${labelFor(elementId)})',
      EnterTextAction(:final elementId, :final text) =>
        'enterText(${labelFor(elementId)}, "${_compact(text, maxChars: 28)}")',
      ScrollAction(:final direction, :final elementId) =>
        elementId == null
            ? 'scroll(${direction.name})'
            : 'scroll(${direction.name}, ${labelFor(elementId)})',
      BackAction() => 'back()',
      WaitAction(:final durationMs) => 'wait(${durationMs}ms)',
      DoneAction(:final verdict) => 'done(${verdict.name})',
    };
  }

  static String _compact(String input, {required int maxChars}) {
    final singleLine = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (singleLine.length <= maxChars) return singleLine;
    return '${singleLine.substring(0, maxChars - 1)}…';
  }

  static String _formatInt(int value) {
    final digits = value.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final remaining = digits.length - i;
      if (i > 0 && remaining % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  String _bold(String s) => _ansi ? '\x1B[1m$s\x1B[0m' : s;
  String _dim(String s) => _ansi ? '\x1B[2m$s\x1B[0m' : s;
  String _red(String s) => _ansi ? '\x1B[31m$s\x1B[0m' : s;
  String _green(String s) => _ansi ? '\x1B[32m$s\x1B[0m' : s;
  String _yellow(String s) => _ansi ? '\x1B[33m$s\x1B[0m' : s;
  String _cyan(String s) => _ansi ? '\x1B[36m$s\x1B[0m' : s;
}
