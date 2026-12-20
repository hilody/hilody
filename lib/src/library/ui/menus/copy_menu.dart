import 'package:flutter/foundation.dart' show ValueListenable, VoidCallback;
import 'package:flutter/widgets.dart' show IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'menu_model.dart';

/// State of an asynchronously fetched link field in the Copy sub-page.
sealed class CopyLinkState {
  const CopyLinkState();
}

/// Link is still being fetched (≤ 3 s): shows a single-line skeleton bar and
/// "Link {source} · đang lấy…" without jumping when the URL arrives.
final class CopyLinkLoading extends CopyLinkState {
  const CopyLinkLoading();
}

/// Link is ready to copy.
final class CopyLinkReady extends CopyLinkState {
  const CopyLinkReady(this.url);
  final String url;
}

/// Fetch ended with no link available.
final class CopyLinkUnavailable extends CopyLinkState {
  const CopyLinkUnavailable();
}

/// Stateless projection of a [ValueListenable] so pure builders never allocate
/// undisposed notifiers.
class _DerivedListenable<S, T> implements ValueListenable<T> {
  const _DerivedListenable(this._source, this._map);

  final ValueListenable<S> _source;
  final T Function(S) _map;

  @override
  T get value => _map(_source.value);

  @override
  void addListener(VoidCallback listener) => _source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _source.removeListener(listener);
}

/// Semantic kind of one copyable field in the "Sao chép" row / sub-page.
enum CopyFieldKind {
  artistTitle,
  title,
  artist,
  album,
  filePath,
  folderPath,
  path,
  link,
  albumName,
  artistAlbum,
  artistName,
  playlistName,
  folderName,
  genreName,
  languageName,
  composerName,
}

/// One copyable value shown in "Sao chép".
class CopyField {
  const CopyField({
    required this.kind,
    required this.value,
    this.sourceName,
    this.customAction,
    this.loading = false,
    this.liveLink,
  });

  final CopyFieldKind kind;
  final String value;

  /// Source name for [CopyFieldKind.link] (e.g. "YouTube" -> "Link YouTube").
  final String? sourceName;

  /// Optional override when copying needs a custom action instead of
  /// `MenuAction.copy(value)`.
  final MenuAction? customAction;

  /// True when the link value is still being fetched (≤ 3 s) and no stored URL
  /// is available yet.
  final bool loading;

  /// Optional live link state when a fetch is still in flight while the menu is
  /// open, updating the row in place without changing its height.
  final ValueListenable<CopyLinkState>? liveLink;

  bool get _hasContent {
    final live = liveLink;
    if (live != null) return live.value is! CopyLinkUnavailable;
    return loading || value.trim().isNotEmpty;
  }
}

/// Output of [buildCopyRow]: the root row (null when 0 fields) and optional
/// sub-page (non-null when ≥ 2 fields).
class CopyRowResult {
  const CopyRowResult(this.row, [this.page]);

  final MenuItemSpec? row;
  final MenuPageSpec? page;
}

/// Builds the "Sao chép" row and its optional sub-page from [fields].
///
/// Empty values are dropped:
/// - 0 fields: null (e.g. multi-select menu).
/// - 1 field: direct copy row (`"Sao chép <type>"`, subtitle = value).
/// - ≥ 2 fields: "Sao chép ›" with a summary of non-compound field kinds,
///   opening a sub-page where each row's title is the exact value copied and
///   subtitle is its field type.
CopyRowResult buildCopyRow(AppLocalizations l10n, List<CopyField> fields) {
  final valid = [
    for (final f in fields)
      if (f._hasContent) f,
  ];
  if (valid.isEmpty) return const CopyRowResult(null);
  if (valid.length == 1 &&
      !valid.single.loading &&
      valid.single.liveLink == null) {
    final only = valid.single;
    final label = _fieldLabel(l10n, only);
    return CopyRowResult(
      MenuItemSpec(
        MenuItemId.copy,
        icon: _iconOf(only.kind),
        title: l10n.libraryMenuCopyItem(label.toLowerCase()),
        subtitle: only.value,
        action: only.customAction ?? MenuAction.copy(only.value),
      ),
    );
  }
  final seen = <String>{};
  final summaryParts = <String>[];
  for (final f in valid) {
    final part = _summaryLabel(l10n, f.kind);
    if (part != null && seen.add(part)) {
      summaryParts.add(part);
    }
  }
  final row = MenuItemSpec(
    MenuItemId.copy,
    icon: KIcons.copy,
    title: l10n.libraryMenuCopy,
    subtitle: summaryParts.join(' · '),
    page: copyPageKey,
  );
  final page = MenuPageSpec(
    title: l10n.libraryMenuCopy,
    groups: [
      [for (final (i, f) in valid.indexed) _copyPageRow(l10n, f, i)],
    ],
  );
  return CopyRowResult(row, page);
}

MenuItemSpec _copyPageRow(AppLocalizations l10n, CopyField f, int index) {
  final live = f.liveLink;
  if (live != null) {
    final current = live.value;
    final initialTitle = current is CopyLinkReady ? current.url : '';
    final initialSub = current is CopyLinkLoading
        ? _linkLoadingLabel(l10n, f.sourceName)
        : _fieldLabel(l10n, f);
    return MenuItemSpec(
      MenuItemId.copy,
      key: ('copy', f.kind, index),
      icon: _iconOf(f.kind),
      title: initialTitle,
      subtitle: initialSub,
      loading: current is CopyLinkLoading,
      liveLoading: _DerivedListenable(live, (s) => s is CopyLinkLoading),
      liveTitle: _DerivedListenable(
        live,
        (s) => s is CopyLinkReady ? s.url : '',
      ),
      liveSubtitle: _DerivedListenable(
        live,
        (s) => s is CopyLinkLoading
            ? _linkLoadingLabel(l10n, f.sourceName)
            : _fieldLabel(l10n, f),
      ),
      action:
          f.customAction ??
          MenuAction.copyLive(
            () => switch (live.value) {
              CopyLinkReady(:final url) => url,
              _ => null,
            },
          ),
    );
  }
  if (f.loading) {
    return MenuItemSpec(
      MenuItemId.copy,
      key: ('copy', f.kind, index),
      icon: _iconOf(f.kind),
      title: '',
      subtitle: _linkLoadingLabel(l10n, f.sourceName),
      loading: true,
    );
  }
  return MenuItemSpec(
    MenuItemId.copy,
    key: ('copy', f.kind, index),
    icon: _iconOf(f.kind),
    title: f.value,
    subtitle: _fieldLabel(l10n, f),
    action: f.customAction ?? MenuAction.copy(f.value),
  );
}

String _linkLoadingLabel(AppLocalizations l10n, String? sourceName) =>
    sourceName != null && sourceName.isNotEmpty
    ? l10n.libraryMenuCopyFieldLinkLoading(sourceName)
    : l10n.libraryMenuCopyFieldLinkLoadingGeneric;

/// Standard copy fields for a song: Artist – Title (omitted for cloud songs
/// via [includeArtistTitle]: false), Title, Artist, Album, and either File path
/// (local) or Link <source> (online plugin, with optional loading state).
List<CopyField> songCopyFields({
  required String title,
  String? artist,
  String? album,
  String? filePath,
  String? webLink,
  String? sourceName,
  bool includeArtistTitle = true,
  bool webLinkLoading = false,
  ValueListenable<CopyLinkState>? liveWebLink,
}) {
  final t = title.trim();
  final a = artist?.trim();
  final al = album?.trim();
  final fp = filePath?.trim();
  final url = webLink?.trim();
  return [
    if (includeArtistTitle && a != null && a.isNotEmpty && t.isNotEmpty)
      CopyField(kind: CopyFieldKind.artistTitle, value: '$a – $t'),
    if (t.isNotEmpty) CopyField(kind: CopyFieldKind.title, value: t),
    if (a != null && a.isNotEmpty)
      CopyField(kind: CopyFieldKind.artist, value: a),
    if (al != null && al.isNotEmpty)
      CopyField(kind: CopyFieldKind.album, value: al),
    if (fp != null && fp.isNotEmpty)
      CopyField(kind: CopyFieldKind.filePath, value: fp),
    if (url != null && url.isNotEmpty)
      CopyField(kind: CopyFieldKind.link, value: url, sourceName: sourceName)
    else if (liveWebLink != null && liveWebLink.value is! CopyLinkUnavailable)
      CopyField(
        kind: CopyFieldKind.link,
        value: '',
        sourceName: sourceName,
        liveLink: liveWebLink,
      )
    else if (webLinkLoading)
      CopyField(
        kind: CopyFieldKind.link,
        value: '',
        sourceName: sourceName,
        loading: true,
      ),
  ];
}

/// Standard copy fields for an album: Album name, Artist, Artist – Album, and
/// Folder path (only when the album resides in a single folder).
List<CopyField> albumCopyFields({
  required String title,
  String? artist,
  String? singleFolderPath,
}) {
  final t = title.trim();
  final a = artist?.trim();
  final fp = singleFolderPath?.trim();
  return [
    if (t.isNotEmpty) CopyField(kind: CopyFieldKind.albumName, value: t),
    if (a != null && a.isNotEmpty)
      CopyField(kind: CopyFieldKind.artist, value: a),
    if (a != null && a.isNotEmpty && t.isNotEmpty)
      CopyField(kind: CopyFieldKind.artistAlbum, value: '$a – $t'),
    if (fp != null && fp.isNotEmpty)
      CopyField(kind: CopyFieldKind.folderPath, value: fp),
  ];
}

/// Standard copy fields for a folder: Folder name, Path.
List<CopyField> folderCopyFields({required String name, required String path}) {
  final n = name.trim();
  final p = path.trim();
  return [
    if (n.isNotEmpty) CopyField(kind: CopyFieldKind.folderName, value: n),
    if (p.isNotEmpty) CopyField(kind: CopyFieldKind.path, value: p),
  ];
}

IconData _iconOf(CopyFieldKind kind) => switch (kind) {
  CopyFieldKind.artistTitle || CopyFieldKind.artistAlbum => KIcons.copy,
  CopyFieldKind.title => KIcons.songs,
  CopyFieldKind.artist ||
  CopyFieldKind.artistName ||
  CopyFieldKind.composerName => KIcons.artists,
  CopyFieldKind.album || CopyFieldKind.albumName => KIcons.albums,
  CopyFieldKind.filePath => KIcons.musicFile,
  CopyFieldKind.folderPath ||
  CopyFieldKind.path ||
  CopyFieldKind.folderName => KIcons.folders,
  CopyFieldKind.link => KIcons.installLink,
  CopyFieldKind.playlistName => KIcons.playlists,
  CopyFieldKind.genreName => KIcons.genres,
  CopyFieldKind.languageName => KIcons.languages,
};

String _fieldLabel(AppLocalizations l10n, CopyField field) =>
    switch (field.kind) {
      CopyFieldKind.artistTitle => l10n.libraryMenuCopyFieldArtistTitle,
      CopyFieldKind.title => l10n.libraryMenuCopyFieldTitle,
      CopyFieldKind.artist => l10n.libraryMenuCopyFieldArtist,
      CopyFieldKind.album => l10n.libraryMenuCopyFieldAlbum,
      CopyFieldKind.filePath => l10n.libraryMenuCopyFieldFilePath,
      CopyFieldKind.folderPath => l10n.libraryMenuCopyFieldFolderPath,
      CopyFieldKind.path => l10n.libraryMenuCopyFieldPath,
      CopyFieldKind.link =>
        field.sourceName != null && field.sourceName!.isNotEmpty
            ? l10n.libraryMenuCopyFieldLinkSource(field.sourceName!)
            : l10n.libraryMenuCopyFieldLink,
      CopyFieldKind.albumName => l10n.libraryMenuCopyFieldAlbumName,
      CopyFieldKind.artistAlbum => l10n.libraryMenuCopyFieldArtistAlbum,
      CopyFieldKind.artistName => l10n.libraryMenuCopyFieldArtistName,
      CopyFieldKind.playlistName => l10n.libraryMenuCopyFieldPlaylistName,
      CopyFieldKind.folderName => l10n.libraryMenuCopyFieldFolderName,
      CopyFieldKind.genreName => l10n.libraryMenuCopyFieldGenreName,
      CopyFieldKind.languageName => l10n.libraryMenuCopyFieldLanguageName,
      CopyFieldKind.composerName => l10n.libraryMenuCopyFieldComposerName,
    };

/// Label in the collapsed "Sao chép" subtitle; compound fields ("A – B") are
/// omitted, all path variants collapse to "Đường dẫn" / "Path", and links
/// collapse to "Link".
String? _summaryLabel(AppLocalizations l10n, CopyFieldKind kind) =>
    switch (kind) {
      CopyFieldKind.artistTitle || CopyFieldKind.artistAlbum => null,
      CopyFieldKind.title => l10n.libraryMenuCopyFieldTitle,
      CopyFieldKind.artist => l10n.libraryMenuCopyFieldArtist,
      CopyFieldKind.album => l10n.libraryMenuCopyFieldAlbum,
      CopyFieldKind.filePath ||
      CopyFieldKind.folderPath ||
      CopyFieldKind.path => l10n.libraryMenuCopyFieldPath,
      CopyFieldKind.link => l10n.libraryMenuCopyFieldLink,
      CopyFieldKind.albumName => l10n.libraryMenuCopyFieldAlbumName,
      CopyFieldKind.artistName => l10n.libraryMenuCopyFieldArtistName,
      CopyFieldKind.playlistName => l10n.libraryMenuCopyFieldPlaylistName,
      CopyFieldKind.folderName => l10n.libraryMenuCopyFieldFolderName,
      CopyFieldKind.genreName => l10n.libraryMenuCopyFieldGenreName,
      CopyFieldKind.languageName => l10n.libraryMenuCopyFieldLanguageName,
      CopyFieldKind.composerName => l10n.libraryMenuCopyFieldComposerName,
    };
