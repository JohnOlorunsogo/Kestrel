import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:kestrel/kestrel.dart';
import 'package:logging/logging.dart';

Future<void> main(List<String> arguments) async {
  Logger.root.level = Level.OFF;
  Logger.root.onRecord.listen((LogRecord record) {
    stderr.writeln(
      '[${record.level.name}] ${record.loggerName}: ${record.message}',
    );
  });

  final runner = buildKestrelRunner();
  try {
    final code = await runner.run(arguments) ?? 0;
    exitCode = code;
  } on UsageException catch (error) {
    stderr.writeln(error);
    exitCode = 64;
  } on Object catch (error, stack) {
    stderr.writeln('Kestrel error: $error');
    if (arguments.contains('--verbose') || arguments.contains('-v')) {
      stderr.writeln(stack);
    }
    exitCode = 2;
  }
}
