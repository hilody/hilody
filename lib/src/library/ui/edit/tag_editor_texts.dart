import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../domain/tags/track_edits.dart';
import '../../domain/browse/language_names.dart';
import '../../domain/tags/tag_editor.dart';
import '../../domain/tags/track_edit_op.dart';

/// A language as the screen writes it.
String tagLanguageName(AppLocalizations l10n, String code) {
  if (code == 'zxx') return l10n.tagEditLangNone;
  final names = languageNameOf(code);
  if (names == null) return code;
  return l10n.localeName.startsWith('vi') ? names.vi : names.en;
}

/// The name a song's source kind goes by next to the account's own name.
String tagSourceKindName(BuildContext context, String kind) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(extensionRegistryProvider).cloudSource(kind)?.shortName(context) ??
    kind;

/// File name; a song without one (plugin, Subsonic) goes by its title.
String tagSongName(EditorSong s) =>
    s.hasFileName ? s.relPath.split('/').last : s.info.title;

/// Why songs were left out, as one line; null when none was.
String? tagSkippedLine(AppLocalizations l10n, Iterable<TrackEditSkip> skipped) {
  if (skipped.isEmpty) return null;
  int count(TrackEditSkip kind) => skipped.where((s) => s == kind).length;
  final reasons = [
    if (count(.missing) case final n when n > 0) l10n.tagEditSkipMissing(n),
    if (count(.notInLibrary) case final n when n > 0)
      l10n.tagEditSkipOutside(n),
    if (count(.gone) case final n when n > 0) l10n.tagEditSkipGone(n),
    if (count(.unreadableEdits) case final n when n > 0)
      l10n.tagEditSkipUnreadable(n),
  ];
  return l10n.tagEditSkipped(skipped.length, reasons.join(', '));
}

/// The name of a field a lookup fills; a number and its total share one.
String tagFillFieldName(AppLocalizations l10n, TrackEditField f) => switch (f) {
  .title => l10n.tagEditFieldTitle,
  .artist => l10n.tagEditFieldArtist,
  .album => l10n.tagEditFieldAlbum,
  .albumArtist => l10n.tagEditFieldAlbumArtist,
  .releaseDate => l10n.tagEditFieldYear,
  .trackNo || .trackTotal => l10n.tagEditFieldTrack,
  .discNo || .discTotal => l10n.tagEditFieldDisc,
  // A lookup never fills the others.
  _ => f.name,
};
