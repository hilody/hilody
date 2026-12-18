import 'skin_limits.dart';

/// One wrong value found while reading `skin.json` or its preview images.
///
/// Never echoes raw string text from the manifest so a hostile package cannot
/// inject arbitrary text into the warning list.
class SkinWarning {
  const SkinWarning({
    required this.path,
    required this.problem,
    required this.replacement,
  });

  /// Dotted key path in `skin.json` (for example `seekbar.glow`, `description`).
  final String path;

  /// Short description of what was wrong (no echoed text values).
  final String problem;

  /// What the app uses instead (for example `16`, `mid`, `empty preview`).
  final String replacement;

  /// Single-line representation: `<path>: <problem> (using <replacement>)`.
  String get line => '$path: $problem (using $replacement)';

  @override
  String toString() => line;
}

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

  /// Formatted lines for each kept warning, followed by `"and <overflow> more"`
  /// when [overflow] > 0.
  List<String> get lines => [
    for (final item in items) item.line,
    if (overflow > 0) 'and $overflow more',
  ];
}

/// Mutable collector that caps kept warnings at [maxSkinWarnings].
class SkinWarningCollector {
  final _items = <SkinWarning>[];
  int _overflow = 0;

  void add({
    required String path,
    required String problem,
    required String replacement,
  }) {
    if (_items.length < maxSkinWarnings) {
      _items.add(
        SkinWarning(path: path, problem: problem, replacement: replacement),
      );
    } else {
      _overflow++;
    }
  }

  /// Appends all warnings from [existing], preserving the overall cap.
  void addAll(SkinWarnings existing) {
    for (final item in existing.items) {
      add(
        path: item.path,
        problem: item.problem,
        replacement: item.replacement,
      );
    }
    _overflow += existing.overflow;
  }

  SkinWarnings build() =>
      SkinWarnings(items: List.unmodifiable(_items), overflow: _overflow);
}
