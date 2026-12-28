import 'package_limits.dart';

/// Category of a non-fatal problem found while reading `skin.json` or its
/// preview images.
enum SkinWarningProblem {
  missing,
  empty,
  truncated,
  wrongType,
  outOfRange,
  reversedRange,
  unknownValue,
  invalidColor,
  invalidPath,
  droppedPart,

  /// A whole part made for a newer app was left out.
  unsupportedPart,

  /// A colour that does not read on its ground was replaced.
  lowContrast,

  /// A key that needs another one, or does not go with one, was left out.
  wrongCombination,
  previewNotFound,
  previewTooLarge,
  previewUnreadable,
  previewInvalidFormat,
  previewAnimated,
  previewWrongExtension,
  previewDimensionsTooLarge,
  previewUnexpectedDimensions,
}

/// Expected JSON value shape when [SkinWarning.problem] is
/// [SkinWarningProblem.wrongType].
enum SkinExpectedType {
  string,
  number,
  integer,
  boolean,
  object,
  numberPair,
  previewSpec,
  pausedFrame,
}

/// What fallback the reader applied for a [SkinWarning].
enum SkinWarningFallback {
  /// Replaced with a concrete value in [SkinWarning.replacement] (a `num`,
  /// `bool`, enum wire `String`, or `List<num>` pair).
  value,

  /// Replaced with an empty string.
  emptyText,

  /// Kept after truncating to [SkinWarning.limit] runes.
  truncated,

  /// Replaced with an empty preview tile (`null`).
  emptyPreview,

  /// Kept as-is and center-cropped when rendered.
  centerCropped,

  /// Replaced with the default / theme value.
  defaultValue,

  /// Dropped the invalid optional part ([SkinWarning.part]).
  dropped,
}

/// One wrong value found while reading `skin.json` or its preview images.
///
/// Structured so callers can localize messages without parsing English text.
/// Never echoes raw string text from the manifest so a hostile package cannot
/// inject arbitrary text into the warning list.
class SkinWarning {
  const SkinWarning({
    required this.path,
    required this.problem,
    required this.fallback,
    this.expectedType,
    this.length,
    this.limit,
    this.min,
    this.max,
    this.width,
    this.height,
    this.expectedWidth,
    this.expectedHeight,
    this.part,
    this.replacement,
  });

  /// Dotted key path in `skin.json` (for example `seekbar.glow`, `description`).
  final String path;

  /// What was wrong with the value at [path].
  final SkinWarningProblem problem;

  /// How the reader recovered from [problem].
  final SkinWarningFallback fallback;

  /// Expected shape when [problem] is [SkinWarningProblem.wrongType].
  final SkinExpectedType? expectedType;

  /// Actual rune length when [problem] is [SkinWarningProblem.truncated].
  final int? length;

  /// Numeric cap (max runes, max preview bytes, or max preview side).
  final int? limit;

  /// Inclusive lower bound when [problem] is [SkinWarningProblem.outOfRange].
  final num? min;

  /// Inclusive upper bound when [problem] is [SkinWarningProblem.outOfRange].
  final num? max;

  /// Actual image width/height for preview dimension warnings.
  final int? width;
  final int? height;

  /// Expected image width/height for
  /// [SkinWarningProblem.previewUnexpectedDimensions].
  final int? expectedWidth;
  final int? expectedHeight;

  /// Name of what was left out (`thumb`, `emitter`, or a whole skin part such
  /// as `lyrics`) when [problem] is [SkinWarningProblem.droppedPart] or
  /// [SkinWarningProblem.unsupportedPart].
  final String? part;

  /// Concrete replacement value when [fallback] is [SkinWarningFallback.value]:
  /// a `num`, `bool`, enum wire `String` (like `'mid'` or `'flat'`), or a
  /// `List<num>` pair (like `[32, 32]`). Never an untrusted manifest string.
  final Object? replacement;

  @override
  bool operator ==(Object other) =>
      other is SkinWarning &&
      other.path == path &&
      other.problem == problem &&
      other.fallback == fallback &&
      other.expectedType == expectedType &&
      other.length == length &&
      other.limit == limit &&
      other.min == min &&
      other.max == max &&
      other.width == width &&
      other.height == height &&
      other.expectedWidth == expectedWidth &&
      other.expectedHeight == expectedHeight &&
      other.part == part &&
      _sameReplacement(other.replacement, replacement);

  @override
  int get hashCode => Object.hash(
    path,
    problem,
    fallback,
    expectedType,
    length,
    limit,
    min,
    max,
    width,
    height,
    expectedWidth,
    expectedHeight,
    part,
    _replacementHash(replacement),
  );

  @override
  String toString() {
    final parts = <String>[
      path,
      problem.name,
      if (expectedType != null) 'expected=${expectedType!.name}',
      if (length != null) 'length=$length',
      if (limit != null) 'limit=$limit',
      if (min != null || max != null) 'range=$min..$max',
      if (width != null || height != null) 'size=${width}x$height',
      if (expectedWidth != null || expectedHeight != null)
        'expectedSize=${expectedWidth}x$expectedHeight',
      if (part != null) 'part=$part',
      'fallback=${fallback.name}',
      if (replacement != null) 'replacement=$replacement',
    ];
    return 'SkinWarning(${parts.join(', ')})';
  }
}

bool _sameReplacement(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
  return a == b;
}

int _replacementHash(Object? value) =>
    value is List ? Object.hashAll(value) : value.hashCode;

/// Bounded list of warnings collected while reading a skin: keeps at most
/// [maxSkinWarnings] (20) items and counts any further ones in [overflow].
class SkinWarnings {
  const SkinWarnings({required this.items, required this.overflow});

  static const empty = SkinWarnings(items: [], overflow: 0);

  /// Up to [maxSkinWarnings] kept warnings, in discovery order.
  final List<SkinWarning> items;

  /// Number of warnings beyond [maxSkinWarnings].
  final int overflow;

  /// Total warnings recorded, including those collapsed into [overflow].
  int get total => items.length + overflow;

  bool get isEmpty => total == 0;
  bool get isNotEmpty => total > 0;

  @override
  String toString() =>
      'SkinWarnings(items: ${items.length}, overflow: $overflow)';
}

/// Mutable collector that caps kept warnings at [maxSkinWarnings].
class SkinWarningCollector {
  final _items = <SkinWarning>[];
  int _overflow = 0;

  void add(SkinWarning warning) {
    if (_items.length < maxSkinWarnings) {
      _items.add(warning);
    } else {
      _overflow++;
    }
  }

  /// Appends all warnings from [existing], preserving the overall cap.
  void addAll(SkinWarnings existing) {
    for (final item in existing.items) {
      add(item);
    }
    _overflow += existing.overflow;
  }

  SkinWarnings build() =>
      SkinWarnings(items: List.unmodifiable(_items), overflow: _overflow);
}
