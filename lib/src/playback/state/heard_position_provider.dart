import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/playback_views.dart';
import 'playback_position_provider.dart';
import 'playback_providers.dart';

/// How far the reported position runs ahead of the sound.
// mpv cannot subtract OpenSL ES's output delay.
// shortcut: one figure for the phone speaker (Bluetooth lags more), a setting
// or a measured delay once that bothers someone.
final audioLagProvider = Provider<Duration>(
  (ref) =>
      Platform.isAndroid ? const Duration(milliseconds: 120) : Duration.zero,
);

/// The position being heard: the player's less [audioLagProvider]. For what has
/// to match the ear (lyrics); seek bars and saved state keep the player's.
final heardPositionProvider =
    NotifierProvider<HeardPosition, PlaybackPosition?>(
      HeardPosition.new,
      isAutoDispose: true,
    );

class HeardPosition extends Notifier<PlaybackPosition?> {
  static const _jumpBack = Duration(milliseconds: 300);
  static const _jumpAhead = Duration(seconds: 1);

  @override
  PlaybackPosition? build() {
    final lag = ref.watch(audioLagProvider);
    if (lag == Duration.zero) return ref.watch(playbackPositionProvider).value;
    // Listened so that they are current when a report reads them.
    ref.listen(isPlayingProvider, (_, _) {});
    ref.listen(activeSpeedProvider, (_, _) {});
    PlaybackPosition? before;
    ref.listen(playbackPositionProvider, (_, next) {
      final report = next.value;
      final last = before;
      before = report;
      state = _heard(report, last, lag);
    });
    return before = ref.read(playbackPositionProvider).value;
  }

  PlaybackPosition? _heard(
    PlaybackPosition? report,
    PlaybackPosition? last,
    Duration lag,
  ) {
    final shown = state;
    if (report == null || last == null || shown == null) return report;
    final step = report.position - last.position;
    // After a jump the position is where the song was sent: a lag taken off it
    // would fall back to the line before.
    if (report.entryId != last.entryId ||
        step < -_jumpBack ||
        step > _jumpAhead ||
        (step != Duration.zero && !ref.read(isPlayingProvider))) {
      return report;
    }
    final heard = report.position - lag * ref.read(activeSpeedProvider);
    return PlaybackPosition(
      entryId: report.entryId,
      position: heard > shown.position ? heard : shown.position,
      duration: report.duration,
      seekable: report.seekable,
    );
  }
}
