import 'dart:convert';

import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('Geometry models', () {
    test('LogicalRect round-trips and computes edges/center', () {
      const rect = LogicalRect(left: 10, top: 20, width: 100, height: 50);
      expect(rect.right, 110);
      expect(rect.bottom, 70);
      expect(rect.centerX, 60);
      expect(rect.centerY, 45);

      final decoded = LogicalRect.fromJson(
        jsonDecode(jsonEncode(rect.toJson())) as Map<String, Object?>,
      );
      expect(decoded, rect);
      expect(rect.copyWith(left: 5).left, 5);
    });

    test('SourceLocation formats with and without column', () {
      const withCol = SourceLocation(file: 'lib/a.dart', line: 42, column: 8);
      const noCol = SourceLocation(file: 'lib/a.dart', line: 42);
      expect(withCol.formatted, 'lib/a.dart:42:8');
      expect(noCol.formatted, 'lib/a.dart:42');

      final decoded = SourceLocation.fromJson(withCol.toJson());
      expect(decoded, withCol);
    });
  });

  group('UiSnapshot', () {
    test('round-trips full snapshot payload', () {
      const snapshot = UiSnapshot(
        snapshotId: 7,
        route: '/checkout',
        viewport: ViewportInfo(width: 430, height: 932, devicePixelRatio: 3),
        elements: <UiElement>[
          UiElement(
            id: 1,
            kind: ElementKind.button,
            widgetType: 'ElevatedButton',
            bounds: LogicalRect(left: 16, top: 800, width: 398, height: 48),
            label: 'Pay',
            key: "ValueKey<String>('pay_button')",
            source: SourceLocation(
              file: 'lib/checkout.dart',
              line: 88,
              column: 12,
            ),
          ),
          UiElement(
            id: 2,
            kind: ElementKind.toggle,
            widgetType: 'Switch',
            bounds: LogicalRect(left: 350, top: 300, width: 52, height: 32),
            checked: true,
          ),
        ],
        visibleText: <String>['Checkout', 'Total: \$49.00'],
      );

      final wire = jsonEncode(snapshot.toJson());
      final decoded = UiSnapshot.fromJson(
        jsonDecode(wire) as Map<String, Object?>,
      );
      expect(decoded, snapshot);
      expect(decoded.hashCode, snapshot.hashCode);
    });
  });

  group('RuntimeAlert', () {
    test('round-trips alert with source location', () {
      const alert = RuntimeAlert(
        severity: AlertSeverity.error,
        type: RuntimeAlertType.renderFlexOverflow,
        message: 'A RenderFlex overflowed by 28 pixels on the right.',
        source: SourceLocation(file: 'lib/promo.dart', line: 64, column: 12),
        timestampMs: 1700000000000,
      );

      final decoded = RuntimeAlert.fromJson(alert.toJson());
      expect(decoded, alert);
    });
  });

  group('AgentAction', () {
    test('round-trips every sealed variant and supports exhaustive switch', () {
      final actions = <AgentAction>[
        const TapAction(elementId: 3, expectation: 'Opens cart'),
        const EnterTextAction(elementId: 2, text: '🦅 promo'),
        const ScrollAction(direction: ScrollDirection.down, distance: 400),
        const BackAction(),
        const WaitAction(durationMs: 500),
        const DoneAction(verdict: RunVerdict.fail, summary: 'Found overflow'),
      ];

      for (final action in actions) {
        final decoded = AgentAction.fromJson(action.toJson());
        expect(decoded, action);
        final label = switch (decoded) {
          TapAction() => 'tap',
          EnterTextAction() => 'enterText',
          ScrollAction() => 'scroll',
          BackAction() => 'back',
          WaitAction() => 'wait',
          DoneAction() => 'done',
        };
        expect(label, action.type);
      }
    });

    test('throws FormatException on unknown action type', () {
      expect(
        () => AgentAction.fromJson(const <String, Object?>{'type': 'fly'}),
        throwsFormatException,
      );
    });
  });

  group('AgentDecision & Finding', () {
    test('parses decision with VLM findings and computes dedupKey', () {
      final decision = AgentDecision.fromJson(const <String, Object?>{
        'thought': 'Promo button did nothing.',
        'findings': <Object?>[
          <String, Object?>{
            'severity': 'medium',
            'category': 'dead_control',
            'title': 'Apply promo button unresponsive',
            'evidence': 'Tapped element 2 with no UI change.',
            'elementId': 2,
          },
        ],
        'action': <String, Object?>{
          'type': 'done',
          'verdict': 'fail',
          'summary': 'Apply promo is broken.',
        },
      }, step: 5);

      expect(decision.findings, hasLength(1));
      expect(decision.findings.first.step, 5);
      expect(decision.findings.first.origin, FindingOrigin.vlm);
      expect(
        decision.findings.first.dedupKey,
        'dead_control::apply promo button unresponsive',
      );
      expect(decision.action, isA<DoneAction>());
    });
  });

  test('extension constants are prefixed with ext.kestrel', () {
    expect(KestrelExtensions.version, 'ext.kestrel.version');
    expect(KestrelExtensions.snapshot, 'ext.kestrel.snapshot');
    expect(KestrelExtensions.tap, 'ext.kestrel.tap');
    expect(KestrelExtensions.enterText, 'ext.kestrel.enterText');
    expect(KestrelExtensions.scroll, 'ext.kestrel.scroll');
    expect(KestrelExtensions.back, 'ext.kestrel.back');
    expect(KestrelExtensions.waitForIdle, 'ext.kestrel.waitForIdle');
    expect(kestrelProtocolVersion, 1);
  });
}
