import '../../domain/lyrics.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/online/online_lyrics_ref.dart';
import '../../domain/online/online_rows.dart';

/// What the "Bản trực tuyến" row of "Lời cho bài này" says: where the online
/// copy of the track came from and whether it is what shows now.
class OnlineRowInfo {
  const OnlineRowInfo({
    required this.providerId,
    required this.providerName,
    required this.how,
    required this.selected,
    this.kind = LyricsKind.plain,
    this.instrumental = false,
    this.duration,
  });

  final String providerId;

  /// The plugin's name, as kept with the copy (known after the plugin is
  /// removed).
  final String providerName;

  /// Found by the automatic search, or kept by the user.
  final OnlineHow how;

  /// The online copy is what the track shows.
  final bool selected;
  final LyricsKind kind;
  final bool instrumental;

  /// The duration the source declared for it; null when it declared none.
  final Duration? duration;

  /// The user can still refuse or keep what shows: the cases with buttons under the row.
  bool get autoShown => selected && how == OnlineHow.auto;
  bool get keptShown => selected && how == OnlineHow.kept;

  @override
  bool operator ==(Object other) =>
      other is OnlineRowInfo &&
      other.providerId == providerId &&
      other.providerName == providerName &&
      other.how == how &&
      other.selected == selected &&
      other.kind == kind &&
      other.instrumental == instrumental &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(
    providerId,
    providerName,
    how,
    selected,
    kind,
    instrumental,
    duration,
  );
}

OnlineRowInfo _fromRef(
  OnlineLyricsRef ref, {
  required bool selected,
  LyricsKind kind = LyricsKind.plain,
  bool instrumental = false,
}) => OnlineRowInfo(
  providerId: ref.providerId,
  providerName: ref.providerName,
  how: ref.how,
  selected: selected,
  kind: kind,
  instrumental: instrumental,
  duration: ref.remoteDurationMs == null
      ? null
      : Duration(milliseconds: ref.remoteDurationMs!),
);

/// The online copy a track has, for its row: what shows now, else what an
/// off choice would show, else the kept copy [pin] (a `Lời trong file` choice
/// keeps it out of sight but not gone). Null when the track has none.
OnlineRowInfo? onlineRowInfoOf(TrackLyrics lyrics, OnlinePick? pin) {
  switch (lyrics) {
    case LyricsShown(:final lyrics) when lyrics.online != null:
      return _fromRef(lyrics.online!, selected: true, kind: lyrics.kind);
    case LyricsInstrumental(:final ref):
      return _fromRef(ref, selected: true, instrumental: true);
    case LyricsOff(:final available?) when available.online != null:
      return _fromRef(available.online!, selected: false, kind: available.kind);
    default:
  }
  if (pin == null || !pin.usable) return null;
  return OnlineRowInfo(
    providerId: pin.providerId,
    providerName: pin.providerName,
    how: OnlineHow.kept,
    selected: false,
    kind: pin.text?.kind ?? LyricsKind.plain,
    instrumental: pin.text == null && pin.instrumental,
    duration: pin.remoteDurationMs == null
        ? null
        : Duration(milliseconds: pin.remoteDurationMs!),
  );
}
