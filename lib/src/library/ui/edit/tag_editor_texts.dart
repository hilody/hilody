import '../../../../l10n/gen/app_localizations.dart';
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
String tagSourceKindName(String kind) => switch (kind) {
  'webdav' => 'WebDAV',
  'subsonic' => 'Subsonic',
  'jellyfin' => 'Jellyfin',
  's3' => 'S3',
  'gdrive' => 'Google Drive',
  'onedrive' => 'OneDrive',
  'dropbox' => 'Dropbox',
  _ => kind,
};

/// File name; a plugin song has none, so its title.
String tagSongName(EditorSong s) =>
    s.type == .plugin ? s.info.title : s.relPath.split('/').last;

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
