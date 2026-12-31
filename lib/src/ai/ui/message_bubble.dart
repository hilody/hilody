import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/conversation/parts.dart';
import '../state/chat_view/message_view.dart';
import 'composer/chip_labels.dart';
import 'message_time.dart';

/// A message of the user: the bubble on the right, the chips it was sent with
/// under it, and the footer (time, copy).
class UserMessage extends StatelessWidget {
  const UserMessage({super.key, required this.item});

  final ChatUserItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = messageText(item.message);
    final parts = item.message.parts;
    // A chip whose data the text names is drawn there, not under the bubble.
    final chips = [
      for (final (i, p) in parts.indexed)
        if (p is ChipPart &&
            !(i + 1 < parts.length && _isMention(parts[i + 1])))
          p,
    ];
    final skill = skillOf(item.message.parts);
    return MessageHoverScope(
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: FractionallySizedBox(
          widthFactor: 0.86,
          alignment: AlignmentDirectional.centerEnd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: Radius.circular(20),
                    topEnd: Radius.circular(20),
                    bottomStart: Radius.circular(20),
                    bottomEnd: Radius.circular(6),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.x3 + 2,
                    vertical: KSpace.x2 + 2,
                  ),
                  child: _BubbleText(
                    parts: item.message.parts,
                    style: Theme.of(context).textTheme.bodyLarge
                        ?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                ),
              ),
              if (chips.isNotEmpty || skill != null)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.x1),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: KSpace.x1,
                    runSpacing: KSpace.x1,
                    children: [
                      if (skill != null)
                        _SentChip(
                          icon: KIcons.skillSlash,
                          label: skill.name,
                          color: scheme.tertiaryContainer,
                          ink: scheme.onTertiaryContainer,
                        ),
                      for (final c in chips)
                        _SentChip(
                          icon: chipIcon(c.kind),
                          label: chipLabel(AppLocalizations.of(context), c),
                          color: scheme.secondaryContainer,
                          ink: scheme.onSecondaryContainer,
                        ),
                    ],
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MessageTime(at: item.message.createdAt),
                  MessageCopyButton(text: text),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The data of a chip the text names: it has a display and no variable (every
/// stored variable value has both).
bool _isMention(AiPart part) =>
    part is DataPart && part.variable == null && part.display != null;

/// The words of a sent message with each filled variable shown as its value
/// (or as its `{{name}}` marker when only the name is known): dotted underline,
/// tooltip = `{{name}}`. A named chip is bold on a tint; the playing song and a
/// selection carry the chip's label as a tooltip. A data part with no name to
/// show (older messages, chips) is not drawn. Same text as [messageText], which
/// copy uses.
class _BubbleText extends StatelessWidget {
  const _BubbleText({required this.parts, required this.style});

  final List<AiPart> parts;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    final mention = style?.copyWith(
      fontWeight: FontWeight.w600,
      backgroundColor: Theme.of(context).colorScheme.onPrimaryContainer
          .withValues(alpha: 0.12),
    );
    // Name -> chip: a later mention has no chip of its own before it.
    final named = <String, ChipPart>{};
    AiPart? before;
    for (final p in parts) {
      final chip = before;
      before = p;
      switch (p) {
        case TextPart():
          spans.add(TextSpan(text: p.text));
        case DataPart(:final variable?) when dataPartShown(p) != null:
          spans.add(
            _tipped(
              dataPartShown(p)!,
              '{{$variable}}',
              style?.copyWith(
                decoration: TextDecoration.underline,
                decorationStyle: TextDecorationStyle.dotted,
              ),
            ),
          );
        case DataPart(:final display?):
          if (chip is ChipPart) named[display] = chip;
          spans.add(switch (named[display]) {
            final ChipPart c
                when c.kind == ChipKind.nowPlaying ||
                    c.kind == ChipKind.songs =>
              _tipped(
                display,
                chipLabel(AppLocalizations.of(context), c),
                mention,
              ),
            // Plain text spans, so a long name wraps.
            _ => TextSpan(text: display, style: mention),
          });
        default:
      }
    }
    return Text.rich(TextSpan(children: spans), style: style);
  }

  InlineSpan _tipped(String text, String tip, TextStyle? style) => WidgetSpan(
    alignment: PlaceholderAlignment.baseline,
    baseline: TextBaseline.alphabetic,
    // The text is read as part of the sentence; the tooltip would add an
    // extra label.
    child: Tooltip(
      message: tip,
      excludeFromSemantics: true,
      // The `WidgetSpan` already follows the text size.
      child: MediaQuery.withNoTextScaling(child: Text(text, style: style)),
    ),
  );
}

/// What a message was sent with (its skill, a chip): small, tonal, not
/// interactive.
class _SentChip extends StatelessWidget {
  const _SentChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.ink,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: KRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x2,
          vertical: KSpace.x1,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: KIconSize.xs, color: ink),
            const SizedBox(width: KSpace.x1),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
