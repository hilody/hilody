import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/remote_sources.dart';
import '../../media/domain/track_info.dart';
import '../../plugins/domain/install/free_rule.dart';
import '../../plugins/state/remote_sources_provider.dart';

/// What a row knows about the source of one online song: whether it can play
/// now and the plugin's name (null when no plugin row of that id exists).
/// A record, so `select` rebuilds a row only when its own answer changes.
typedef TrackSource = ({TrackSourceState state, String? name});

/// The answer for [info]; null for a song that is not online.
TrackSource? trackSourceOf(RemoteSources sources, TrackInfo info) {
  final remote = info.remote;
  if (remote == null) return null;
  return (
    state: sources.stateOf(remote),
    name: sources.nameOf(remote.installId),
  );
}

/// Watches only the answer for [info]: nothing for a local song, so a plugin
/// change rebuilds no local row.
TrackSource? watchTrackSource(WidgetRef ref, TrackInfo? info) {
  if (info == null || info.remote == null) return null;
  return ref.watch(
    remoteSourcesProvider.select((sources) => trackSourceOf(sources, info)),
  );
}

/// How a row of an online song that cannot play looks and answers.
class TrackBlock {
  const TrackBlock({
    required this.line,
    required this.broken,
    required this.message,
  });

  /// For the third line: the state with the source name when known, or the
  /// source name alone for a source past the Free limit.
  final String line;

  /// Needs the user to act (the plugin is gone): the third line is in the
  /// error colour. False for a Pro lock, which ends by itself.
  final bool broken;

  /// What a tap says, in place of playing.
  final String message;
}

/// The one place that turns the state of a song's source into words. Null
/// when the song plays (or is not online, or nothing is known yet).
TrackBlock? trackBlockOf(
  AppLocalizations l10n,
  TrackInfo info,
  TrackSource? source,
) {
  if (info.remote == null || source == null) return null;
  final name = _nameOf(source);
  return switch (source.state) {
    TrackSourceState.available => null,
    TrackSourceState.removed => TrackBlock(
      line: name == null
          ? l10n.libraryRowPluginGone
          : l10n.libraryMenuPluginGone(name),
      broken: true,
      message: name == null
          ? l10n.libraryRowPluginGoneTapBare
          : l10n.libraryRowPluginGoneTap(name),
    ),
    TrackSourceState.locked => TrackBlock(
      // Only the source: a Pro text on every row would nag. A tap names Pro.
      line: name ?? l10n.libraryRowCannotPlay,
      broken: false,
      message: l10n.onlineSourcesFreeLine(freeStreamingLimit),
    ),
  };
}

/// "Source: Audius" for screen readers, on every online row; null for a
/// local song or when the plugin's name is unknown. A locked source adds that
/// the song can't play: its third line shows that only by being dimmed.
String? sourceNoteOf(
  AppLocalizations l10n,
  TrackInfo info,
  TrackSource? source,
) {
  if (info.remote == null || source == null) return null;
  final name = _nameOf(source);
  if (name == null) return null;
  return source.state == TrackSourceState.locked
      ? l10n.libraryRowSourceNoteCannotPlay(name)
      : l10n.libraryRowSourceNote(name);
}

String? _nameOf(TrackSource source) {
  final name = source.name;
  return name == null || name.isEmpty ? null : name;
}

/// Third line of a blocked row: [prefix] (a time, a count) then the state.
String blockedLine(TrackBlock block, String? prefix) =>
    prefix == null || prefix.isEmpty ? block.line : '$prefix · ${block.line}';
