import 'package:flutter/widgets.dart';
import 'package:kestrel_protocol/kestrel_protocol.dart';

/// Live reference associated with a collected [UiElement].
final class TrackedElement {
  /// Creates a [TrackedElement].
  const TrackedElement({required this.model, this.element, this.renderObject});

  /// Serializable element metadata.
  final UiElement model;

  /// Backing Flutter [Element], if resolved from hit-testing.
  final Element? element;

  /// Backing [RenderObject], if resolved from hit-testing.
  final RenderObject? renderObject;
}

/// Holds the latest snapshot's element mappings and rejects stale IDs.
final class ElementRegistry {
  int _snapshotId = 0;
  Map<int, TrackedElement> _elements = const <int, TrackedElement>{};

  /// Latest monotonic snapshot identifier.
  int get currentSnapshotId => _snapshotId;

  /// Replaces the registry with a new snapshot's elements and returns its ID.
  int record(List<TrackedElement> tracked) {
    _snapshotId += 1;
    _elements = <int, TrackedElement>{
      for (final item in tracked) item.model.id: item,
    };
    return _snapshotId;
  }

  /// Resolves [elementId], optionally validating [snapshotId].
  TrackedElement resolve(int elementId, {int? snapshotId}) {
    if (snapshotId != null && snapshotId != _snapshotId) {
      throw StateError(
        'Stale snapshotId $snapshotId (current is $_snapshotId). '
        'Capture a fresh snapshot before acting.',
      );
    }
    final tracked = _elements[elementId];
    if (tracked == null) {
      throw ArgumentError.value(
        elementId,
        'elementId',
        'Element $elementId not found in snapshot $_snapshotId',
      );
    }
    return tracked;
  }
}
