import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

import 'element_registry.dart';

/// Result of collecting the current screen's interactive elements and text.
final class CollectedSnapshot {
  /// Creates a [CollectedSnapshot].
  const CollectedSnapshot({
    required this.viewport,
    required this.tracked,
    required this.visibleText,
  });

  /// Active viewport dimensions and pixel ratio.
  final ViewportInfo viewport;

  /// Collected visible, unoccluded interactive elements.
  final List<TrackedElement> tracked;

  /// Visible text snippets extracted from semantics nodes.
  final List<String> visibleText;
}

/// Walks Flutter's semantics tree to extract interactive elements and bounds.
final class ElementCollector {
  /// Collects interactive elements and visible text from the primary view.
  CollectedSnapshot collect() {
    final renderViews = RendererBinding.instance.renderViews;
    if (renderViews.isEmpty) {
      return const CollectedSnapshot(
        viewport: ViewportInfo(width: 0, height: 0, devicePixelRatio: 1),
        tracked: <TrackedElement>[],
        visibleText: <String>[],
      );
    }

    final renderView = renderViews.first;
    final logicalSize = renderView.size;
    final dpr = renderView.flutterView.devicePixelRatio;
    final viewId = renderView.flutterView.viewId;
    final viewport = ViewportInfo(
      width: logicalSize.width,
      height: logicalSize.height,
      devicePixelRatio: dpr,
    );
    final viewportRect = Offset.zero & logicalSize;

    final root = renderView.owner?.semanticsOwner?.rootSemanticsNode;
    if (root == null) {
      return CollectedSnapshot(
        viewport: viewport,
        tracked: const <TrackedElement>[],
        visibleText: const <String>[],
      );
    }

    final tracked = <TrackedElement>[];
    final visibleText = <String>[];
    final seenText = <String>{};
    var nextId = 1;

    void walk(SemanticsNode node, Matrix4 parentTransform) {
      if (node.isInvisible) return;
      final data = node.getSemanticsData();
      if (data.flagsCollection.isHidden) return;

      final transform = node.transform == null
          ? parentTransform
          : parentTransform.multiplied(node.transform!);

      final physicalRect = MatrixUtils.transformRect(transform, node.rect);
      final logicalRect = Rect.fromLTRB(
        physicalRect.left / dpr,
        physicalRect.top / dpr,
        physicalRect.right / dpr,
        physicalRect.bottom / dpr,
      );

      final clipped = logicalRect.intersect(viewportRect);
      if (!clipped.isEmpty && clipped.width >= 2 && clipped.height >= 2) {
        _collectVisibleText(data, seenText, visibleText);

        final kind = _classifyInteractive(data);
        if (kind != null && _isReachable(clipped.center, viewId, kind)) {
          final hitInfo = _resolveWidgetMetadata(clipped.center, viewId);
          final label = _nonEmpty(data.label);
          final value = _nonEmpty(data.value);
          final hint = _nonEmpty(data.hint);
          final flags = data.flagsCollection;
          final enabled = flags.isEnabled != ui.Tristate.isFalse;
          final bool? checked = flags.isChecked != ui.CheckedState.none
              ? flags.isChecked == ui.CheckedState.isTrue
              : (flags.isToggled != ui.Tristate.none
                    ? flags.isToggled == ui.Tristate.isTrue
                    : null);

          final model = UiElement(
            id: nextId++,
            kind: kind,
            widgetType: hitInfo.widgetType,
            bounds: LogicalRect(
              left: _round1(clipped.left),
              top: _round1(clipped.top),
              width: _round1(clipped.width),
              height: _round1(clipped.height),
            ),
            label: label,
            value: value,
            hint: hint,
            enabled: enabled,
            checked: checked,
            key: hitInfo.key,
            source: hitInfo.source,
          );
          tracked.add(
            TrackedElement(
              model: model,
              element: hitInfo.element,
              renderObject: hitInfo.renderObject,
            ),
          );
        }
      }

      node.visitChildren((SemanticsNode child) {
        walk(child, transform);
        return true;
      });
    }

    walk(root, Matrix4.identity());
    return CollectedSnapshot(
      viewport: viewport,
      tracked: tracked,
      visibleText: visibleText,
    );
  }

  void _collectVisibleText(
    SemanticsData data,
    Set<String> seen,
    List<String> out,
  ) {
    for (final raw in <String>[data.label, data.value]) {
      final text = raw.trim();
      if (text.isNotEmpty && seen.add(text)) {
        out.add(text);
      }
    }
  }

  ElementKind? _classifyInteractive(SemanticsData data) {
    final flags = data.flagsCollection;
    if (flags.isTextField) return ElementKind.textField;
    if (flags.isSlider) return ElementKind.slider;
    if (flags.isChecked != ui.CheckedState.none ||
        flags.isToggled != ui.Tristate.none) {
      return ElementKind.toggle;
    }
    if (flags.isLink) return ElementKind.link;
    if (flags.isButton ||
        data.hasAction(ui.SemanticsAction.tap) ||
        data.hasAction(ui.SemanticsAction.longPress)) {
      return ElementKind.button;
    }
    if (data.hasAction(ui.SemanticsAction.scrollUp) ||
        data.hasAction(ui.SemanticsAction.scrollDown) ||
        data.hasAction(ui.SemanticsAction.scrollLeft) ||
        data.hasAction(ui.SemanticsAction.scrollRight)) {
      return ElementKind.scrollable;
    }
    return null;
  }

  bool _isReachable(Offset logicalCenter, int viewId, ElementKind kind) {
    if (kind == ElementKind.scrollable) return true;
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(result, logicalCenter, viewId);
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderObject) {
        final creator = target.debugCreator;
        if (creator is DebugCreator) {
          final widgetType = creator.element.widget.runtimeType.toString();
          if (widgetType.contains('ModalBarrier')) {
            return false;
          }
        }
      }
    }
    return result.path.isNotEmpty;
  }

  _HitWidgetMetadata _resolveWidgetMetadata(Offset logicalCenter, int viewId) {
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(result, logicalCenter, viewId);

    Element? firstElement;
    RenderObject? firstRenderObject;
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderObject) {
        firstRenderObject ??= target;
        final creator = target.debugCreator;
        if (creator is DebugCreator) {
          firstElement = creator.element;
          break;
        }
      }
    }

    if (firstElement == null) {
      return _HitWidgetMetadata(
        widgetType: firstRenderObject?.runtimeType.toString() ?? 'Widget',
        renderObject: firstRenderObject,
      );
    }

    final semanticElement = _findNearestMeaningfulElement(firstElement);
    final widget = semanticElement.widget;
    return _HitWidgetMetadata(
      widgetType: widget.runtimeType.toString(),
      key: widget.key?.toString(),
      source: _extractSourceLocation(semanticElement),
      element: semanticElement,
      renderObject: firstRenderObject,
    );
  }

  Element _findNearestMeaningfulElement(Element start) {
    Element? candidate;
    Element? current = start;
    var depth = 0;
    while (current != null && depth < 14) {
      final widget = current.widget;
      final name = widget.runtimeType.toString();
      if (widget.key != null || _isInteractiveWidgetName(name)) {
        candidate = current;
        if (widget.key != null) break;
      }
      Element? parent;
      current.visitAncestorElements((Element ancestor) {
        parent = ancestor;
        return false;
      });
      current = parent;
      depth += 1;
    }
    return candidate ?? start;
  }

  bool _isInteractiveWidgetName(String name) =>
      name.contains('Button') ||
      name.contains('TextField') ||
      name.contains('TextFormField') ||
      name.contains('Switch') ||
      name.contains('Checkbox') ||
      name.contains('Radio') ||
      name.contains('Slider') ||
      name.contains('InkWell') ||
      name.contains('GestureDetector') ||
      name.contains('ListTile') ||
      name.contains('Chip');

  SourceLocation? _extractSourceLocation(Element element) {
    try {
      final inspector = WidgetInspectorService.instance;
      if (!inspector.isWidgetCreationTracked()) return null;
      final diagnostics = element.toDiagnosticsNode();
      final json = diagnostics.toJsonMap(
        InspectorSerializationDelegate(
          service: inspector,
          subtreeDepth: 0,
          summaryTree: false,
          includeProperties: false,
        ),
      );
      final loc = json['creationLocation'];
      if (loc is Map<Object?, Object?>) {
        final file = loc['file'] as String?;
        final line = (loc['line'] as num?)?.toInt();
        final column = (loc['column'] as num?)?.toInt();
        if (file != null && line != null) {
          return SourceLocation(file: file, line: line, column: column);
        }
      }
    } on Object {
      // Widget creation tracking may be unavailable in profile/test builds.
    }
    return null;
  }

  String? _nonEmpty(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  double _round1(double v) => (v * 10).roundToDouble() / 10;
}

final class _HitWidgetMetadata {
  const _HitWidgetMetadata({
    required this.widgetType,
    this.key,
    this.source,
    this.element,
    this.renderObject,
  });

  final String widgetType;
  final String? key;
  final SourceLocation? source;
  final Element? element;
  final RenderObject? renderObject;
}
