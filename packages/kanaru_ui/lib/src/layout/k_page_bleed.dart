import 'package:material_ui/material_ui.dart';

/// How far the ground of a page may paint outside the page: the status bar
/// above it and, in landscape, the cutout strips beside it, which the mobile
/// shell keeps free of content. Content stays inside the page; only a
/// background (a cover tint, the surface of a pushed page) reaches out, so no
/// strip of another colour is left at the edges of the screen.
///
/// The shell that provides it must not clip its pages inside those strips.
class KPageBleed extends InheritedWidget {
  const KPageBleed({super.key, required this.insets, required super.child});

  final EdgeInsets insets;

  /// Zero where no shell provides one (desktop, pages over the whole screen).
  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KPageBleed>()?.insets ??
      EdgeInsets.zero;

  @override
  bool updateShouldNotify(KPageBleed old) => old.insets != insets;
}
