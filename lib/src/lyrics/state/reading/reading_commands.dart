import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/reading/reading_prefs.dart';
import '../lyrics_choice_commands.dart' show lyricsClockProvider;
import 'reading_prefs_provider.dart';

/// The per-song transliteration choices. Each method changes only its own
/// part of the stored override; false when the database refused.
class ReadingCommands {
  ReadingCommands(this._ref);

  final Ref _ref;

  /// [style] is also written when given: turning a song on while its style is
  /// "off" would otherwise change nothing.
  Future<bool> setTrackEnabled(TrackId id, bool enabled, {Enum? style}) =>
      _update(
        id,
        (now) => TrackReadingOverride(
          enabled: enabled,
          style: style?.name ?? now.style,
          source: now.source,
        ),
      );

  /// Null goes back to the style of every song.
  Future<bool> setTrackStyle(TrackId id, Enum? style) => _update(
    id,
    (now) => TrackReadingOverride(
      enabled: now.enabled,
      style: style?.name,
      source: now.source,
    ),
  );

  /// Null goes back to the source of every song.
  Future<bool> setTrackSource(TrackId id, ReadingSourceMode? source) => _update(
    id,
    (now) => TrackReadingOverride(
      enabled: now.enabled,
      style: now.style,
      source: source,
    ),
  );

  Future<bool> _update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride now) change,
  ) => _ref
      .read(readingPrefsStoreProvider)
      .update(id, change, now: _ref.read(lyricsClockProvider)());
}

final readingCommandsProvider = Provider<ReadingCommands>(ReadingCommands.new);
