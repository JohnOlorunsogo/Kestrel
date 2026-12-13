import 'dart:convert';
import 'dart:io';

import 'package:kestrel/kestrel.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:path/path.dart' as p;

/// Live simulator de-risking spike validating S1–S4 against `examples/buggy_shop`.
Future<void> main(List<String> args) async {
  final deviceId = args.isNotEmpty
      ? args.first
      : 'CB6BAD25-6F37-4FF9-9EAA-15BF349ABBDC';
  final outDir = Directory('tool/spike/out')..createSync(recursive: true);

  stdout.writeln('=== Kestrel Live Spike (device: $deviceId) ===');
  final launcher = FlutterRunLauncher();
  final launched = await launcher.launch(
    appDir: 'examples/buggy_shop',
    deviceId: deviceId,
  );
  stdout.writeln('[S1] Launched app, VM Service: ${launched.vmServiceUri}');

  final session = await AppSession.attach(
    launched.vmServiceUri,
    launchedApp: launched,
  );
  final monitor = RuntimeMonitor();
  await monitor.start(session.vmService);

  final input = ProbeInputDriver(session);
  final device = IosSimulatorDriver(deviceId: deviceId);
  final perceiver = Perceiver(
    inputDriver: input,
    deviceDriver: device,
    runtimeMonitor: monitor,
  );

  try {
    // Step 1: Catalog screen snapshot + SoM overlay (S2, S3).
    final catalog = await perceiver.observe(1);
    await _saveStep(outDir, '01-catalog', catalog);
    stdout.writeln(
      '[S2/S3] Catalog: ${catalog.snapshot.elements.length} elements, '
      'viewport=${catalog.snapshot.viewport.width}x${catalog.snapshot.viewport.height} '
      '@${catalog.snapshot.viewport.devicePixelRatio}x',
    );

    // Step 2: Tap first product card (S4 tap).
    final productEl = catalog.snapshot.elements.firstWhere(
      (UiElement e) => (e.label ?? '').contains('Kestrel Windhover Hoodie'),
    );
    await input.execute(
      TapAction(elementId: productEl.id),
      snapshotId: catalog.snapshot.snapshotId,
    );

    final product = await perceiver.observe(2);
    await _saveStep(outDir, '02-product', product);
    stdout.writeln(
      '[S4] Opened Product screen (${product.snapshot.elements.length} elements)',
    );

    // Step 3: Tap "Add to Cart & Checkout" -> lands on Checkout (triggers B1 overflow!).
    final addBtn = product.snapshot.elements.firstWhere(
      (UiElement e) => (e.label ?? '').contains('Add to Cart'),
    );
    await input.execute(
      TapAction(elementId: addBtn.id),
      snapshotId: product.snapshot.snapshotId,
    );

    final checkout = await perceiver.observe(3);
    await _saveStep(outDir, '03-checkout', checkout);
    stdout.writeln('[S1/B1] Checkout alerts: ${checkout.runtimeAlerts.length}');
    for (final a in checkout.runtimeAlerts) {
      stdout.writeln('  alert: [${a.type.name}] ${a.message} @ ${a.source}');
    }

    // Step 4: Enter Unicode + emoji into promo field (S4 enterText).
    final promoField = checkout.snapshot.elements.firstWhere(
      (UiElement e) =>
          e.kind == ElementKind.textField &&
          ((e.label ?? '').contains('Promo') ||
              (e.key ?? '').contains('promo_field')),
    );
    await input.execute(
      EnterTextAction(elementId: promoField.id, text: '🦅 KESTREL20'),
      snapshotId: checkout.snapshot.snapshotId,
    );

    // Tap Pay with empty shipping address -> triggers B3 uncaught async error!
    final afterPromo = await perceiver.observe(4);
    await _saveStep(outDir, '04-after-promo', afterPromo);
    stdout.writeln(
      '[S4] Promo field updated; visibleText has emoji: '
      '${afterPromo.snapshot.visibleText.any((String t) => t.contains("🦅"))}',
    );

    final payBtn = afterPromo.snapshot.elements.firstWhere(
      (UiElement e) => (e.label ?? '').startsWith('Pay '),
    );
    await input.execute(
      TapAction(elementId: payBtn.id),
      snapshotId: afterPromo.snapshot.snapshotId,
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));

    final afterPay = await perceiver.observe(5);
    await _saveStep(outDir, '05-after-empty-pay', afterPay);
    stdout.writeln('[S1/B3] Post-Pay alerts: ${afterPay.runtimeAlerts.length}');
    for (final a in afterPay.runtimeAlerts) {
      stdout.writeln('  alert: [${a.type.name}] ${a.message} @ ${a.source}');
    }
  } finally {
    await monitor.stop();
    await session.close();
  }
}

Future<void> _saveStep(
  Directory outDir,
  String name,
  StepObservation obs,
) async {
  await File(p.join(outDir.path, '$name-som.png'))
      .writeAsBytes(obs.somScreenshot);
  await File(p.join(outDir.path, '$name.json')).writeAsString(
    const JsonEncoder.withIndent('  ').convert(obs.toVlmPayload()),
  );
}
