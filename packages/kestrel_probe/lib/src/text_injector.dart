import 'package:flutter/widgets.dart';

import 'element_registry.dart';
import 'gesture_injector.dart';

/// Injects full-Unicode text directly into a Flutter [EditableTextState].
final class TextInjector {
  /// Creates a [TextInjector].
  const TextInjector(this._gestures);

  final GestureInjector _gestures;

  /// Focuses [tracked] and updates its text value, triggering `onChanged`.
  Future<void> enterText(TrackedElement tracked, String text) async {
    final center = Offset(
      tracked.model.bounds.centerX,
      tracked.model.bounds.centerY,
    );
    await _gestures.tap(center);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final editable =
        _findEditableInSubtree(tracked.element) ??
        _findFocusedEditable() ??
        _findEditableAtPoint(center);

    if (editable == null) {
      throw StateError(
        'Could not locate EditableTextState for element ${tracked.model.id} '
        '(${tracked.model.widgetType}).',
      );
    }

    editable.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );
  }

  EditableTextState? _findEditableInSubtree(Element? root) {
    if (root == null) return null;
    EditableTextState? found;
    void visit(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        found = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  EditableTextState? _findFocusedEditable() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext is Element) {
      final inSubtree = _findEditableInSubtree(focusContext);
      if (inSubtree != null) return inSubtree;
      return focusContext.findAncestorStateOfType<EditableTextState>();
    }
    return null;
  }

  EditableTextState? _findEditableAtPoint(Offset logicalPoint) {
    final root = WidgetsBinding.instance.rootElement;
    if (root == null) return null;
    EditableTextState? best;
    void visit(Element element) {
      if (best != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        final renderObject = element.renderObject;
        if (renderObject is RenderBox && renderObject.hasSize) {
          final topLeft = renderObject.localToGlobal(Offset.zero);
          final rect = topLeft & renderObject.size;
          if (rect.contains(logicalPoint)) {
            best = element.state as EditableTextState;
            return;
          }
        }
      }
      element.visitChildren(visit);
    }

    visit(root);
    return best;
  }
}
