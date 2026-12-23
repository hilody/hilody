import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';

/// One place showing the lyrics of a track: in the route it lives in, if any.
typedef LyricsPlace = (TrackId, ModalRoute<Object?>?);

/// The tracks whose lyrics the user has open. Only those are sent to an AI
/// plugin by themselves.
class OpenLyrics extends Notifier<Set<TrackId>> {
  final _places = <LyricsPlace>{};

  @override
  Set<TrackId> build() => const {};

  void set(LyricsPlace place, {required bool open}) {
    if (!ref.mounted) return;
    open ? _places.add(place) : _places.remove(place);
    final ids = {for (final (id, _) in _places) id};
    if (!setEquals(ids, state)) state = ids;
  }
}

final openLyricsProvider = NotifierProvider<OpenLyrics, Set<TrackId>>(
  OpenLyrics.new,
);

/// Watched by the views that open the lyrics of a track (and by nothing else):
/// the track is open while one of them does and its route was not popped.
final lyricsOpenMarkProvider = Provider.autoDispose.family<void, LyricsPlace>((
  ref,
  place,
) {
  final open = ref.read(openLyricsProvider.notifier);
  void close() => open.set(place, open: false);
  // A provider may not change another one while it is built or disposed.
  scheduleMicrotask(() => open.set(place, open: true));
  // At the pop itself: the page is still built while it animates out.
  unawaited(place.$2?.popped.whenComplete(close));
  ref.onDispose(() => scheduleMicrotask(close));
});

/// Whether the app is on screen (a desktop window without focus still is).
/// Follows the lifecycle, not frames: none are drawn once it is hidden.
class AppShown extends Notifier<bool> {
  @override
  bool build() {
    final listener = AppLifecycleListener(
      onStateChange: (s) => state = _shown(s),
    );
    ref.onDispose(listener.dispose);
    return _shown(WidgetsBinding.instance.lifecycleState);
  }

  static bool _shown(AppLifecycleState? s) =>
      s == null ||
      s == AppLifecycleState.resumed ||
      s == AppLifecycleState.inactive;
}

final appShownProvider = NotifierProvider<AppShown, bool>(AppShown.new);
