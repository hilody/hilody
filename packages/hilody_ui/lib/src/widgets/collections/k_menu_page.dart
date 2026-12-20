import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'k_menu_action_bar.dart';

/// Icon button at the end of a [KMenuRow] (for example "open in file manager"
/// or one of the ↑ / ↓ buttons of a playlist move row).
class KMenuTrailing {
  const KMenuTrailing({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.enabled = true,
  });

  final IconData icon;
  final String tooltip;

  /// Runs after the menu closed.
  final VoidCallback onPressed;

  /// False keeps the button in place, dimmed and inert (e.g. ↑ on the first
  /// row of a playlist).
  final bool enabled;
}

/// Chip under a [KMenuRow] (one of several targets).
class KMenuChip {
  const KMenuChip({required this.label, required this.onTap});

  final String label;

  /// Runs after the menu closed.
  final VoidCallback onTap;
}

/// One row of a [KMenuPage].
///
/// At most one of [opens], [chips] and [onTap] drives the row: [opens] shows
/// a sub-page (with any chips kept visible on the opening row), otherwise
/// [chips] folds or unfolds the chips under the row, [onTap]
/// closes the menu and then runs. A row with [soonLabel] or `enabled: false`
/// is dimmed and inert.
class KMenuRow {
  const KMenuRow({
    this.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.onTap,
    this.opens,
    this.chips = const [],
    this.chipsExpanded = false,
    this.trailing,
    this.trailingActions = const [],
    this.enabled = true,
    this.soonLabel,
    this.danger = false,
    this.proLabel,
    this.shortcutLabel,
    this.hint,
    this.on,
    this.onTitle,
    this.onIcon,
    this.closesOnTap,
    this.liveTitle,
    this.liveSubtitle,
    this.loading = false,
    this.liveLoading,
  });

  /// Optional stable identifier when a page's rows can change while open or
  /// when two rows share both [opens] and [title]. Defaults to `(opens, title)`.
  final Object? key;
  final String title;
  final String? subtitle;
  final IconData? icon;

  /// A picture (a cover) in place of [icon]; it should be square, about 40.
  final Widget? leading;
  final VoidCallback? onTap;
  final KMenuPage? opens;
  final List<KMenuChip> chips;
  final bool chipsExpanded;
  final KMenuTrailing? trailing;

  /// Multiple icon buttons at the end of the row (e.g. ↑ and ↓ on a single
  /// "Move" row). Rendered after [trailing]; each button honours its own
  /// [KMenuTrailing.enabled]. When [onTap] is null and [trailingActions] is
  /// non-empty, only the trailing buttons are interactive.
  final List<KMenuTrailing> trailingActions;
  final bool enabled;

  /// "Coming soon" text: dims the row, which stays inert.
  final String? soonLabel;
  final bool danger;

  /// Shows a Pro badge with this text.
  final String? proLabel;

  /// Key hint shown at the row's end (desktop: "Delete"); plain text.
  final String? shortcutLabel;

  /// Accessible description of what the row does (no visible text).
  final String? hint;

  /// Live toggle row: while `on.value` is true the row shows [onTitle] and
  /// [onIcon] (each falls back to [title] / [icon]), else [title] and [icon];
  /// it follows the notifier while the menu is open. Tapping runs [onTap] and
  /// keeps the menu open so the change is seen at once. Semantics: selected.
  final ValueListenable<bool>? on;
  final String? onTitle;
  final IconData? onIcon;

  /// When set on a live toggle row ([on] != null) and returning true when the
  /// tile builds (re-evaluated whenever [on] changes), the menu closes once
  /// before running [onTap].
  final bool Function()? closesOnTap;

  /// Title that changes while the menu is open (a ticking timer): when set it
  /// is shown instead of [title] and follows the notifier. It is plain text
  /// (no live region), so a screen reader reads it on focus and does not talk
  /// at every change.
  final ValueListenable<String>? liveTitle;

  /// Like [liveTitle] for the second line; shown instead of [subtitle].
  final ValueListenable<String>? liveSubtitle;

  /// Draws a single-line skeleton placeholder in place of the title while data
  /// is loading, keeping the exact line height so the row does not jump when
  /// the value arrives. Inert while loading.
  final bool loading;

  /// Live loading flag overriding [loading] while the menu is open. When this
  /// transitions from true to false and [liveTitle] is empty, the row collapses
  /// out of the list.
  final ValueListenable<bool>? liveLoading;

  bool get active => enabled && soonLabel == null;
}

/// A button of the sticky menu footer.
class KMenuButton {
  const KMenuButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;

  /// Runs after the menu closed.
  final VoidCallback onPressed;
}

/// One page of a layered menu: optional [header] (cover, name), groups of
/// rows in cards (empty groups are skipped) and a [footer] pinned below
/// the scrolling groups. A sub-page shows `[←] title` instead of the header.
/// A group may have a heading ([groupTitles]); the header may be a button
/// ([onHeaderTap]).
class KMenuPage {
  const KMenuPage({
    this.title,
    this.header,
    required this.groups,
    this.footer = const [],
    this.actions = const [],
    this.note,
    this.groupTitles = const [],
    this.onHeaderTap,
    this.headerHint,
  });

  final String? title;
  final Widget? header;
  final List<List<KMenuRow>> groups;
  final List<KMenuButton> footer;

  /// Up to five fixed slots for the action bar, mutually exclusive with [footer].
  final List<KMenuAction> actions;

  /// Heading above each group by index; missing or null = none.
  final List<String?> groupTitles;

  /// Makes the [header] a button (with a `›`) that runs this and keeps the
  /// menu open; its argument is true when the menu was driven by the keyboard
  /// (Alt+Enter on the menu always passes true).
  final void Function(bool viaKeyboard)? onHeaderTap;

  /// Spoken description of what the header button does (no visible text).
  final String? headerHint;

  /// Explanatory line above the groups (sub-pages).
  final String? note;
}
