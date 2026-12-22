import 'package:flutter/services.dart' show KeyRepeatEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_gap.dart';
import 'k_modal_title.dart';
import 'k_row_edges.dart';
import 'picker_frame.dart';
import 'selection_picker.dart';

final _activationKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

/// Top row of a multi picker, e.g. "Playlist mới…". Not a choice: it has no
/// mark. [onPressed] may return a new option, which is inserted right below
/// the row and selected.
class MultiSelectionAction<T> {
  const MultiSelectionAction({
    required this.title,
    required this.onPressed,
    this.leading,
    this.autofocus = false,
  });

  final Widget title;

  /// The row takes focus when the picker opens. Ask for it only when a key
  /// opened the picker: a mouse open would show the focus ink too.
  final bool autofocus;

  /// Tile before the title; defaults to a `secondaryContainer` tile with `add`.
  final Widget? leading;
  final Future<SelectionOption<T>?> Function(BuildContext context) onPressed;
}

/// Row of a [MultiSelectionAction]: button semantics, no mark slot.
class MultiSelectionActionRow<T> extends StatelessWidget {
  const MultiSelectionActionRow({
    super.key,
    required this.action,
    required this.onTap,
  });

  final MultiSelectionAction<T> action;

  /// Null while the action is running.
  final VoidCallback? onTap;

  static const double _tile = 44;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final edges = KRowEdgesScope.maybeOf(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: Material(
          type: MaterialType.transparency,
          // The key that opened the picker may still be down: only a new
          // press activates the row.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            includeSemantics: false,
            onKeyEvent: (_, event) =>
                event is KeyRepeatEvent &&
                    _activationKeys.contains(event.logicalKey)
                ? KeyEventResult.handled
                : KeyEventResult.ignored,
            child: InkWell(
              customBorder: KShape.of(edges.corners(KRadius.md)),
              autofocus: action.autofocus,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: mobile
                      ? KLayout.minTarget + KSpace.x2
                      : KLayout.minTarget,
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: KSpace.x4 + edges.contentExtra,
                    vertical: KSpace.x2,
                  ),
                  child: Row(
                    children: [
                      action.leading ??
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: KRadius.xs,
                            ),
                            child: SizedBox.square(
                              dimension: _tile,
                              child: Icon(
                                KIcons.add,
                                size: KIconSize.md,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                      const KGap(KSpace.x4),
                      Expanded(
                        child: DefaultTextStyle.merge(
                          style: Theme.of(context).textTheme.bodyLarge,
                          child: action.title,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button label replaced by a small progress ring, at the label's size so
/// the button does not change width while it works. The label stays in the
/// semantics tree (the ring is not).
class BusyButtonLabel extends StatelessWidget {
  const BusyButtonLabel({super.key, required this.label});

  final String label;

  static const double _ring = KIconSize.xs;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          maintainSemantics: true,
          child: Text(label),
        ),
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: _ring,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Theme.of(context).colorScheme.onPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Title and optional subtitle above the rows of a multi picker.
class MultiSelectionHeader extends StatelessWidget {
  final bool compact;
  const MultiSelectionHeader({
    super.key,
    this.compact = false,
    this.busy = false,
    required this.title,
    this.subtitle,
  });

  /// A write runs: the close button is off.
  final bool busy;
  final Widget title;
  final Widget? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x4,
            KSpace.x6,
            KSpace.x1,
          ),
          child: kModalTitleRow(
            context,
            DefaultTextStyle.merge(
              style: pickerTitleStyle(textTheme, compact: compact),
              child: title,
            ),
            compact: compact,
            busy: busy,
          ),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x6,
              0,
              KSpace.x6,
              KSpace.x2,
            ),
            child: DefaultTextStyle.merge(
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              child: subtitle!,
            ),
          ),
      ],
    );
  }
}
