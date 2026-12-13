import 'geometry.dart';

/// Semantic category of an interactive UI element.
enum ElementKind {
  /// Tappable button or control.
  button,

  /// Editable text input field.
  textField,

  /// Switch, checkbox, or radio toggle.
  toggle,

  /// Continuous or discrete slider.
  slider,

  /// Scrollable container.
  scrollable,

  /// Navigational link.
  link,

  /// Any other interactive element.
  other;

  /// Parses an [ElementKind] by name, falling back to [other].
  static ElementKind fromName(String? value) => ElementKind.values.firstWhere(
    (ElementKind kind) => kind.name == value,
    orElse: () => ElementKind.other,
  );
}

/// One interactive element visible on screen in a snapshot.
final class UiElement {
  /// Creates a [UiElement].
  const UiElement({
    required this.id,
    required this.kind,
    required this.widgetType,
    required this.bounds,
    this.label,
    this.value,
    this.hint,
    this.enabled = true,
    this.checked,
    this.key,
    this.source,
  });

  /// Parses a [UiElement] from JSON.
  factory UiElement.fromJson(Map<String, Object?> json) => UiElement(
    id: (json['id'] as num).toInt(),
    kind: ElementKind.fromName(json['kind'] as String?),
    widgetType: json['widgetType'] as String,
    bounds: LogicalRect.fromJson(json['bounds'] as Map<String, Object?>),
    label: json['label'] as String?,
    value: json['value'] as String?,
    hint: json['hint'] as String?,
    enabled: json['enabled'] as bool? ?? true,
    checked: json['checked'] as bool?,
    key: json['key'] as String?,
    source: json['source'] == null
        ? null
        : SourceLocation.fromJson(json['source'] as Map<String, Object?>),
  );

  /// 1-based identifier within the parent [UiSnapshot].
  final int id;

  /// Semantic element kind.
  final ElementKind kind;

  /// Runtime Dart widget class name, if resolved.
  final String widgetType;

  /// Global screen bounding box in logical pixels.
  final LogicalRect bounds;

  /// Human-readable label or semantic text.
  final String? label;

  /// Current text or control value.
  final String? value;

  /// Placeholder or semantic hint.
  final String? hint;

  /// Whether the element accepts interaction.
  final bool enabled;

  /// Checked/toggled state for toggles, if applicable.
  final bool? checked;

  /// Widget `Key` string representation, if present.
  final String? key;

  /// Source location of the widget creation site in debug builds.
  final SourceLocation? source;

  /// Serializes this element to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'widgetType': widgetType,
    'bounds': bounds.toJson(),
    if (label != null) 'label': label,
    if (value != null) 'value': value,
    if (hint != null) 'hint': hint,
    'enabled': enabled,
    if (checked != null) 'checked': checked,
    if (key != null) 'key': key,
    if (source != null) 'source': source!.toJson(),
  };

  /// Returns a copy with updated fields.
  UiElement copyWith({
    int? id,
    ElementKind? kind,
    String? widgetType,
    LogicalRect? bounds,
    String? label,
    String? value,
    String? hint,
    bool? enabled,
    bool? checked,
    String? key,
    SourceLocation? source,
  }) => UiElement(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    widgetType: widgetType ?? this.widgetType,
    bounds: bounds ?? this.bounds,
    label: label ?? this.label,
    value: value ?? this.value,
    hint: hint ?? this.hint,
    enabled: enabled ?? this.enabled,
    checked: checked ?? this.checked,
    key: key ?? this.key,
    source: source ?? this.source,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UiElement &&
          id == other.id &&
          kind == other.kind &&
          widgetType == other.widgetType &&
          bounds == other.bounds &&
          label == other.label &&
          value == other.value &&
          hint == other.hint &&
          enabled == other.enabled &&
          checked == other.checked &&
          key == other.key &&
          source == other.source;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    widgetType,
    bounds,
    label,
    value,
    hint,
    enabled,
    checked,
    key,
    source,
  );
}

/// Snapshot of the active screen returned by `ext.kestrel.snapshot`.
final class UiSnapshot {
  /// Creates a [UiSnapshot].
  const UiSnapshot({
    required this.snapshotId,
    required this.viewport,
    required this.elements,
    required this.visibleText,
    this.route,
  });

  /// Parses a [UiSnapshot] from JSON.
  factory UiSnapshot.fromJson(Map<String, Object?> json) => UiSnapshot(
    snapshotId: (json['snapshotId'] as num).toInt(),
    route: json['route'] as String?,
    viewport: ViewportInfo.fromJson(json['viewport'] as Map<String, Object?>),
    elements: (json['elements'] as List<Object?>)
        .map((Object? item) => UiElement.fromJson(item as Map<String, Object?>))
        .toList(growable: false),
    visibleText: (json['visibleText'] as List<Object?>)
        .map((Object? item) => item as String)
        .toList(growable: false),
  );

  /// Monotonic snapshot identifier used to guard against stale element IDs.
  final int snapshotId;

  /// Active route name, if a navigator observer is attached.
  final String? route;

  /// Viewport size and pixel ratio.
  final ViewportInfo viewport;

  /// Visible, unoccluded interactive elements.
  final List<UiElement> elements;

  /// Visible text snippets extracted from the semantics tree.
  final List<String> visibleText;

  /// Serializes this snapshot to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'snapshotId': snapshotId,
    if (route != null) 'route': route,
    'viewport': viewport.toJson(),
    'elements': elements.map((UiElement e) => e.toJson()).toList(),
    'visibleText': visibleText,
  };

  /// Returns a copy with updated fields.
  UiSnapshot copyWith({
    int? snapshotId,
    String? route,
    ViewportInfo? viewport,
    List<UiElement>? elements,
    List<String>? visibleText,
  }) => UiSnapshot(
    snapshotId: snapshotId ?? this.snapshotId,
    route: route ?? this.route,
    viewport: viewport ?? this.viewport,
    elements: elements ?? this.elements,
    visibleText: visibleText ?? this.visibleText,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UiSnapshot &&
          snapshotId == other.snapshotId &&
          route == other.route &&
          viewport == other.viewport &&
          _listEquals(elements, other.elements) &&
          _listEquals(visibleText, other.visibleText);

  @override
  int get hashCode => Object.hash(
    snapshotId,
    route,
    viewport,
    Object.hashAll(elements),
    Object.hashAll(visibleText),
  );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
