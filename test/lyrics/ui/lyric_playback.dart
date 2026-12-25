import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/heard_position_provider.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';

/// What a [LyricClock] listens to, set by the test.
class LyricPlayback {
  LyricPlayback({this.lag = Duration.zero});

  final Duration lag;
  final playing = ValueNotifier(false);
  final speed = ValueNotifier(1.0);
  final loading = ValueNotifier(LoadingKind.none);
  final position = ValueNotifier(PlaybackPosition.none);

  void report(int ms, {int entryId = 1}) => position.value = PlaybackPosition(
    entryId: entryId,
    position: Duration(milliseconds: ms),
    duration: const Duration(minutes: 3),
  );

  List<Override> get overrides => [
    audioLagProvider.overrideWithValue(lag),
    isPlayingProvider.overrideWith((ref) => _follow(ref, playing)),
    activeSpeedProvider.overrideWith((ref) => _follow(ref, speed)),
    playbackLoadingProvider.overrideWith(
      (ref) =>
          _stream(loading, (kind) => PlaybackLoading(entryId: 1, kind: kind)),
    ),
    playbackPositionProvider.overrideWith(
      (ref) => _stream(position, (at) => at),
    ),
  ];

  void dispose() {
    playing.dispose();
    speed.dispose();
    loading.dispose();
    position.dispose();
  }

  Stream<T> _stream<S, T>(ValueNotifier<S> source, T Function(S) map) {
    final controller = StreamController<T>(sync: true);
    void changed() => controller.add(map(source.value));
    source.addListener(changed);
    controller
      ..onCancel = () {
        source.removeListener(changed);
      }
      ..add(map(source.value));
    return controller.stream;
  }

  T _follow<T>(Ref ref, ValueNotifier<T> source) {
    void changed() => ref.invalidateSelf();
    source.addListener(changed);
    ref.onDispose(() => source.removeListener(changed));
    return source.value;
  }
}
