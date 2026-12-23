import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import 'k_dependent_rows.dart';
import 'setup_row_frame.dart' show SetupRowSlot;
import '../k_help_icon.dart';
import '../k_label_value_bar.dart';
import 'setup_section_pulse.dart';

/// A group of a setup page: a heading, an optional caption and a rounded
/// tonal card holding [children] (rows). Rows are separated by space and
/// their own height, never by lines.
class SetupSection extends StatelessWidget {
  const SetupSection({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.card = true,
    this.hint,
    this.hintTooltip,
    this.hintTitle,
    this.action,
    this.inlineAction = false,
    this.headingGap = KSpace.x2,
  }) : assert(
         hint == null || hintTooltip != null,
         'a hint needs the accessible name of its icon',
       );

  final Widget title;
  final Widget? subtitle;
  final List<Widget> children;

  /// A note about the whole section, shown behind an ⓘ after the title and
  /// read as the section's description. Only Settings sections use it.
  final String? hint;

  /// Accessible name of the ⓘ button; required with [hint].
  final String? hintTooltip;

  /// Heading of the sheet / panel a long [hint] opens in.
  final String? hintTitle;

  /// A button beside the title (for example "Cập nhật tất cả"). From 1.5x
  /// text scale it moves under the title when both do not fit on one line,
  /// unless [inlineAction] is set.
  final Widget? action;

  /// Keeps [action] beside the title at every text scale (an icon button
  /// that must not move the heading row).
  final bool inlineAction;

  /// From this text scale [action] drops under the title rather than squeeze
  /// it.
  static const double _stackScale = 1.5;

  /// False when [children] bring their own card (the permission card).
  final bool card;

  /// Vertical space between the heading row (or [subtitle]) and [children].
  final double headingGap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final stacked =
        action != null &&
        !inlineAction &&
        MediaQuery.textScalerOf(context).scale(14) / 14 >= _stackScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
          child: _heading(context, stacked),
        ),
        if (subtitle != null) ...[
          const KGap(KSpace.x1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
            child: DefaultTextStyle.merge(
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              child: subtitle!,
            ),
          ),
        ],
        if (headingGap > 0) KGap(headingGap),
        if (card)
          _pulsing(context, SetupCard(children: children))
        else
          ...children,
      ],
    );
  }

  /// Wraps the card in the pulse border when a [SetupSectionPulse] is above.
  Widget _pulsing(BuildContext context, Widget cardWidget) {
    final animation = SetupSectionPulse.maybeOf(context);
    if (animation == null) return cardWidget;
    return SetupCardPulse(
      animation: animation,
      radius: KRadius.lg,
      child: cardWidget,
    );
  }

  Widget _heading(BuildContext context, bool stacked) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final titleRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            hint: hint,
            child: DefaultTextStyle.merge(
              style: textTheme.titleSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
              child: title,
            ),
          ),
        ),
        if (hint != null)
          KHelpIcon(message: hint!, tooltip: hintTooltip!, title: hintTitle),
      ],
    );
    if (action == null) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: titleRow,
      );
    }
    if (!stacked) {
      return Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: titleRow,
            ),
          ),
          action!,
        ],
      );
    }
    return KLabelValueBar(
      spacing: 0,
      label: titleRow,
      valueAtEnd: true,
      // Large text needs the room more than the padding does.
      value: TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
          ).merge(TextButtonTheme.of(context).style),
        ),
        child: action!,
      ),
    );
  }
}

/// [children] each in a [SetupRowSlot]: first / last follow what is shown, so
/// a [KDependentRows] that is hidden does not count, and its keys carry over
/// so keyed rows keep their state when siblings come and go.
List<Widget> _slotted(List<Widget> children) {
  // Indices, not identity: the same const widget may appear twice.
  final shown = [
    for (var i = 0; i < children.length; i++)
      if (!(children[i] is KDependentRows &&
          !(children[i] as KDependentRows).visible))
        i,
  ];
  return [
    for (var i = 0; i < children.length; i++)
      SetupRowSlot(
        key: children[i].key == null ? null : ValueKey(children[i].key),
        first: shown.isNotEmpty && i == shown.first,
        last: shown.isNotEmpty && i == shown.last,
        child: children[i],
      ),
  ];
}

/// The tonal rounded card of a setup page holding [children] (rows): the card
/// of a [SetupSection], also used alone for a group of rows without a title.
class SetupCard extends StatelessWidget {
  const SetupCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: KShape.of(KRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _slotted(children),
      ),
    );
  }
}
