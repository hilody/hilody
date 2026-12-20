import 'package:flutter/widgets.dart' show BuildContext, Widget;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../media/domain/track_lines.dart';
import '../../../playback/ui/track_block.dart';
import '../../domain/browse/menu_targets.dart';
import 'menu_model.dart';

/// Resolves the effective [CloudAccountState] for a cloud track, falling back
/// to DB-level flags ([TrackInfo.cloudGone], [TrackLinks.sourceRemoved]) when
/// a caller builds a menu spec without preloaded [cloud] state.
CloudAccountState? effectiveCloudState(
  TrackInfo info,
  TrackLinks links,
  CloudAccountState? cloud,
) {
  if (cloud != null) return cloud;
  final uid = info.cloudSourceUid;
  if (uid == null) return null;
  final name = links.sourceName?.trim() ?? '';
  final kind = info.cloudSourceKind ?? '';
  if (links.sourceRemoved) {
    return (
      uid: uid,
      kind: kind,
      name: name,
      availability: CloudAvailability.removed,
    );
  }
  if (info.cloudGone) {
    return (
      uid: uid,
      kind: kind,
      name: name,
      availability: CloudAvailability.gone,
    );
  }
  return null;
}

/// The head of every song menu (L, O, C, R, E, Q, N), always 3 single-line
/// slots (empty lines keep their height), no album in the header:
///
/// - Line 1: song title
/// - Line 2: artist (for remote songs without one: "Unknown artist"; for local
///   songs without one: empty slot preserving line height)
/// - Line 3: duration first, source / row status second:
///   - blocked remote song ([block] non-null): `m:ss · <block.line>` (or
///     `<block.line>` when duration is unknown), coloured `colorScheme.error`
///     when `block.broken` is true and `onSurfaceVariant` otherwise — matching
///     list rows and cards verbatim.
///   - local: `m:ss` (or empty slot when duration is unknown)
///   - remote (plugin / cloud): `m:ss · <source>` (or `<source>` when duration
///     is unknown); removed plugin without [block]: `m:ss · Plugin removed · <source>`
///     (or `m:ss · Plugin removed` when source name is unknown), coloured
///     `colorScheme.error` without strikethrough.
MenuHeader songMenuHeader(
  AppLocalizations l10n, {
  required String title,
  required TrackArt art,
  Widget Function(BuildContext context, double side)? leadingBuilder,
  String? artist,
  bool remote = false,
  String? sourceName,
  Duration? duration,
  bool pluginGone = false,
  TrackBlock? block,
}) {
  final trimmedArtist = artist?.trim();
  final artistText = trimmedArtist == null || trimmedArtist.isEmpty
      ? null
      : trimmedArtist;
  final clock = duration == null ? null : formatClock(duration);
  if (block != null) {
    return MenuHeader(
      image: MenuImage.track,
      title: title,
      subtitle: artistText ?? (remote ? l10n.libraryInfoUnknownArtist : ''),
      note: blockedLine(block, clock),
      noteDanger: block.broken,
      fixedThreeLines: true,
      art: art,
      leadingBuilder: leadingBuilder,
    );
  }
  if (!remote) {
    return MenuHeader(
      image: MenuImage.track,
      title: title,
      subtitle: artistText ?? '',
      note: clock ?? '',
      fixedThreeLines: true,
      art: art,
      leadingBuilder: leadingBuilder,
    );
  }
  final trimmedSource = sourceName?.trim();
  final source = trimmedSource == null || trimmedSource.isEmpty
      ? null
      : trimmedSource;
  final sourcePart = pluginGone
      ? (source == null
            ? l10n.libraryRowPluginGone
            : l10n.libraryMenuPluginGone(source))
      : source;
  final note = [?clock, ?sourcePart].join(' · ');
  return MenuHeader(
    image: MenuImage.track,
    title: title,
    subtitle: artistText ?? l10n.libraryInfoUnknownArtist,
    note: note,
    noteDanger: pluginGone,
    fixedThreeLines: true,
    art: art,
    leadingBuilder: leadingBuilder,
  );
}

/// The 3-line head of a missing / unplayable song menu (playlist missing
/// entries, History, Most played):
///
/// - Line 1: song title
/// - Line 2: artist only (never joined with the status text; empty slot keeps
///   its height)
/// - Line 3: [note] (e.g. "Not in library" or "Can't play") in normal
///   `onSurfaceVariant` colour, matching playlist missing entries.
MenuHeader missingSongMenuHeader(TrackInfo info, {required String note}) =>
    MenuHeader(
      image: MenuImage.track,
      title: info.title,
      subtitle: trackArtistLine(info),
      note: note,
      fixedThreeLines: true,
      // Not in the library / file missing: the placeholder, no cover.
      art: TrackArt.local(coverKey: null, seed: info.coverSeed),
    );
