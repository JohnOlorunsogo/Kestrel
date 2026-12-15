/// Kestrel: Independent adversarial QA agent for Flutter applications.
library;

export 'src/brain/action_parser.dart';
export 'src/brain/prompt_builder.dart';
export 'src/brain/qa_brain.dart';
export 'src/cli/commands.dart';
export 'src/config/environment_resolver.dart';
export 'src/config/kestrel_config.dart';
export 'src/device/device_driver.dart';
export 'src/input/input_driver.dart';
export 'src/llm/llm_client.dart';
export 'src/orchestrator/dead_control_detector.dart';
export 'src/orchestrator/verify_loop.dart';
export 'src/perception/perceiver.dart';
export 'src/perception/screen_fingerprint.dart';
export 'src/perception/som_annotator.dart';
export 'src/report/console_reporter.dart';
export 'src/report/report_writer.dart';
export 'src/runtime/runtime_monitor.dart';
export 'src/session/app_session.dart';
export 'src/session/flutter_run_launcher.dart';
