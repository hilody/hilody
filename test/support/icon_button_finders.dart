import 'package:material_ui/material_ui.dart' show Icon, IconButton, IconTheme;
import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

/// Finds a [KIconButton] by its tooltip text. `find.byTooltip` cannot: the
/// button keeps its tooltip out of semantics, which is where that finder
/// looks.
Finder byIconButton(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is KIconButton && widget.tooltip == tooltip,
  description: 'KIconButton "$tooltip"',
);

/// Finds a [KActionTile] (a tile of the Now Playing button row) by its
/// tooltip text.
Finder byActionTile(String tooltip) => find.byWidgetPredicate(
  (widget) => widget is KActionTile && widget.tooltip == tooltip,
  description: 'KActionTile "$tooltip"',
);

/// Finds the queue tile of the Now Playing button row. Its tooltip names the
/// song's place in the queue, so it is found by what it opens.
Finder byQueueTile() => find.byWidgetPredicate(
  (widget) => widget is KActionTile && widget.icon == KIcons.queueMusic,
  description: 'KActionTile of the queue',
);

/// What a test needs to know of an icon button that can be either the light
/// [KIconButton] or the Material one (a toggle swaps between them).
typedef IconButtonState = ({
  bool enabled,
  bool selected,
  String? tooltip,
  bool material,
});

/// State of the icon button that holds [glyph] (the nearest [KIconButton] or
/// [IconButton] above it).
IconButtonState iconButtonAround(WidgetTester tester, Finder glyph) {
  final light = find.ancestor(of: glyph, matching: find.byType(KIconButton));
  if (light.evaluate().isNotEmpty) {
    final w = tester.widget<KIconButton>(light.first);
    return (
      enabled: w.onPressed != null,
      selected: w.selected ?? false,
      tooltip: w.tooltip,
      material: false,
    );
  }
  final w = tester.widget<IconButton>(
    find.ancestor(of: glyph, matching: find.byType(IconButton)).first,
  );
  return (
    enabled: w.onPressed != null,
    selected: w.isSelected ?? false,
    tooltip: w.tooltip,
    material: true,
  );
}

/// Finds an icon button by tooltip whichever look it has: the light
/// [KIconButton] or the Material one (filled play, an open panel toggle).
/// Both are real widgets, so `findsNothing` proves the button is gone.
Finder byAnyIconButton(String tooltip) => find.byWidgetPredicate(
  (widget) =>
      (widget is KIconButton && widget.tooltip == tooltip) ||
      (widget is IconButton && widget.tooltip == tooltip),
  description: 'icon button "$tooltip"',
);

/// The colour the glyph of the [KIconButton] [button] is drawn in: its own
/// `Icon` colour, else the icon theme the button gives a custom glyph.
Color glyphColorOf(WidgetTester tester, Finder button) {
  final icon = find.descendant(of: button, matching: find.byType(Icon)).first;
  return tester.widget<Icon>(icon).color ??
      IconTheme.of(tester.element(icon)).color!;
}
