import 'actions.dart';
import 'geometry.dart';

/// Severity of a defect finding reported by Kestrel.
enum FindingSeverity {
  /// Minor visual or UX polish issue.
  low,

  /// Noticeable functional or layout defect.
  medium,

  /// Severe flow breakage or uncaught error.
  high,

  /// Crash, data loss, or duplicate transaction.
  critical;

  /// Parses a [FindingSeverity] by name, defaulting to [medium].
  static FindingSeverity fromName(String? value) =>
      FindingSeverity.values.firstWhere(
        (FindingSeverity s) => s.name == value,
        orElse: () => FindingSeverity.medium,
      );
}

/// Whether a finding came from a deterministic detector or the VLM.
enum FindingOrigin {
  /// Produced by a deterministic runtime or dead-control detector.
  detector,

  /// Observed by the vision-language model.
  vlm;

  /// Parses a [FindingOrigin] by name, defaulting to [vlm].
  static FindingOrigin fromName(String? value) =>
      FindingOrigin.values.firstWhere(
        (FindingOrigin o) => o.name == value,
        orElse: () => FindingOrigin.vlm,
      );
}

/// A defect finding logged during a Kestrel verification run.
final class Finding {
  /// Creates a [Finding].
  const Finding({
    required this.severity,
    required this.category,
    required this.title,
    required this.evidence,
    required this.step,
    required this.origin,
    this.source,
    this.elementId,
  });

  /// Parses a [Finding] from JSON.
  factory Finding.fromJson(
    Map<String, Object?> json, {
    int defaultStep = 0,
    FindingOrigin defaultOrigin = FindingOrigin.vlm,
  }) => Finding(
    severity: FindingSeverity.fromName(json['severity'] as String?),
    category: json['category'] as String? ?? 'functional',
    title: json['title'] as String,
    evidence: json['evidence'] as String? ?? '',
    step: (json['step'] as num?)?.toInt() ?? defaultStep,
    origin: json['origin'] == null
        ? defaultOrigin
        : FindingOrigin.fromName(json['origin'] as String?),
    source: json['source'] == null
        ? null
        : SourceLocation.fromJson(json['source'] as Map<String, Object?>),
    elementId: (json['elementId'] as num?)?.toInt(),
  );

  /// Defect severity.
  final FindingSeverity severity;

  /// Category slug (e.g., `layout_overflow`, `dead_control`, `async_error`).
  final String category;

  /// Short, actionable bug title.
  final String title;

  /// Concrete evidence citing visible text, element, or runtime log.
  final String evidence;

  /// 1-based step index when this finding was recorded.
  final int step;

  /// Authoritative detector vs VLM observation.
  final FindingOrigin origin;

  /// Optional Dart source file and line.
  final SourceLocation? source;

  /// Optional snapshot element ID involved in the defect.
  final int? elementId;

  /// Stable deduplication key combining category and source or title.
  String get dedupKey =>
      '$category::${source?.formatted ?? title.toLowerCase().trim()}';

  /// Serializes this finding to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'severity': severity.name,
    'category': category,
    'title': title,
    'evidence': evidence,
    'step': step,
    'origin': origin.name,
    if (source != null) 'source': source!.toJson(),
    if (elementId != null) 'elementId': elementId,
  };

  /// Returns a copy with updated fields.
  Finding copyWith({
    FindingSeverity? severity,
    String? category,
    String? title,
    String? evidence,
    int? step,
    FindingOrigin? origin,
    SourceLocation? source,
    int? elementId,
  }) => Finding(
    severity: severity ?? this.severity,
    category: category ?? this.category,
    title: title ?? this.title,
    evidence: evidence ?? this.evidence,
    step: step ?? this.step,
    origin: origin ?? this.origin,
    source: source ?? this.source,
    elementId: elementId ?? this.elementId,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Finding &&
          severity == other.severity &&
          category == other.category &&
          title == other.title &&
          evidence == other.evidence &&
          step == other.step &&
          origin == other.origin &&
          source == other.source &&
          elementId == other.elementId;

  @override
  int get hashCode => Object.hash(
    severity,
    category,
    title,
    evidence,
    step,
    origin,
    source,
    elementId,
  );
}

/// Complete structured decision returned by the VLM for a single step.
final class AgentDecision {
  /// Creates an [AgentDecision].
  const AgentDecision({
    required this.thought,
    required this.findings,
    required this.action,
  });

  /// Parses an [AgentDecision] from JSON.
  factory AgentDecision.fromJson(Map<String, Object?> json, {int step = 0}) {
    final rawFindings = json['findings'] as List<Object?>? ?? const <Object?>[];
    final rawAction = json['action'];
    if (rawAction is! Map<String, Object?>) {
      throw const FormatException('Missing or invalid "action" object');
    }
    return AgentDecision(
      thought: json['thought'] as String? ?? '',
      findings: rawFindings
          .whereType<Map<String, Object?>>()
          .map(
            (Map<String, Object?> item) => Finding.fromJson(
              item,
              defaultStep: step,
              defaultOrigin: FindingOrigin.vlm,
            ),
          )
          .toList(growable: false),
      action: AgentAction.fromJson(rawAction),
    );
  }

  /// Brief reasoning explaining the chosen action and observations.
  final String thought;

  /// Any newly observed VLM findings on this step.
  final List<Finding> findings;

  /// Next action to execute.
  final AgentAction action;

  /// Serializes this decision to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'thought': thought,
    'findings': findings.map((Finding f) => f.toJson()).toList(),
    'action': action.toJson(),
  };
}
