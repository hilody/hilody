import 'package:flutter/widgets.dart' show BuildContext, Widget;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/track_art.dart';
import 'menu_model.dart';

/// The head of every song menu (library row, plugin row, online card), so the
/// three cannot drift.
///
/// A local song: "artists · album". A remote song (a plugin row or an online
/// card): the artist (or "Unknown artist"), and a note line "source · m:ss"
/// (the source alone when the length is unknown). [pluginGone] replaces the
/// note with "Plugin removed · source". [artist] is the already joined artist
/// text; [sourceName] is only read for a remote song.
MenuHeader songMenuHeader(
  AppLocalizations l10n, {
  required String title,
  required TrackArt art,
  Widget Function(BuildContext context, double side)? leadingBuilder,
  String? artist,
  String? album,
  bool remote = false,
  String? sourceName,
  Duration? duration,
  bool pluginGone = false,
}) {
  final artistText = artist == null || artist.isEmpty ? null : artist;
  if (!remote) {
    return MenuHeader(
      image: MenuImage.track,
      title: title,
      subtitle: [
        artistText,
        album,
      ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
      art: art,
      leadingBuilder: leadingBuilder,
    );
  }
  final source = sourceName == null || sourceName.isEmpty ? null : sourceName;
  final String? note;
  if (pluginGone && source != null) {
    note = l10n.libraryMenuPluginGone(source);
  } else if (duration == null) {
    note = source;
  } else {
    final clock = formatClock(duration);
    note = source == null ? clock : '$source · $clock';
  }
  final artistLabel = artistText ?? l10n.libraryInfoUnknownArtist;
  final albumText = album == null || album.isEmpty ? null : album;
  return MenuHeader(
    image: MenuImage.track,
    title: title,
    subtitle: albumText == null ? artistLabel : '$artistLabel · $albumText',
    note: note,
    art: art,
    leadingBuilder: leadingBuilder,
  );
}
