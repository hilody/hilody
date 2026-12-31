import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/text/text_fold.dart';
import '../../domain/conversation/parts.dart';
import '../../domain/variables/chip_ref.dart';
import 'chip_labels.dart';

/// The second line of a row: what [chip] is now.
String mentionLine(AppLocalizations l10n, ChipPart chip) {
  final label = chip.label ?? '';
  return switch (chip.kind) {
    ChipKind.nowPlaying =>
      label.isEmpty
          ? l10n.aiChatChipNowPlaying
          : l10n.aiChatMentionNowPlaying(label),
    ChipKind.songs => l10n.aiChatMentionSelected(
      songsChipTotal(label) ?? chip.tracks.length,
    ),
    ChipKind.album => l10n.aiChatMentionAlbum,
    ChipKind.artist => l10n.aiChatMentionArtist,
    ChipKind.genre => l10n.aiChatMentionGenre,
    ChipKind.language => l10n.aiChatMentionLanguage,
    ChipKind.playlist => l10n.aiChatMentionPlaylist,
    ChipKind.song => chipLabel(l10n, chip),
  };
}

/// The [offers] "@[query]" lists, by name or second line. A name is also tried
/// without its "w": a Telex keyboard turns "now" into "nơ".
List<ChipPart> mentionMatches(
  AppLocalizations l10n,
  List<ChipPart> offers,
  String Function(ChipPart chip) nameOf,
  String query,
) => [
  for (final chip in offers)
    if (foldedContains(nameOf(chip), query) ||
        foldedContains(mentionLine(l10n, chip), query) ||
        foldedContains(nameOf(chip).replaceAll('w', ''), query))
      chip,
];

/// The "@" list above the message box: what the message can bring along, each
/// under the name the text would get.
class MentionList extends StatelessWidget {
  const MentionList({
    super.key,
    required this.query,
    required this.items,
    required this.nameOf,
    required this.selected,
    required this.onChoose,
  });

  final String query;
  final List<ChipPart> items;
  final String Function(ChipPart chip) nameOf;
  final int? selected;
  final ValueChanged<ChipPart> onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KSuggestionList<ChipPart>(
      semanticLabel: l10n.aiChatMentionListLabel,
      title: query.isEmpty
          ? l10n.aiChatMentionListTitle
          : l10n.aiChatMentionListTitleQuery(query),
      keyHint: l10n.aiChatSkillKeyHint,
      emptyText: l10n.aiChatMentionEmpty,
      selected: selected,
      onChoose: onChoose,
      items: [
        for (final chip in items)
          KSuggestion(
            value: chip,
            title: nameOf(chip),
            subtitle: mentionLine(l10n, chip),
            icon: chipIcon(chip.kind),
          ),
      ],
    );
  }
}
