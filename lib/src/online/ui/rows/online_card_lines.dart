import 'package:kanaru_ui/kanaru_ui.dart' show KGridCard;
import 'package:material_ui/material_ui.dart' show TextScaler;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/contract/online_card.dart';
import '../detail/detail_lines.dart' show detailFallbackName;

/// [text] when it holds something besides whitespace, else null: a plugin
/// that sends an empty string has sent nothing.
String? _present(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The artist of a card: its `artist`, else the names of `artists` joined by
/// ", ", else null.
String? onlineCardArtist(OnlineCard card) {
  final artist = _present(card.artist);
  if (artist != null) return artist;
  final names = [for (final a in card.artists) ?_present(a.name)];
  return names.isEmpty ? null : names.join(', ');
}

/// Line 2 and line 3 under the title of an online row, grid card and top
/// result, one place for all three.
///
/// Track: line 2 is the artist (unknown when the plugin gave none); line 3 is
/// the `subtitle`, else the play count ([showPlays]), else the album name
/// ([showAlbum]), else null.
///
/// Album, playlist, artist: line 2 is the artist (owner), else the
/// `subtitle`, else "`<kind> · <source>`" (the kind alone while the source
/// name is unknown, blank); line 3 is the `subtitle` when it did not go up to
/// line 2, else null.
({String line2, String? line3}) onlineCardLines(
  AppLocalizations l10n,
  OnlineCard card, {
  required String sourceName,
  bool showPlays = false,
  bool showAlbum = true,
}) {
  final artist = onlineCardArtist(card);
  final subtitle = _present(card.subtitle);
  if (card.kind == OnlineCardKind.track) {
    final plays = card.plays;
    return (
      line2: artist ?? l10n.libraryInfoUnknownArtist,
      line3:
          subtitle ??
          (showPlays && plays != null ? l10n.onlinePlaysCount(plays) : null) ??
          (showAlbum ? _present(card.album?.name) : null),
    );
  }
  return (
    line2:
        artist ?? subtitle ?? detailFallbackName(l10n, card.kind, sourceName),
    line3: artist == null ? null : subtitle,
  );
}

/// Third line of a track grid card: `album • length`, whichever parts exist
/// (empty when neither does, so the card keeps its height).
String onlineCardDetail(OnlineCard card) {
  final album = _present(card.album?.name);
  final duration = card.duration;
  return [?album, if (duration != null) formatClock(duration)].join(' • ');
}

/// Height a grid or shelf cell of [cards] needs under the cover: the tallest
/// kind present (a track card is filled with a third line, an album card
/// filled, the rest plain). Every grid that draws `OnlineCardTile` gives this
/// to its cells; a shorter card stays at the top of its cell.
double onlineCardFooterExtent(TextScaler scaler, Iterable<OnlineCard> cards) {
  var extent = KGridCard.footerExtent(scaler);
  for (final card in cards) {
    final own = switch (card.kind) {
      OnlineCardKind.track => KGridCard.footerExtent(
        scaler,
        filled: true,
        detail: true,
      ),
      OnlineCardKind.album => KGridCard.footerExtent(scaler, filled: true),
      OnlineCardKind.playlist || OnlineCardKind.artist => extent,
    };
    if (own > extent) extent = own;
  }
  return extent;
}
