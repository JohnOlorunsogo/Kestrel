/// Cardinal scroll direction for [ScrollAction].
enum ScrollDirection {
  /// Scroll content upward (finger drags up, revealing lower content).
  up,

  /// Scroll content downward (finger drags down, revealing upper content).
  down,

  /// Scroll left.
  left,

  /// Scroll right.
  right;

  /// Parses a [ScrollDirection] by name, defaulting to [down].
  static ScrollDirection fromName(String? value) =>
      ScrollDirection.values.firstWhere(
        (ScrollDirection d) => d.name == value,
        orElse: () => ScrollDirection.down,
      );
}

/// Overall verdict reported when the QA agent finishes a run.
enum RunVerdict {
  /// Flow verified with no blocking defects.
  pass,

  /// One or more user-facing defects were found.
  fail,

  /// Agent could not complete the goal due to an external blocker.
  blocked;

  /// Parses a [RunVerdict] by name, defaulting to [fail].
  static RunVerdict fromName(String? value) => RunVerdict.values.firstWhere(
    (RunVerdict v) => v.name == value,
    orElse: () => RunVerdict.fail,
  );
}

/// Sealed action union returned by the QA brain on each step.
sealed class AgentAction {
  /// Creates an [AgentAction].
  const AgentAction({this.expectation});

  /// Parses a JSON object into the appropriate [AgentAction] subclass.
  factory AgentAction.fromJson(Map<String, Object?> json) {
    final type = json['type'] as String?;
    final expectation = json['expectation'] as String?;
    return switch (type) {
      'tap' => TapAction(
        elementId: (json['elementId'] as num).toInt(),
        expectation: expectation,
      ),
      'enterText' => EnterTextAction(
        elementId: (json['elementId'] as num).toInt(),
        text: json['text'] as String,
        expectation: expectation,
      ),
      'scroll' => ScrollAction(
        direction: ScrollDirection.fromName(json['direction'] as String?),
        elementId: (json['elementId'] as num?)?.toInt(),
        distance: (json['distance'] as num?)?.toDouble() ?? 300.0,
        expectation: expectation,
      ),
      'back' => BackAction(expectation: expectation),
      'wait' => WaitAction(
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 1000,
        expectation: expectation,
      ),
      'done' => DoneAction(
        verdict: RunVerdict.fromName(json['verdict'] as String?),
        summary: json['summary'] as String? ?? '',
        expectation: expectation,
      ),
      _ => throw FormatException('Unknown action type: "$type"'),
    };
  }

  /// What the QA agent expects to happen after this action.
  final String? expectation;

  /// Wire discriminator name for this action.
  String get type;

  /// Serializes this action to JSON.
  Map<String, Object?> toJson();
}

/// Taps an element by its snapshot ID.
final class TapAction extends AgentAction {
  /// Creates a [TapAction].
  const TapAction({required this.elementId, super.expectation});

  /// Snapshot element ID to tap.
  final int elementId;

  @override
  String get type => 'tap';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'elementId': elementId,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TapAction &&
          elementId == other.elementId &&
          expectation == other.expectation;

  @override
  int get hashCode => Object.hash(type, elementId, expectation);
}

/// Enters text into an editable text element.
final class EnterTextAction extends AgentAction {
  /// Creates an [EnterTextAction].
  const EnterTextAction({
    required this.elementId,
    required this.text,
    super.expectation,
  });

  /// Snapshot element ID of the text field.
  final int elementId;

  /// Text to set in the field (supports full Unicode / emoji).
  final String text;

  @override
  String get type => 'enterText';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'elementId': elementId,
    'text': text,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EnterTextAction &&
          elementId == other.elementId &&
          text == other.text &&
          expectation == other.expectation;

  @override
  int get hashCode => Object.hash(type, elementId, text, expectation);
}

/// Scrolls a scrollable element or the main viewport.
final class ScrollAction extends AgentAction {
  /// Creates a [ScrollAction].
  const ScrollAction({
    required this.direction,
    this.elementId,
    this.distance = 300.0,
    super.expectation,
  });

  /// Direction to scroll.
  final ScrollDirection direction;

  /// Optional snapshot element ID of a specific scrollable.
  final int? elementId;

  /// Scroll distance in logical pixels.
  final double distance;

  @override
  String get type => 'scroll';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'direction': direction.name,
    if (elementId != null) 'elementId': elementId,
    'distance': distance,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ScrollAction &&
          direction == other.direction &&
          elementId == other.elementId &&
          distance == other.distance &&
          expectation == other.expectation;

  @override
  int get hashCode =>
      Object.hash(type, direction, elementId, distance, expectation);
}

/// Triggers a back navigation gesture or pop.
final class BackAction extends AgentAction {
  /// Creates a [BackAction].
  const BackAction({super.expectation});

  @override
  String get type => 'back';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BackAction && expectation == other.expectation;

  @override
  int get hashCode => Object.hash(type, expectation);
}

/// Waits for an asynchronous transition or network load to settle.
final class WaitAction extends AgentAction {
  /// Creates a [WaitAction].
  const WaitAction({this.durationMs = 1000, super.expectation});

  /// Duration to wait in milliseconds.
  final int durationMs;

  @override
  String get type => 'wait';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'durationMs': durationMs,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WaitAction &&
          durationMs == other.durationMs &&
          expectation == other.expectation;

  @override
  int get hashCode => Object.hash(type, durationMs, expectation);
}

/// Terminates the QA loop with a verdict and summary.
final class DoneAction extends AgentAction {
  /// Creates a [DoneAction].
  const DoneAction({
    required this.verdict,
    required this.summary,
    super.expectation,
  });

  /// Final verdict for the QA goal.
  final RunVerdict verdict;

  /// Concise summary of what was verified or broken.
  final String summary;

  @override
  String get type => 'done';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'type': type,
    'verdict': verdict.name,
    'summary': summary,
    if (expectation != null) 'expectation': expectation,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DoneAction &&
          verdict == other.verdict &&
          summary == other.summary &&
          expectation == other.expectation;

  @override
  int get hashCode => Object.hash(type, verdict, summary, expectation);
}
