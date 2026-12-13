import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kestrel_probe/kestrel_probe.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

void main() {
  testWidgets('snapshot collects interactive elements with accurate bounds', (
    WidgetTester tester,
  ) async {
    try {
      var tapped = false;
      var switched = false;
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          navigatorObservers: <NavigatorObserver>[
            KestrelProbe.navigatorObserver,
          ],
          home: Scaffold(
            body: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) => Column(
                children: <Widget>[
                  ElevatedButton(
                    key: const ValueKey<String>('submit_btn'),
                    onPressed: () => tapped = true,
                    child: const Text('Submit'),
                  ),
                  TextField(
                    key: const ValueKey<String>('promo_field'),
                    controller: controller,
                    decoration: const InputDecoration(hintText: 'Promo code'),
                  ),
                  Switch(
                    key: const ValueKey<String>('dark_switch'),
                    value: switched,
                    onChanged: (bool value) => setState(() => switched = value),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      KestrelProbe.install(
        config: const KestrelProbeConfig(captureErrors: false),
      );
      await tester.pumpAndSettle();

      final ext = KestrelProbe.debugExtensions!;
      final snapshot = ext.captureSnapshot();

      expect(snapshot.viewport.width, greaterThan(0));
      expect(snapshot.viewport.devicePixelRatio, greaterThan(0));

      final button = snapshot.elements.firstWhere(
        (UiElement e) => e.label == 'Submit',
      );
      expect(button.kind, ElementKind.button);

      final actualButtonRect = tester.getRect(
        find.byKey(const ValueKey('submit_btn')),
      );
      expect(button.bounds.left, closeTo(actualButtonRect.left, 2.0));
      expect(button.bounds.top, closeTo(actualButtonRect.top, 2.0));
      expect(button.bounds.width, closeTo(actualButtonRect.width, 2.0));
      expect(button.bounds.height, closeTo(actualButtonRect.height, 2.0));

      final field = snapshot.elements.firstWhere(
        (UiElement e) => e.kind == ElementKind.textField,
      );
      expect(field.bounds.width, greaterThan(100));

      final toggle = snapshot.elements.firstWhere(
        (UiElement e) => e.kind == ElementKind.toggle,
      );
      expect(toggle.checked, isFalse);

      // Tap the button via probe.
      await tester.runAsync(
        () => ext.tapElement(button.id, snapshotId: snapshot.snapshotId),
      );
      await tester.pump();
      expect(tapped, isTrue);

      // Enter Unicode + emoji text via probe.
      String? changed;
      controller.addListener(() => changed = controller.text);
      await tester.runAsync(
        () => ext.enterTextForElement(
          field.id,
          '🦅 émoji-200',
          snapshotId: snapshot.snapshotId,
        ),
      );
      await tester.pump();
      expect(controller.text, '🦅 émoji-200');
      expect(changed, '🦅 émoji-200');
    } finally {
      KestrelProbe.disposeForTesting();
    }
  });

  testWidgets('modal dialog barrier excludes occluded background button', (
    WidgetTester tester,
  ) async {
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => ElevatedButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (BuildContext dialogContext) => AlertDialog(
                      title: const Text('Confirm'),
                      actions: <Widget>[
                        TextButton(
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );

      KestrelProbe.install(
        config: const KestrelProbeConfig(captureErrors: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      final ext = KestrelProbe.debugExtensions!;
      final snapshot = ext.captureSnapshot();

      expect(snapshot.elements.any((UiElement e) => e.label == 'OK'), isTrue);
      expect(
        snapshot.elements.any((UiElement e) => e.label == 'Open Dialog'),
        isFalse,
      );
    } finally {
      KestrelProbe.disposeForTesting();
    }
  });

  testWidgets('navigateBack pops route and stale snapshotId is rejected', (
    WidgetTester tester,
  ) async {
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => ElevatedButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(name: '/second'),
                      builder: (_) =>
                          const Scaffold(body: Text('Second Screen')),
                    ),
                  );
                },
                child: const Text('Go Second'),
              ),
            ),
          ),
        ),
      );

      KestrelProbe.install(
        config: const KestrelProbeConfig(captureErrors: false),
      );
      await tester.pumpAndSettle();

      final ext = KestrelProbe.debugExtensions!;
      final firstSnap = ext.captureSnapshot();
      final goBtn = firstSnap.elements.firstWhere(
        (UiElement e) => e.label == 'Go Second',
      );

      await tester.runAsync(
        () => ext.tapElement(goBtn.id, snapshotId: firstSnap.snapshotId),
      );
      await tester.pumpAndSettle();
      expect(find.text('Second Screen'), findsOneWidget);

      final secondSnap = ext.captureSnapshot();
      expect(secondSnap.snapshotId, greaterThan(firstSnap.snapshotId));

      // Stale snapshotId must throw.
      expect(
        () => ext.tapElement(goBtn.id, snapshotId: firstSnap.snapshotId),
        throwsStateError,
      );

      // Back pops back to first screen.
      final popped = await ext.navigateBack();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(find.text('Go Second'), findsOneWidget);
    } finally {
      KestrelProbe.disposeForTesting();
    }
  });
}
