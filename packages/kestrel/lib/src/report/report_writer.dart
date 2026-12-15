import 'dart:convert';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:path/path.dart' as p;

import '../orchestrator/verify_loop.dart';

/// Writes per-step artifacts, `report.json`, and `repro-prompt.md` to disk.
final class ReportWriter {
  /// Creates a [ReportWriter].
  const ReportWriter({this.fileSystem = const LocalFileSystem()});

  /// File system abstraction for testability.
  final FileSystem fileSystem;

  /// Creates and returns a timestamped run directory under [baseDir].
  Directory createRunDirectory(String baseDir) {
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final dir = fileSystem.directory(p.join(baseDir, stamp));
    dir.createSync(recursive: true);
    fileSystem.directory(p.join(dir.path, 'steps')).createSync(recursive: true);
    return dir;
  }

  /// Persists raw + SoM screenshots and observation JSON for one step.
  Future<void> writeStep(Directory runDir, StepRecord record) async {
    final prefix = record.observation.step.toString().padLeft(2, '0');
    final stepsDir = p.join(runDir.path, 'steps');

    await fileSystem
        .file(p.join(stepsDir, '$prefix-raw.png'))
        .writeAsBytes(record.observation.rawScreenshot);
    await fileSystem
        .file(p.join(stepsDir, '$prefix-som.png'))
        .writeAsBytes(record.observation.somScreenshot);
    await fileSystem
        .file(p.join(stepsDir, '$prefix-observation.json'))
        .writeAsString(
          const JsonEncoder.withIndent('  ').convert(<String, Object?>{
            'observation': record.observation.toVlmPayload(),
            'decision': record.decision.toJson(),
          }),
        );
  }

  /// Writes `report.json` and `repro-prompt.md` for the completed [report].
  Future<({File reportJson, File reproPrompt})> writeFinal(
    Directory runDir,
    RunReport report,
  ) async {
    final reportFile = fileSystem.file(p.join(runDir.path, 'report.json'));
    await reportFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report.toJson()),
    );

    final reproFile = fileSystem.file(p.join(runDir.path, 'repro-prompt.md'));
    await reproFile.writeAsString(formatReproPrompt(report, runDir.path));

    return (reportJson: reportFile, reproPrompt: reproFile);
  }

  /// Formats a Markdown bug-reproduction prompt ready to hand to a coding agent.
  String formatReproPrompt(RunReport report, String runDirPath) {
    final buffer = StringBuffer()
      ..writeln('# Kestrel QA Bug Report')
      ..writeln()
      ..writeln('- **Goal:** ${report.goal}')
      ..writeln('- **Mode:** `${report.mode.name}`')
      ..writeln(
        '- **Verdict:** `${report.verdict.name.toUpperCase()}` (${report.verdictReason})',
      )
      ..writeln('- **Summary:** ${report.summary}')
      ..writeln(
        '- **Steps:** ${report.steps.length} · '
        '**Tokens:** ${report.totalTokens} · '
        '**Duration:** ${(report.elapsedMs / 1000).toStringAsFixed(1)}s',
      )
      ..writeln('- **Artifacts:** `$runDirPath`')
      ..writeln();

    if (report.findings.isEmpty) {
      buffer.writeln('No defects were detected during this run.');
    } else {
      buffer
        ..writeln('## Findings (${report.findings.length})')
        ..writeln();
      for (var i = 0; i < report.findings.length; i++) {
        final f = report.findings[i];
        buffer
          ..writeln(
            '### ${i + 1}. [${f.severity.name.toUpperCase()}] ${f.title}',
          )
          ..writeln(
            '- **Category:** `${f.category}` · '
            '**Origin:** `${f.origin.name}` · '
            '**Step:** ${f.step}',
          );
        if (f.source != null) {
          buffer.writeln('- **Source:** `${f.source!.formatted}`');
        }
        if (f.elementId != null) {
          buffer.writeln('- **Element ID:** `#${f.elementId}`');
        }
        final stepPrefix = f.step.toString().padLeft(2, '0');
        buffer
          ..writeln('- **Screenshot:** `$runDirPath/steps/$stepPrefix-som.png`')
          ..writeln('- **Evidence:**')
          ..writeln('```text')
          ..writeln(f.evidence.trim())
          ..writeln('```')
          ..writeln();
      }
    }

    buffer
      ..writeln('## Reproduction Trace')
      ..writeln();
    for (final s in report.steps) {
      buffer.writeln(
        '${s.observation.step}. `${s.decision.action.toJson()}` '
        '— ${s.decision.thought}',
      );
    }

    return buffer.toString();
  }
}
