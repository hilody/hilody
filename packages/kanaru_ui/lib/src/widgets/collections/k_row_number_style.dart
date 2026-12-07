import 'package:material_ui/material_ui.dart';

/// Where the number of a numbered media row (track number, chart rank) is
/// drawn.
enum KRowNumberStyle {
  /// A pill on the bottom-end corner of the cover.
  onCover,

  /// A column before the text; the cover is not drawn.
  column,
}

/// Provides the [KRowNumberStyle] to every `KMediaCard` below it. Placed once
/// at the app root; without it rows use [KRowNumberStyle.onCover].
class KRowNumberStyleScope extends InheritedWidget {
  const KRowNumberStyleScope({
    super.key,
    required this.style,
    required super.child,
  });

  final KRowNumberStyle style;

  /// The style in effect. Registers a dependency, so call it only for a row
  /// that has a number: other rows then never rebuild when the style changes.
  static KRowNumberStyle of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<KRowNumberStyleScope>()
          ?.style ??
      KRowNumberStyle.onCover;

  @override
  bool updateShouldNotify(KRowNumberStyleScope oldWidget) =>
      style != oldWidget.style;
}
