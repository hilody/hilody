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
    final chips = item.message.parts.whereType<ChipPart>().toList();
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

/// The words of a sent message with each filled variable shown as its value
/// (or as its `{{name}}` marker when only the name is known): dotted underline,
/// tooltip = `{{name}}`. A data part with neither (older messages, chips) is
/// not drawn. Same text as [messageText], which copy uses.
class _BubbleText extends StatelessWidget {
  const _BubbleText({required this.parts, required this.style});

  final List<AiPart> parts;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final spans = <InlineSpan>[];
    for (final p in parts) {
      switch (p) {
        case TextPart():
          spans.add(TextSpan(text: p.text));
        case DataPart(:final variable?) when dataPartShown(p) != null:
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              // The value is read as part of the sentence; the tooltip would
              // add "{{name}}" as an extra label.
              child: Tooltip(
                message: '{{$variable}}',
                excludeFromSemantics: true,
                // The `WidgetSpan` already follows the text size.
                child: MediaQuery.withNoTextScaling(
                  child: Text(
                    dataPartShown(p)!,
                    style: style?.copyWith(
                      decoration: TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dotted,
                    ),
                  ),
                ),
              ),
            ),
          );
        case DataPart(:final display?):
          spans.add(TextSpan(text: display));
        default:
      }
    }
    return Text.rich(TextSpan(children: spans), style: style);
  }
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
