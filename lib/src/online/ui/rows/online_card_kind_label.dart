import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';

/// Label of a card kind: "Bài hát", "Album", "Playlist", "Nghệ sĩ".
String onlineCardKindLabel(AppLocalizations l10n, OnlineCardKind kind) =>
    switch (kind) {
      OnlineCardKind.track => l10n.onlineKindSong,
      OnlineCardKind.album => l10n.onlineKindAlbum,
      OnlineCardKind.playlist => l10n.onlineKindPlaylist,
      OnlineCardKind.artist => l10n.onlineKindArtist,
    };
