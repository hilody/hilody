import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/covers/source_mark.dart';
import '../../domain/lyrics.dart';
import '../../domain/online/lyrics_candidate.dart';
import '../lyrics_plain_rows.dart';
import '../online/online_labels.dart';
import '../online/online_source_providers.dart';
import 'picker_result_detail.dart';

/// One search result of the picker: the source's picture, the title with its
/// kind label ("Karaoke" / "Đồng bộ" / "Thường") and the detail line "4:12 −2 s · artist · album" (the length
/// first, so a long artist or album never cuts the difference).
///
/// On the desktop list it is a single-choice row ([selected] shows the tint);
/// on the touch shells it is a plain row with a `›` that opens the preview
/// page, where nothing is chosen.
class PickerResultRow extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final avatar = SourceMark.plugin(
      candidate.providerId,
      sourceName,
      size: KIconSize.md,
      removed: ref.watch(onlineSourceRemovedProvider(candidate.providerId)),
    );
    final title = _Title(title: candidate.title, body: candidate.body);
    final detail = PickerResultDetail(
      candidate: candidate,
      songDuration: songDuration,
    );
    if (FormFactor.of(context) == FormFactor.desktop) {
      return SelectionRow(
        leading: avatar,
        title: title,
        subtitle: detail,
        selected: selected,
        onTap: onTap,
      );
    }
    return LyricsPlainRows(
      child: KListRow(
        leading: avatar,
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

class _Title extends StatelessWidget {
  const _Title({required this.title, required this.body});

  final String title;

  /// Null when the search did not answer with the lyrics: a result of a
  /// two-step source shows no kind until they are fetched.
  final LyricsBody? body;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Wrap(
      spacing: KSpace.x2,
      runSpacing: KSpace.x1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(title),
        if (body case final body?)
          KChip.tag(
            tone: switch (body.kind) {
              LyricsKind.karaoke => KTagTone.primary,
              LyricsKind.synced => KTagTone.highlight,
              LyricsKind.plain => KTagTone.muted,
            },
            label: Text(onlineBodyKindLabel(l10n, body)),
          ),
      ],
    );
  }
}
