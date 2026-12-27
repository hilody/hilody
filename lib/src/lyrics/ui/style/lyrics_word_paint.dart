import 'package:material_ui/material_ui.dart';

/// What a style paints with the words of the line under it, not with the rows
/// added to them.
class LyricsWordPaint extends InheritedWidget {
  const LyricsWordPaint({
    super.key,
    this.behind,
    this.glow,
    required super.child,
  });

  /// The bar behind each row of the words; see-through on a line that only
  /// keeps the place for it.
  final Color? behind;

  /// Around the letters of the sung line once all of them are sung.
  final Shadow? glow;

  static LyricsWordPaint? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LyricsWordPaint>();

  @override
  bool updateShouldNotify(LyricsWordPaint old) =>
      old.behind != behind || old.glow != glow;
}
