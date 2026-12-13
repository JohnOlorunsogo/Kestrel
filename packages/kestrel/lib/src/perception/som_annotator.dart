import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Draws high-contrast Set-of-Mark (SoM) bounding boxes and IDs onto screenshots.
final class SomAnnotator {
  /// Creates a [SomAnnotator].
  const SomAnnotator({this.maxOutputWidth = 720});

  /// Maximum output image width in pixels for low-token VLM transmission.
  final int maxOutputWidth;

  /// Overlays numbered bounding boxes for [snapshot] onto [rawPngBytes].
  ///
  /// Returns PNG-encoded bytes scaled down to at most [maxOutputWidth] px wide.
  Uint8List annotate(Uint8List rawPngBytes, UiSnapshot snapshot) {
    final decoded = img.decodePng(rawPngBytes);
    if (decoded == null) {
      throw const FormatException('Failed to decode screenshot PNG bytes.');
    }

    final canvas = decoded.clone();
    final scaleX = snapshot.viewport.width > 0
        ? canvas.width / snapshot.viewport.width
        : snapshot.viewport.devicePixelRatio;
    final scaleY = snapshot.viewport.height > 0
        ? canvas.height / snapshot.viewport.height
        : snapshot.viewport.devicePixelRatio;

    for (final element in snapshot.elements) {
      final color = _colorForKind(element.kind);
      final x1 = (element.bounds.left * scaleX).round().clamp(
        0,
        canvas.width - 1,
      );
      final y1 = (element.bounds.top * scaleY).round().clamp(
        0,
        canvas.height - 1,
      );
      final x2 = (element.bounds.right * scaleX).round().clamp(
        0,
        canvas.width - 1,
      );
      final y2 = (element.bounds.bottom * scaleY).round().clamp(
        0,
        canvas.height - 1,
      );

      if (x2 <= x1 || y2 <= y1) continue;

      img.drawRect(
        canvas,
        x1: x1,
        y1: y1,
        x2: x2,
        y2: y2,
        color: color,
        thickness: 3,
      );

      final tag = '${element.id}';
      final tagWidth = (tag.length * 14) + 12;
      const tagHeight = 28;
      final tagY1 = (y1 - tagHeight).clamp(0, canvas.height - tagHeight);
      final tagX2 = (x1 + tagWidth).clamp(0, canvas.width - 1);

      img.fillRect(
        canvas,
        x1: x1,
        y1: tagY1,
        x2: tagX2,
        y2: tagY1 + tagHeight,
        color: color,
      );
      img.drawString(
        canvas,
        tag,
        font: img.arial24,
        x: x1 + 5,
        y: tagY1 + 2,
        color: img.ColorRgb8(255, 255, 255),
      );
    }

    final output = canvas.width > maxOutputWidth
        ? img.copyResize(
            canvas,
            width: maxOutputWidth,
            interpolation: img.Interpolation.average,
          )
        : canvas;

    return Uint8List.fromList(img.encodePng(output));
  }

  img.ColorRgb8 _colorForKind(ElementKind kind) => switch (kind) {
    ElementKind.button => img.ColorRgb8(220, 38, 38),
    ElementKind.textField => img.ColorRgb8(37, 99, 235),
    ElementKind.toggle => img.ColorRgb8(124, 58, 237),
    ElementKind.slider => img.ColorRgb8(217, 119, 6),
    ElementKind.scrollable => img.ColorRgb8(5, 150, 105),
    ElementKind.link => img.ColorRgb8(8, 145, 178),
    ElementKind.other => img.ColorRgb8(71, 85, 105),
  };
}
