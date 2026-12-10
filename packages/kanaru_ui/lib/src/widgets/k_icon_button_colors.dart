import 'package:material_ui/material_ui.dart';

/// Icon colours a surface gives to the [KIconButton]s inside it, for surfaces
/// whose background makes the theme colours unreadable (a row tinted by its
/// cover). A button with its own `color` ignores [rest].
///
/// [rest] is the colour at rest; [hover] is the colour under the mouse. A
/// null value leaves that state to the theme (`onSurfaceVariant` at rest,
/// `onSurface` on hover).
class KIconButtonColors extends InheritedWidget {
  const KIconButtonColors({
    super.key,
    this.rest,
    this.hover,
    required super.child,
  });

  final Color? rest;
  final Color? hover;

  /// The nearest colours above [context], or null. Registers a dependency, so
  /// the button rebuilds when they change.
  static KIconButtonColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KIconButtonColors>();

  @override
  bool updateShouldNotify(KIconButtonColors oldWidget) =>
      rest != oldWidget.rest || hover != oldWidget.hover;
}

/// How strongly an icon button reads at rest. [normal] is the quiet
/// `onSurfaceVariant` glyph; [primary] is the accent glyph of the one action a
/// row or bar wants noticed (a play button): `primary` at rest and on hover (a [KIconButtonColors] above, made for
/// surfaces where the theme colours do not read, still wins).
/// [destructive] keeps the quiet glyph at rest and turns `error` on hover,
/// press and focus (the remove button of an edit-mode row); a
/// [KIconButtonColors] above wins for the rest colour only.
/// [critical] is `error` at rest and on hover (the delete button of a row in
/// a list, always visible).
enum KIconEmphasis { normal, primary, destructive, critical }

/// Glyph colour of a `KIconButton` for its current state. [pressed] (0..1)
/// dims the colour by up to half through its alpha: press feedback needs no
/// Opacity layer.
Color resolveKIconButtonColor({
  required ColorScheme scheme,
  required KIconButtonColors? colors,
  required Color? color,
  required Color? selectedColor,
  required bool selected,
  required bool hovered,
  required bool enabled,
  required double pressed,
  bool focused = false,
  KIconEmphasis emphasis = KIconEmphasis.normal,
  bool busy = false,
}) {
  if (!enabled) return scheme.onSurface.withValues(alpha: 0.38);
  // A busy shape in `primary` sits under the glyph: it reads in `onPrimary`
  // in every state.
  if (busy) {
    return scheme.onPrimary.withValues(
      alpha: scheme.onPrimary.a * (1 - 0.5 * pressed),
    );
  }
  final accent = emphasis == KIconEmphasis.primary;
  final critical = emphasis == KIconEmphasis.critical;
  final base = selected
      ? selectedColor ?? scheme.primary
      : emphasis == KIconEmphasis.destructive &&
            (hovered || focused || pressed > 0)
      ? scheme.error
      : hovered
      ? colors?.hover ??
            (accent
                ? scheme.primary
                : critical
                ? scheme.error
                : scheme.onSurface)
      : color ??
            colors?.rest ??
            (accent
                ? scheme.primary
                : critical
                ? scheme.error
                : scheme.onSurfaceVariant);
  return base.withValues(alpha: base.a * (1 - 0.5 * pressed));
}
