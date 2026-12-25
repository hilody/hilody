import 'package:flutter/services.dart' show KeyRepeatEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../layout/large_text.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';
import 'k_gap.dart';
import 'k_modal_title.dart';
import 'picker_frame.dart';
import 'selection_picker.dart';

final _activationKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.gameButtonA,
};

/// The button in the header of a multi picker, e.g. "+ Playlist mới…".
/// [onPressed] may return a new option, which is listed above the others and
/// selected.
class MultiSelectionAction<T> {
  const MultiSelectionAction({
    required this.title,
    required this.onPressed,
    this.autofocus = false,
  });

  final Widget title;

  /// The button takes focus when the picker opens. Ask for it only when a key
  /// opened the picker: a mouse open would show the focus ink too.
  final bool autofocus;

  final Future<SelectionOption<T>?> Function(BuildContext context) onPressed;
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

/// Title and optional subtitle above the rows of a multi picker, with the
/// optional [action] button at their right (below them for large text).
class MultiSelectionHeader extends StatelessWidget {
  final bool compact;
  const MultiSelectionHeader({
    super.key,
    this.compact = false,
    this.busy = false,
    required this.title,
    this.subtitle,
    this.action,
    this.onAction,
  });

  /// A write runs: the close button is off.
  final bool busy;
  final Widget title;
  final Widget? subtitle;
  final MultiSelectionAction<Object?>? action;

  /// Null turns the [action] button off.
  final VoidCallback? onAction;

  /// Narrower than this per unit of text scale, the button does not fit beside
  /// the title (a 360 dp phone from about ×1.2).
  static const double _minInlineWidth = 300;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final heading = DefaultTextStyle.merge(
      style: pickerTitleStyle(textTheme, compact: compact),
      child: title,
    );
    final caption = subtitle == null
        ? null
        : DefaultTextStyle.merge(
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            child: subtitle!,
          );
    if (action != null) return _withAction(context, heading, caption);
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
          child: kModalTitleRow(context, heading, compact: compact, busy: busy),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x6,
              0,
              KSpace.x6,
              KSpace.x2,
            ),
            child: caption,
          ),
      ],
    );
  }

  Widget _withAction(BuildContext context, Widget heading, Widget? caption) {
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Two lines at most: the button shares the fixed height of a dialog.
        DefaultTextStyle.merge(
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          child: heading,
        ),
        ?caption,
      ],
    );
    // The key that opened the picker may still be down: only a new press
    // activates the button.
    final button = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) =>
          event is KeyRepeatEvent && _activationKeys.contains(event.logicalKey)
          ? KeyEventResult.handled
          : KeyEventResult.ignored,
      child: FilledButton.tonalIcon(
        autofocus: action!.autofocus,
        onPressed: onAction,
        icon: const Icon(KIcons.add),
        label: action!.title,
      ),
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x4,
        KSpace.x6,
        KSpace.x2,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked =
              isLargeText(context) ||
              constraints.maxWidth + 2 * KSpace.x6 < _minInlineWidth * scale;
          final row = kModalTitleRow(
            context,
            stacked
                ? column
                : Row(
                    children: [
                      Expanded(child: column),
                      const KGap(KSpace.x3),
                      button,
                    ],
                  ),
            compact: compact,
            busy: busy,
          );
          if (!stacked) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              const KGap(KSpace.x2),
              Align(alignment: AlignmentDirectional.centerStart, child: button),
            ],
          );
        },
      ),
    );
  }
}
