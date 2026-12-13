/// A rectangle in logical Flutter pixels.
final class LogicalRect {
  /// Creates a logical pixel rectangle.
  const LogicalRect({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  /// Parses a [LogicalRect] from JSON.
  factory LogicalRect.fromJson(Map<String, Object?> json) => LogicalRect(
    left: (json['left'] as num).toDouble(),
    top: (json['top'] as num).toDouble(),
    width: (json['width'] as num).toDouble(),
    height: (json['height'] as num).toDouble(),
  );

  /// Distance from the left edge in logical pixels.
  final double left;

  /// Distance from the top edge in logical pixels.
  final double top;

  /// Width in logical pixels.
  final double width;

  /// Height in logical pixels.
  final double height;

  /// Right edge in logical pixels.
  double get right => left + width;

  /// Bottom edge in logical pixels.
  double get bottom => top + height;

  /// Horizontal center in logical pixels.
  double get centerX => left + width / 2;

  /// Vertical center in logical pixels.
  double get centerY => top + height / 2;

  /// Serializes this rectangle to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'left': left,
    'top': top,
    'width': width,
    'height': height,
  };

  /// Returns a copy with updated fields.
  LogicalRect copyWith({
    double? left,
    double? top,
    double? width,
    double? height,
  }) => LogicalRect(
    left: left ?? this.left,
    top: top ?? this.top,
    width: width ?? this.width,
    height: height ?? this.height,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LogicalRect &&
          left == other.left &&
          top == other.top &&
          width == other.width &&
          height == other.height;

  @override
  int get hashCode => Object.hash(left, top, width, height);

  @override
  String toString() =>
      'LogicalRect(left: $left, top: $top, width: $width, height: $height)';
}

/// Logical dimensions and pixel density of the active Flutter view.
final class ViewportInfo {
  /// Creates a [ViewportInfo].
  const ViewportInfo({
    required this.width,
    required this.height,
    required this.devicePixelRatio,
  });

  /// Parses a [ViewportInfo] from JSON.
  factory ViewportInfo.fromJson(Map<String, Object?> json) => ViewportInfo(
    width: (json['width'] as num).toDouble(),
    height: (json['height'] as num).toDouble(),
    devicePixelRatio: (json['dpr'] as num).toDouble(),
  );

  /// Logical viewport width.
  final double width;

  /// Logical viewport height.
  final double height;

  /// Ratio of physical pixels to logical pixels.
  final double devicePixelRatio;

  /// Serializes this viewport info to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'width': width,
    'height': height,
    'dpr': devicePixelRatio,
  };

  /// Returns a copy with updated fields.
  ViewportInfo copyWith({
    double? width,
    double? height,
    double? devicePixelRatio,
  }) => ViewportInfo(
    width: width ?? this.width,
    height: height ?? this.height,
    devicePixelRatio: devicePixelRatio ?? this.devicePixelRatio,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewportInfo &&
          width == other.width &&
          height == other.height &&
          devicePixelRatio == other.devicePixelRatio;

  @override
  int get hashCode => Object.hash(width, height, devicePixelRatio);
}

/// Source file and line metadata for a widget or runtime error.
final class SourceLocation {
  /// Creates a [SourceLocation].
  const SourceLocation({required this.file, required this.line, this.column});

  /// Parses a [SourceLocation] from JSON.
  factory SourceLocation.fromJson(Map<String, Object?> json) => SourceLocation(
    file: json['file'] as String,
    line: (json['line'] as num).toInt(),
    column: (json['column'] as num?)?.toInt(),
  );

  /// Path or URI to the Dart source file.
  final String file;

  /// 1-based line number.
  final int line;

  /// Optional 1-based column number.
  final int? column;

  /// Formats this location as `file:line` or `file:line:column`.
  String get formatted =>
      column == null ? '$file:$line' : '$file:$line:$column';

  /// Serializes this location to JSON.
  Map<String, Object?> toJson() => <String, Object?>{
    'file': file,
    'line': line,
    if (column != null) 'column': column,
  };

  /// Returns a copy with updated fields.
  SourceLocation copyWith({String? file, int? line, int? column}) =>
      SourceLocation(
        file: file ?? this.file,
        line: line ?? this.line,
        column: column ?? this.column,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SourceLocation &&
          file == other.file &&
          line == other.line &&
          column == other.column;

  @override
  int get hashCode => Object.hash(file, line, column);

  @override
  String toString() => formatted;
}
