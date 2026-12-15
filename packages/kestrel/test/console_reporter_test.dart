import 'dart:typed_data';

import 'package:kestrel/kestrel.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('ConsoleReporter', () {
    test(
      'formats structured header, step progress, and summary without ANSI',
      () {
        final buffer = StringBuffer();
        final reporter = ConsoleReporter(out: buffer, ansi: false);

        reporter.header(
          goal: 'Complete checkout',
          mode: 'adversarial',
          maxSteps: 10,
          targetSummary: '. (inferred)',
          deviceSummary: 'iPhone 18 Pro Max (ios, inferred)',
          llmSummary:
              'google/gemma-4-12b @ http://localhost:1234/v1 (inferred)',
        );

        final obs = StepObservation(
          step: 1,
          platform: 'ios',
          snapshot: const UiSnapshot(
            snapshotId: 1,
            route: '/checkout',
            viewport: ViewportInfo(
              width: 400,
              height: 800,
              devicePixelRatio: 3,
            ),
            elements: <UiElement>[
              UiElement(
                id: 4,
                kind: ElementKind.button,
                widgetType: 'FilledButton',
                label: 'Pay \$68.00',
                bounds: LogicalRect(left: 16, top: 700, width: 368, height: 48),
              ),
            ],
            visibleText: <String>['Checkout', 'Pay \$68.00'],
          ),
          fingerprint: 'fp1',
          rawScreenshot: Uint8List(0),
          somScreenshot: Uint8List(0),
          runtimeAlerts: const <RuntimeAlert>[
            RuntimeAlert(
              severity: AlertSeverity.error,
              type: RuntimeAlertType.renderFlexOverflow,
              message: 'A RenderFlex overflowed by 473 pixels on the right.',
              source: SourceLocation(file: 'lib/checkout.dart', line: 123),
            ),
          ],
          settled: true,
        );

        final record = StepRecord(
          observation: obs,
          decision: const AgentDecision(
            thought: 'Tapping the Pay button to verify validation.',
            findings: <Finding>[],
            action: TapAction(elementId: 4),
          ),
          latencyMs: 2400,
          tokensUsed: 1250,
          fingerprintChanged: true,
        );

        reporter.step(record, maxSteps: 10);

        final report = RunReport(
          goal: 'Complete checkout',
          mode: QaMode.adversarial,
          verdict: RunVerdict.fail,
          verdictReason: 'downgraded from PASS by 1 blocking finding',
          summary: 'Overflow found',
          steps: <StepRecord>[record],
          findings: const <Finding>[
            Finding(
              severity: FindingSeverity.medium,
              category: 'layout_overflow',
              title: 'A RenderFlex overflowed by 473 pixels on the right.',
              evidence: 'overflow',
              step: 1,
              origin: FindingOrigin.detector,
              source: SourceLocation(file: 'lib/checkout.dart', line: 123),
            ),
          ],
          totalTokens: 1250,
          elapsedMs: 2400,
          stopReason: 'done',
        );

        reporter.summary(
          report: report,
          reportJsonPath: '.kestrel/runs/test/report.json',
          reproPromptPath: '.kestrel/runs/test/repro-prompt.md',
          appLeftOpen: true,
        );

        final text = buffer.toString();
        expect(text, contains('Kestrel QA Verification'));
        expect(
          text,
          contains('Step 01/10  route=/checkout  elements=1  settled'),
        );
        expect(text, contains('[RUNTIME] [renderFlexOverflow]'));
        expect(text, contains('-> tap(#4 "Pay \$68.00")  [2.4s · 1,250 tok]'));
        expect(
          text,
          contains('FAIL (downgraded from PASS by 1 blocking finding)'),
        );
        expect(text, contains('left open (pass --close-app to stop on exit)'));
      },
    );
  });
}
