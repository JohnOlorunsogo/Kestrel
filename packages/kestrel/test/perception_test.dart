import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:kestrel/src/perception/screen_fingerprint.dart';
import 'package:kestrel/src/perception/som_annotator.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';
import 'package:test/test.dart';

void main() {
  group('SomAnnotator', () {
    test('draws bounding box at scaled dpr=3 coordinates and downscales', () {
      // Simulate a 1200x2400 (logical 400x800 @ dpr 3.0) white screenshot.
      final blank = img.Image(width: 1200, height: 2400);
      img.fill(blank, color: img.ColorRgb8(255, 255, 255));
      final rawPng = Uint8List.fromList(img.encodePng(blank));

      const snapshot = UiSnapshot(
        snapshotId: 1,
        viewport: ViewportInfo(width: 400, height: 800, devicePixelRatio: 3),
        elements: <UiElement>[
          UiElement(
            id: 1,
            kind: ElementKind.button,
            widgetType: 'ElevatedButton',
            label: 'Pay',
            bounds: LogicalRect(left: 100, top: 200, width: 100, height: 50),
          ),
        ],
        visibleText: <String>['Pay'],
      );

      // Without downscale, inspect exact physical border pixel (300, 600).
      const fullScale = SomAnnotator(maxOutputWidth: 2000);
      final annotatedFull = img.decodePng(
        fullScale.annotate(rawPng, snapshot),
      )!;
      expect(annotatedFull.width, 1200);
      final borderPixel = annotatedFull.getPixel(300, 600);
      expect(borderPixel.r.toInt(), 220);
      expect(borderPixel.g.toInt(), 38);
      expect(borderPixel.b.toInt(), 38);

      // With default downscale (max 720px wide).
      const downscaled = SomAnnotator();
      final annotatedSmall = img.decodePng(
        downscaled.annotate(rawPng, snapshot),
      )!;
      expect(annotatedSmall.width, 720);
      expect(annotatedSmall.height, 1440);
    });
  });

  group('ScreenFingerprint', () {
    test('stays identical for equal snapshots and changes on visible diff', () {
      const base = UiSnapshot(
        snapshotId: 1,
        route: '/checkout',
        viewport: ViewportInfo(width: 400, height: 800, devicePixelRatio: 3),
        elements: <UiElement>[
          UiElement(
            id: 1,
            kind: ElementKind.button,
            widgetType: 'OutlinedButton',
            label: 'Apply promo',
            bounds: LogicalRect(left: 10, top: 10, width: 80, height: 40),
          ),
        ],
        visibleText: <String>['Checkout'],
      );

      final same = base.copyWith(snapshotId: 2);
      final changed = base.copyWith(
        visibleText: const <String>['Checkout', 'Promo applied!'],
      );

      expect(ScreenFingerprint.compute(base), ScreenFingerprint.compute(same));
      expect(
        ScreenFingerprint.compute(base),
        isNot(ScreenFingerprint.compute(changed)),
      );
    });
  });
}
