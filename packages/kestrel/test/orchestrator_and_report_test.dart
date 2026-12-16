import 'dart:convert';
import 'dart:typed_data';

import 'package:file/memory.dart';
import 'package:image/image.dart' as img;
import 'package:kestrel/kestrel.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';
import 'package:vm_service/vm_service.dart' hide SourceLocation;

void main() {
  Uint8List makeBlankPng() {
    final blank = img.Image(width: 400, height: 800);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    return Uint8List.fromList(img.encodePng(blank));
  }

  group('DeadControlDetector', () {
    test(
      'flags dead control after threshold consecutive unchanged actions',
      () {
        final detector = DeadControlDetector(threshold: 3);
        const element = UiElement(
          id: 2,
          kind: ElementKind.button,
          widgetType: 'OutlinedButton',
          label: 'Apply promo',
          bounds: LogicalRect(left: 10, top: 10, width: 100, height: 48),
        );
        const tap = TapAction(elementId: 2);

        expect(
          detector
              .observe(step: 1, fingerprint: 'fp1', lastAction: null)
              .finding,
          isNull,
        );
        expect(
          detector
              .observe(
                step: 2,
                fingerprint: 'fp1',
                lastAction: tap,
                targetElement: element,
              )
              .finding,
          isNull,
        );
        expect(
          detector
              .observe(
                step: 3,
                fingerprint: 'fp1',
                lastAction: tap,
                targetElement: element,
              )
              .finding,
          isNull,
        );
        final triggered = detector.observe(
          step: 4,
          fingerprint: 'fp1',
          lastAction: tap,
          targetElement: element,
        );
        expect(triggered.finding, isNotNull);
        expect(triggered.finding!.origin, FindingOrigin.detector);
        expect(triggered.finding!.category, 'dead_control');
        expect(triggered.finding!.title, contains('Apply promo'));
      },
    );
  });

  group('VerifyLoop & ReportWriter', () {
    test(
      'records deterministic runtime alert and writes full report bundle',
      () async {
        final monitor = RuntimeMonitor();
        monitor.handleExtensionEvent(
          Event(
            extensionKind: kestrelErrorEventKind,
            extensionData: ExtensionData.parse(<String, Object?>{
              'severity': 'error',
              'type': 'renderFlexOverflow',
              'message': 'A RenderFlex overflowed by 42 pixels on the right.',
              'source': <String, Object?>{
                'file': 'package:buggy_shop/screens/checkout_screen.dart',
                'line': 114,
              },
            }),
          ),
        );

        final fakeInput = _FakeInputDriver(
          const UiSnapshot(
            snapshotId: 1,
            route: '/checkout',
            viewport: ViewportInfo(
              width: 400,
              height: 800,
              devicePixelRatio: 1,
            ),
            elements: <UiElement>[
              UiElement(
                id: 1,
                kind: ElementKind.button,
                widgetType: 'FilledButton',
                label: 'Pay',
                bounds: LogicalRect(left: 20, top: 700, width: 360, height: 48),
              ),
            ],
            visibleText: <String>['Checkout', 'Pay'],
          ),
        );

        final perceiver = Perceiver(
          inputDriver: fakeInput,
          deviceDriver: _FakeDeviceDriver(makeBlankPng()),
          runtimeMonitor: monitor,
        );

        final brain = QaBrain(
          llmClient: _FakeLlmClient(<String>[
            '{"thought":"Done.","findings":[],"action":{"type":"done","verdict":"pass","summary":"Flow ok"}}',
          ]),
          promptBuilder: const PromptBuilder(mode: QaMode.smoke),
        );

        final fs = MemoryFileSystem();
        final writer = ReportWriter(fileSystem: fs);
        final runDir = writer.createRunDirectory('/runs');

        final loop = VerifyLoop(
          perceiver: perceiver,
          brain: brain,
          inputDriver: fakeInput,
        );
        final report = await loop.run(
          goal: 'Complete checkout',
          onStep: (StepRecord r) => writer.writeStep(runDir, r),
        );

        // Authoritative runtime alert overrides VLM "pass" verdict.
        expect(report.verdict, RunVerdict.fail);
        expect(report.verdictReason, contains('downgraded from PASS'));
        expect(report.findings, hasLength(1));
        expect(report.findings.first.origin, FindingOrigin.detector);
        expect(report.findings.first.category, 'layout_overflow');

        final files = await writer.writeFinal(runDir, report);
        expect(files.reportJson.existsSync(), isTrue);
        expect(files.reproPrompt.existsSync(), isTrue);

        final decodedReport = jsonDecode(
          files.reportJson.readAsStringSync(),
        ) as Map<String, Object?>;
        expect(decodedReport['verdict'], 'fail');
        expect(
          files.reproPrompt.readAsStringSync(),
          contains('package:buggy_shop/screens/checkout_screen.dart:114'),
        );
        expect(fs.file('${runDir.path}/steps/01-som.png').existsSync(), isTrue);
      },
    );

    test(
      'keeps PASS verdict when only low/medium VLM notes are present',
      () async {
        final fakeInput = _FakeInputDriver(
          const UiSnapshot(
            snapshotId: 1,
            route: '/home',
            viewport: ViewportInfo(
              width: 400,
              height: 800,
              devicePixelRatio: 1,
            ),
            elements: <UiElement>[],
            visibleText: <String>['Welcome'],
          ),
        );

        final perceiver = Perceiver(
          inputDriver: fakeInput,
          deviceDriver: _FakeDeviceDriver(makeBlankPng()),
          runtimeMonitor: RuntimeMonitor(),
        );

        final brain = QaBrain(
          llmClient: _FakeLlmClient(<String>[
            '{"thought":"All good.","findings":[{"severity":"low","category":"polish","title":"Tight spacing","evidence":"Header looks slightly snug"}],"action":{"type":"done","verdict":"pass","summary":"Flow succeeded"}}',
          ]),
          promptBuilder: const PromptBuilder(mode: QaMode.smoke),
        );

        final loop = VerifyLoop(
          perceiver: perceiver,
          brain: brain,
          inputDriver: fakeInput,
        );
        final report = await loop.run(goal: 'Open home screen');

        expect(report.verdict, RunVerdict.pass);
        expect(report.verdictReason, contains('1 non-blocking note'));
        expect(report.findings, hasLength(1));
        expect(isBlockingFinding(report.findings.first), isFalse);
      },
    );

    test('recovers from transient device failure and completes goal', () async {
      final fakeInput = _FakeInputDriver(
        const UiSnapshot(
          snapshotId: 1,
          route: '/home',
          viewport: ViewportInfo(width: 400, height: 800, devicePixelRatio: 1),
          elements: <UiElement>[],
          visibleText: <String>['Home'],
        ),
      );

      final flakyDevice = _FlakyDeviceDriver(
        failuresBeforeSuccess: 2,
        png: makeBlankPng(),
      );
      final perceiver = Perceiver(
        inputDriver: fakeInput,
        deviceDriver: flakyDevice,
        runtimeMonitor: RuntimeMonitor(),
      );
      final brain = QaBrain(
        llmClient: _FakeLlmClient(<String>[
          '{"thought":"Done.","findings":[],"action":{"type":"done","verdict":"pass","summary":"OK"}}',
        ]),
        promptBuilder: const PromptBuilder(mode: QaMode.smoke),
      );

      var retries = 0;
      final loop = VerifyLoop(
        perceiver: perceiver,
        brain: brain,
        inputDriver: fakeInput,
        retry: const RetryConfig(maxRetries: 3, baseDelayMs: 1, maxDelayMs: 5),
      );
      final report = await loop.run(
        goal: 'Open home',
        onRetry: (_, _, _, _, _, _) => retries += 1,
      );

      expect(retries, 2);
      expect(report.verdict, RunVerdict.pass);
      expect(report.stopReason, 'done');
    });

    test(
      'aborts gracefully with blocked verdict after exhausting retries',
      () async {
        final fakeInput = _FakeInputDriver(
          const UiSnapshot(
            snapshotId: 1,
            route: '/home',
            viewport: ViewportInfo(
              width: 400,
              height: 800,
              devicePixelRatio: 1,
            ),
            elements: <UiElement>[],
            visibleText: <String>['Home'],
          ),
        );

        final deadDevice = _FlakyDeviceDriver(
          failuresBeforeSuccess: 99,
          png: makeBlankPng(),
        );
        final perceiver = Perceiver(
          inputDriver: fakeInput,
          deviceDriver: deadDevice,
          runtimeMonitor: RuntimeMonitor(),
        );
        final brain = QaBrain(
          llmClient: _FakeLlmClient(const <String>[]),
          promptBuilder: const PromptBuilder(mode: QaMode.smoke),
        );

        final loop = VerifyLoop(
          perceiver: perceiver,
          brain: brain,
          inputDriver: fakeInput,
          retry: const RetryConfig(
            maxRetries: 2,
            baseDelayMs: 1,
            maxDelayMs: 5,
          ),
        );
        final report = await loop.run(goal: 'Open home');

        expect(report.verdict, RunVerdict.blocked);
        expect(report.stopReason, 'unrecoverable_error');
        expect(report.verdictReason, contains('after 2 retries'));
      },
    );
  });
}

final class _FlakyDeviceDriver implements DeviceDriver {
  _FlakyDeviceDriver({required this.failuresBeforeSuccess, required this.png});

  final int failuresBeforeSuccess;
  final Uint8List png;
  int _attempts = 0;

  @override
  String get platform => 'ios';

  @override
  Future<Uint8List> takeScreenshot() async {
    _attempts += 1;
    if (_attempts <= failuresBeforeSuccess) {
      throw StateError('Simulator screenshot timed out (#$_attempts)');
    }
    return png;
  }
}

final class _FakeInputDriver implements InputDriver {
  _FakeInputDriver(this._snapshot);

  final UiSnapshot _snapshot;

  @override
  Future<bool> waitForIdle({int quietMs = 250, int timeoutMs = 4000}) async =>
      true;

  @override
  Future<UiSnapshot> snapshot() async => _snapshot;

  @override
  Future<void> execute(AgentAction action, {required int snapshotId}) async {}
}

final class _FakeDeviceDriver implements DeviceDriver {
  _FakeDeviceDriver(this._png);

  final Uint8List _png;

  @override
  String get platform => 'ios';

  @override
  Future<Uint8List> takeScreenshot() async => _png;
}

final class _FakeLlmClient implements LlmClient {
  _FakeLlmClient(this._responses);

  final List<String> _responses;
  var _index = 0;

  @override
  Future<LlmResponse> complete({
    required String systemPrompt,
    required String userPrompt,
    Uint8List? imagePng,
  }) async {
    final content = _responses[_index++];
    return LlmResponse(
      content: content,
      usage: const LlmUsage(totalTokens: 150),
      latencyMs: 42,
    );
  }

  @override
  Future<List<String>> listModels() async => const <String>['gemma-4'];
}
