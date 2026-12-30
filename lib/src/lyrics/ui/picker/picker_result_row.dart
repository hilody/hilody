import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/covers/song_source_cover.dart';
import '../../../library/ui/duration_delta_label.dart';
import '../../domain/lyrics.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../lyrics_plain_rows.dart';
import '../online/online_labels.dart';
import 'picker_result_detail.dart';

/// One search result of the picker: the cover with the source's icon, the kind
/// label ("Karaoke" / "Đồng bộ" / "Thường") before the title, the album and the
/// line "4:12 −2 s · artist" (the length first, so a long artist never cuts the
/// difference).
///
/// On the desktop list it is a single-choice row ([selected] shows the tint);
/// on the touch shells it is a plain row with a `›` that opens the preview
/// page, where nothing is chosen.
class PickerResultRow extends StatelessWidget {
  const PickerResultRow({
    super.key,
    required this.candidate,
    required this.sourceName,
    required this.songDuration,
    required this.selected,
    required this.onTap,
  });

  final LyricsCandidate candidate;
  final String sourceName;
  final Duration? songDuration;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cover = SongSourceCover(
      sourceId: candidate.providerId,
      sourceName: sourceName,
      artworks: [
        if (candidate.artworkUrl case final url?)
          (sourceId: candidate.providerId, url: url),
      ],
    );
    final title = _Title(title: candidate.title, body: candidate.body);
    final wraps = wrapsDetails(context);
    final detail = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (candidate.album case final album? when album.trim().isNotEmpty)
          Text(
            album,
            maxLines: wraps ? null : 2,
            overflow: wraps ? null : TextOverflow.ellipsis,
          ),
        PickerResultDetail(
          candidate: candidate,
          songDuration: songDuration,
          maxLines: wraps ? null : 1,
        ),
      ],
    );
    if (FormFactor.of(context) == FormFactor.desktop) {
      return SelectionRow(
        leading: cover,
        title: title,
        subtitle: detail,
        selected: selected,
        alikeOptions: true,
        onTap: onTap,
      );
    }
    return LyricsPlainRows(
      child: KListRow(
        leading: cover,
        title: title,
        subtitle: detail,
        trailing: Icon(
          KIcons.chevronRight,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// The kind label, then the title, so a long title never hides or pushes away
/// the label.
class _Title extends StatelessWidget {
  const _Title({required this.title, required this.body});

  final String title;

  /// Null when the search did not answer with the lyrics: a result of a
  /// two-step source shows no kind until they are fetched.
  final LyricsBody? body;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Text.rich(
      TextSpan(
        children: [
          if (body case final body?) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              // The paragraph already scales its inline boxes.
              child: MediaQuery.withNoTextScaling(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: KSpace.x2),
                  child: KChip.tag(
                    tone: switch (body.kind) {
                      LyricsKind.karaoke => KTagTone.primary,
                      LyricsKind.synced => KTagTone.highlight,
                      LyricsKind.plain => KTagTone.muted,
                    },
                    label: Text(onlineBodyKindLabel(l10n, body)),
                  ),
                ),
              ),
            ),
          ],
          TextSpan(text: title),
        ],
      ),
    );
  }
}
