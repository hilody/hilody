import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';

/// The tracks whose lyrics the user has open. Only those are sent to an AI
/// plugin by themselves.
class OpenLyrics extends Notifier<Set<TrackId>> {
  @override
  Set<TrackId> build() => const {};

  void set(TrackId id, {required bool open}) {
    if (!ref.mounted || state.contains(id) == open) return;
    state = open ? {...state, id} : ({...state}..remove(id));
  }
}

final openLyricsProvider = NotifierProvider<OpenLyrics, Set<TrackId>>(
  OpenLyrics.new,
);

/// Watched by the views that open the lyrics of a track (and by nothing else):
/// the track is open while one of them does.
final lyricsOpenMarkProvider = Provider.autoDispose.family<void, TrackId>((
  ref,
  id,
) {
  final open = ref.read(openLyricsProvider.notifier);
  // A provider may not change another one while it is built or disposed.
  scheduleMicrotask(() => open.set(id, open: true));
  ref.onDispose(() => scheduleMicrotask(() => open.set(id, open: false)));
});
