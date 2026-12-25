import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/state/heard_position_provider.dart';

import '../../lyrics/ui/lyric_playback.dart';

void main() {
  late LyricPlayback playback;
  late int Function() heard;

  Future<void> report(int ms, {int entryId = 1}) async {
    playback.report(ms, entryId: entryId);
    await pumpEventQueue();
  }

  /// Listens with [lag] ms, the song at 2000.
  Future<void> open({bool playing = true, int lag = 120}) async {
    playback = LyricPlayback(lag: Duration(milliseconds: lag));
    playback.playing.value = playing;
    final container = ProviderContainer(overrides: playback.overrides);
    addTearDown(playback.dispose);
    addTearDown(container.dispose);
    final sub = container.listen(heardPositionProvider, (_, _) {});
    heard = () => sub.read()!.position.inMilliseconds;
    await report(2000);
  }

  test('a small step forward is heard the lag later', () async {
    await open();
    expect(heard(), 2000, reason: 'the first report');
    await report(2500);
    expect(heard(), 2380);
  });

  for (final playing in [true, false]) {
    test('a far seek lands where it was sent, playing $playing', () async {
      await open(playing: playing);
      await report(9000);
      expect(heard(), 9000);
      await report(5000);
      expect(heard(), 5000);
    });
  }

  test('a seek under a second lands there while paused', () async {
    await open(playing: false);
    await report(2500);
    expect(heard(), 2500);
    await report(2400);
    expect(heard(), 2400);
  });

  test('another entry is taken as it is', () async {
    await open();
    await report(2500, entryId: 2);
    expect(heard(), 2500);
  });

  test('a faster speed does not take it back', () async {
    await open();
    await report(2500);
    playback.speed.value = 3;
    await pumpEventQueue();
    await report(2600);
    expect(heard(), 2380);
  });

  test('with no lag it is the reported position', () async {
    await open(lag: 0);
    await report(1900);
    expect(heard(), 1900);
  });
}
