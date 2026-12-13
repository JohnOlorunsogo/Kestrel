import 'package:kestrel/src/config/kestrel_config.dart';
import 'package:kestrel/src/runtime/runtime_monitor.dart';
import 'package:kestrel/src/session/flutter_run_launcher.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart';

void main() {
  group('KestrelConfig', () {
    test('defaults to LM Studio endpoint and Gemma 4', () {
      const config = KestrelConfig();
      expect(config.llm.baseUrl, 'http://localhost:1234/v1');
      expect(config.llm.model, 'gemma-4');
      expect(config.budget.maxSteps, 20);
      expect(config.budget.deadControlThreshold, 3);
    });

    test('parses YAML overrides and preRun hooks', () {
      final config = KestrelConfig.fromYamlString('''
llm:
  baseUrl: http://127.0.0.1:1234/v1
  model: qwen-3.6
  temperature: 0.1
budget:
  maxSteps: 12
app:
  dir: examples/buggy_shop
  device: CB6BAD25-6F37-4FF9-9EAA-15BF349ABBDC
hooks:
  preRun:
    - echo ready
''');
      expect(config.llm.model, 'qwen-3.6');
      expect(config.llm.temperature, 0.1);
      expect(config.budget.maxSteps, 12);
      expect(config.app.dir, 'examples/buggy_shop');
      expect(config.preRunHooks, <String>['echo ready']);
    });
  });

  group('FlutterMachineEvent', () {
    test('parses app.debugPort event line', () {
      const line =
          '[{"event":"app.debugPort","params":{"appId":"abc","wsUri":"ws://127.0.0.1:51234/xyz=/ws"}}]';
      final event = FlutterMachineEvent.tryParse(line);
      expect(event, isNotNull);
      expect(event!.event, 'app.debugPort');
      expect(event.params['wsUri'], 'ws://127.0.0.1:51234/xyz=/ws');
    });

    test('ignores non-JSON log lines', () {
      expect(
        FlutterMachineEvent.tryParse('Launching lib/main.dart...'),
        isNull,
      );
    });
  });

  group('RuntimeMonitor', () {
    test(
      'deduplicates identical alerts from kestrel.error and Flutter.Error',
      () {
        final monitor = RuntimeMonitor();
        monitor.handleExtensionEvent(
          Event(
            extensionKind: kestrelErrorEventKind,
            extensionData: ExtensionData.parse(<String, Object?>{
              'severity': 'error',
              'type': 'renderFlexOverflow',
              'message': 'A RenderFlex overflowed by 28 pixels on the right.',
              'source': <String, Object?>{
                'file': 'package:buggy_shop/screens/checkout_screen.dart',
                'line': 114,
              },
            }),
          ),
        );
        monitor.handleExtensionEvent(
          Event(
            extensionKind: 'Flutter.Error',
            extensionData: ExtensionData.parse(<String, Object?>{
              'description':
                  'A RenderFlex overflowed by 28 pixels on the right.',
            }),
          ),
        );

        final drained = monitor.drain();
        expect(drained, hasLength(1));
        expect(drained.first.type, RuntimeAlertType.renderFlexOverflow);
        expect(
          drained.first.source?.formatted,
          'package:buggy_shop/screens/checkout_screen.dart:114',
        );
        expect(monitor.drain(), isEmpty);
      },
    );
  });
}
