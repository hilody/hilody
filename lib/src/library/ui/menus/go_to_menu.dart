import 'package:flutter/widgets.dart' show IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import 'menu_model.dart';

/// Kind of a destination in the consolidated "Đi tới" row / sub-page.
/// Declaration order defines the display order in the "Đi tới" sub-page and
/// summary subtitle.
enum GoDestKind {
  album,
  artist,
  albumArtist,
  folder,
  genre,
  language,
  composer,
  playlist,
}

/// One destination reachable from a menu's "Đi tới" row.
///
/// A destination with [action] == null is a missing-data fallback (for example
/// "No album" or "Various Artists") and is shown only when there are no valid
/// destinations at all.
class GoDestination {
  const GoDestination({
    required this.kind,
    required this.name,
    required this.action,
    this.trailing,
    this.directTitle,
    this.directIcon,
    this.cover,
  });

  const GoDestination.missing({
    required this.kind,
    required String reason,
    this.directTitle,
    this.directIcon,
  }) : name = reason,
       action = null,
       trailing = null,
       cover = null;

  final GoDestKind kind;
  final String name;
  final MenuAction? action;
  final MenuTrailingSpec? trailing;
  final String? directTitle;
  final IconData? directIcon;
  final MenuCover? cover;

  /// Reason shown when [action] is null (identical to [name]).
  String get reason => name;

  bool get valid => action != null;
}

/// Output of [buildGoToRow]: the single root row (null when there are no
/// destinations) and the optional sub-page (non-null when ≥ 2 valid targets).
class GoToResult {
  const GoToResult(this.row, [this.page]);

  final MenuItemSpec? row;
  final MenuPageSpec? page;
}

/// Builds the single "Đi tới" row and its optional sub-page from [destinations].
///
/// - 0 valid destinations: if a missing-data entry exists, returns a dimmed
///   direct row with the first missing entry's reason; otherwise returns null.
/// - 1 valid destination: returns a direct row (`"Đi tới <type>"`, subtitle =
///   name, preserving any trailing button such as "Show in file manager").
/// - ≥ 2 valid destinations: returns "Đi tới ›" with a type-summary subtitle
///   and a sub-page listing each valid destination on its own row in kind order
///   (icon by kind, title = name, subtitle = type label).
GoToResult buildGoToRow(
  AppLocalizations l10n,
  List<GoDestination> destinations,
) {
  if (destinations.isEmpty) return const GoToResult(null);
  final valid = [
    for (final d in destinations)
      if (d.valid) d,
  ];
  if (valid.isEmpty) {
    final miss = destinations.first;
    return GoToResult(
      MenuItemSpec(
        MenuItemId.goTo,
        icon: miss.directIcon ?? _iconOf(miss.kind),
        title: miss.directTitle ?? _directTitleOf(l10n, miss.kind),
        subtitle: miss.reason,
        enabled: false,
      ),
    );
  }
  if (valid.length == 1) {
    final only = valid.single;
    return GoToResult(
      MenuItemSpec(
        MenuItemId.goTo,
        icon: only.directIcon ?? _iconOf(only.kind),
        title: only.directTitle ?? _directTitleOf(l10n, only.kind),
        subtitle: only.name,
        action: only.action,
        trailing: only.trailing,
      ),
    );
  }
  // Stable sort by GoDestKind declaration order while preserving relative order
  // within the same kind (e.g. artists in tag order).
  final ordered = [
    for (final kind in GoDestKind.values)
      for (final d in valid)
        if (d.kind == kind) d,
  ];
  final counts = <GoDestKind, int>{};
  for (final d in ordered) {
    counts[d.kind] = (counts[d.kind] ?? 0) + 1;
  }
  final summary = [
    for (final entry in counts.entries)
      entry.value == 1
          ? _kindLabel(l10n, entry.key)
          : _kindCountLabel(l10n, entry.key, entry.value),
  ].join(' · ');

  final row = MenuItemSpec(
    MenuItemId.goTo,
    icon: KIcons.arrowForward,
    title: l10n.libraryMenuGoTo,
    subtitle: summary,
    page: goToPageKey,
  );
  final page = MenuPageSpec(
    title: l10n.libraryMenuGoTo,
    groups: [
      [
        for (final (i, d) in ordered.indexed)
          MenuItemSpec(
            _directId(d.kind),
            key: ('go', d.kind, i),
            icon: d.directIcon ?? _iconOf(d.kind),
            title: d.name,
            subtitle: _kindLabel(l10n, d.kind),
            action: d.action,
            trailing: d.trailing,
            cover: d.cover,
          ),
      ],
    ],
  );
  return GoToResult(row, page);
}

IconData _iconOf(GoDestKind kind) => switch (kind) {
  GoDestKind.album => KIcons.album,
  GoDestKind.artist => KIcons.artists,
  GoDestKind.albumArtist => KIcons.albumArtist,
  GoDestKind.folder => KIcons.folders,
  GoDestKind.genre => KIcons.genres,
  GoDestKind.language => KIcons.languages,
  GoDestKind.composer => KIcons.artists,
  GoDestKind.playlist => KIcons.playlists,
};

MenuItemId _directId(GoDestKind kind) => switch (kind) {
  GoDestKind.album => MenuItemId.goAlbum,
  GoDestKind.artist => MenuItemId.goArtist,
  GoDestKind.albumArtist => MenuItemId.goAlbumArtist,
  GoDestKind.folder => MenuItemId.goFolder,
  GoDestKind.genre => MenuItemId.goGenre,
  GoDestKind.language => MenuItemId.goLanguage,
  GoDestKind.composer => MenuItemId.goArtist,
  GoDestKind.playlist => MenuItemId.link,
};

String _directTitleOf(AppLocalizations l10n, GoDestKind kind) => switch (kind) {
  GoDestKind.album => l10n.libraryMenuGoAlbum,
  GoDestKind.artist => l10n.libraryMenuGoArtist,
  GoDestKind.albumArtist => l10n.libraryMenuGoAlbumArtist,
  GoDestKind.folder => l10n.libraryMenuGoFolder,
  GoDestKind.genre => l10n.libraryMenuGoGenre,
  GoDestKind.language => l10n.libraryMenuGoLanguage,
  GoDestKind.composer => l10n.libraryMenuGoComposer,
  GoDestKind.playlist => l10n.playlistMenuGoTo,
};

String _kindLabel(AppLocalizations l10n, GoDestKind kind) => switch (kind) {
  GoDestKind.album => l10n.libraryMenuKindAlbum,
  GoDestKind.artist => l10n.libraryMenuKindArtist,
  GoDestKind.albumArtist => l10n.libraryMenuKindAlbumArtist,
  GoDestKind.folder => l10n.libraryMenuKindFolder,
  GoDestKind.genre => l10n.libraryMenuKindGenre,
  GoDestKind.language => l10n.libraryMenuKindLanguage,
  GoDestKind.composer => l10n.libraryMenuKindComposer,
  GoDestKind.playlist => l10n.libraryMenuKindPlaylist,
};

String _kindCountLabel(
  AppLocalizations l10n,
  GoDestKind kind,
  int count,
) => switch (kind) {
  GoDestKind.album => l10n.libraryAlbumCount(count),
  GoDestKind.artist => l10n.libraryArtistCount(count),
  GoDestKind.albumArtist => l10n.libraryMenuAlbumArtistCount(count),
  GoDestKind.folder => l10n.libraryFolderCount(count),
  GoDestKind.genre => '$count ${l10n.libraryMenuKindGenre.toLowerCase()}',
  GoDestKind.language => '$count ${l10n.libraryMenuKindLanguage.toLowerCase()}',
  GoDestKind.composer => '$count ${l10n.libraryMenuKindComposer.toLowerCase()}',
  GoDestKind.playlist => '$count ${l10n.libraryMenuKindPlaylist.toLowerCase()}',
};
