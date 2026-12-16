import 'package:material_ui/material_ui.dart';

import 'k_fast_scroll_sections.dart';
import 'k_fast_scroll_sheet.dart';
import 'k_fast_scroll_target.dart';
import 'k_fast_scroller.dart';

/// Asks the scroller to bring global row [index] into view and tint it once,
/// for the folder a move up just left. Each [id] reveals once: a rebuild with
/// the same [id] does nothing (even after the reveal went null and came
/// back), a new one starts again.
///
/// Pass it only once the row exists ([index] below the targets' item total):
/// the scroller waits for the row only a short while
/// (a few hundred ms, counted from when it is given), then drops it, and
/// an index past the end is never revealed.
class KFastScrollReveal {
  const KFastScrollReveal(this.index, {required this.id});

  final int index;
  final Object id;
}

/// The parameters of a [KFastScroller] without its child, so a layout
/// widget (`KDetailLayout`) can carry them and wrap its own scroll view.
class KFastScrollerConfig {
  const KFastScrollerConfig({
    required this.controller,
    required this.targets,
    required this.semanticLabel,
    this.sections,
    this.jumpSheet,
    this.onTypeAhead,
    this.typeAheadTip,
    this.typeAheadIgnored = const {},
    this.typeAheadTipInset = 0,
    this.enabled = true,
    this.minScreens = 3,
    this.reveal,
  });

  /// The controller the caller gave its scroll view.
  final ScrollController controller;

  /// The list slivers in the scroll view, in order.
  final List<KFastScrollTargetController> targets;
  final String semanticLabel;

  /// Groups over the targets' items; null = none (the thumb still drags, but
  /// shows no bubble and opens no sheet).
  final KFastScrollSections? sections;

  /// Words of the jump sheet; null = no sheet.
  final KFastScrollSheetTexts? jumpSheet;

  /// Desktop type-ahead: finds the global index for what was typed.
  final Future<int?> Function(String prefix)? onTypeAhead;

  /// Desktop type-ahead hint text for the typed prefix and whether it matched.
  final String Function(String prefix, bool found)? typeAheadTip;

  /// Characters the type-ahead leaves alone (keys with another job).
  final Set<String> typeAheadIgnored;

  /// Room the type-ahead hint leaves at the bottom for a floating panel, on
  /// top of the bottom padding.
  final double typeAheadTipInset;

  /// False draws nothing (the list is being reordered by hand).
  final bool enabled;

  /// Mobile only: lists shorter than this many viewport heights get no thumb.
  final int minScreens;

  /// A row to scroll to (when hidden) and tint once; null = none. Works on
  /// both shells and with [enabled] false (the tint only, no thumb or keys).
  final KFastScrollReveal? reveal;

  Widget wrap(Widget child) => KFastScroller(
    controller: controller,
    targets: targets,
    semanticLabel: semanticLabel,
    sections: sections,
    jumpSheet: jumpSheet,
    onTypeAhead: onTypeAhead,
    typeAheadTip: typeAheadTip,
    typeAheadIgnored: typeAheadIgnored,
    typeAheadTipInset: typeAheadTipInset,
    enabled: enabled,
    minScreens: minScreens,
    reveal: reveal,
    child: child,
  );
}
