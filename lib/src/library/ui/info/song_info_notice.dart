import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/info/song_details.dart';
import 'song_info_row_helpers.dart' show infoText;
import 'song_info_source_specs.dart';
import 'song_info_formats.dart';
import '../../../foundation/path/posix_path.dart';

/// The one notice above the groups; the order is the priority.
enum SongInfoNoticeKind { sourceGone, fileMissing, scanError, fewTags }

/// Which notice [d] gets, if any: a removed plugin of an online song beats a
/// missing file, which beats a tag read error, which beats a file with almost
/// no tags (no artist, album, genre or year and a title equal to the file name
/// without its extension). A locked source gets none.
SongInfoNoticeKind? songInfoNoticeKind(
  SongDetails d, {
  SongInfoOnline online = const SongInfoOnline(),
}) {
  if (d.remote != null && online.removed) return SongInfoNoticeKind.sourceGone;
  if (d.status == SongFileStatus.missing) return SongInfoNoticeKind.fileMissing;
  final error = d.scanError;
  if (error != null && error.trim().isNotEmpty) {
    return SongInfoNoticeKind.scanError;
  }
  final path = d.path;
  final bare =
      d.artists.isEmpty &&
      (d.album ?? '').trim().isEmpty &&
      (d.genre ?? '').trim().isEmpty &&
      d.year == null;
  if (bare && path != null && d.title == fileStemOf(path)) {
    return SongInfoNoticeKind.fewTags;
  }
  return null;
}

/// [songInfoNoticeKind] drawn as a `KInlineNotice` (no button: tags are
/// edited from the song menu).
class SongInfoNotice extends StatelessWidget {
  const SongInfoNotice({
    super.key,
    required this.details,
    this.online = const SongInfoOnline(),
  });

  final SongDetails details;
  final SongInfoOnline online;

  @override
  Widget build(BuildContext context) {
    final kind = songInfoNoticeKind(details, online: online);
    if (kind == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final since = details.missingSince;
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x3),
      child: switch (kind) {
        SongInfoNoticeKind.sourceGone => _sourceGone(l10n),
        SongInfoNoticeKind.fileMissing => KInlineNotice(
          icon: KIcons.noMedia,
          tone: KInlineNoticeTone.error,
          title: l10n.libraryInfoMissingTitle,
          message: since == null
              ? l10n.libraryInfoMissingBodyNoDate
              : l10n.libraryInfoMissingBody(
                  formatInfoDate(since, l10n.localeName),
                ),
        ),
        SongInfoNoticeKind.scanError => KInlineNotice(
          icon: KIcons.warning,
          tone: KInlineNoticeTone.error,
          title: l10n.libraryInfoScanErrorTitle,
          message: l10n.libraryInfoScanErrorBody,
        ),
        SongInfoNoticeKind.fewTags => KInlineNotice(
          icon: KIcons.info,
          title: l10n.libraryInfoTaglessTitle,
          message: l10n.libraryInfoTaglessBody,
        ),
      },
    );
  }

  /// "Plugin X đã gỡ" and what stays. The reinstall sentence only where a
  /// reinstall brings the songs back; a plugin of no known name reads
  /// naturally without it.
  Widget _sourceGone(AppLocalizations l10n) {
    final name = infoText(online.sourceName);
    final saved = l10n.libraryInfoSourceGoneBody;
    final again = !online.returnsOnReinstall
        ? null
        : name == null
        ? l10n.libraryInfoSourceGoneReinstallBare
        : l10n.libraryInfoSourceGoneReinstall(name);
    return KInlineNotice(
      icon: KIcons.extension,
      tone: KInlineNoticeTone.error,
      title: name == null
          ? l10n.libraryRowPluginGone
          : l10n.libraryInfoSourceGoneTitle(name),
      message: again == null ? saved : '$saved $again',
    );
  }
}
