import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/domain/system_audio.dart';
import 'package:kanaru/src/playback/domain/silence_rule.dart';

const _speaker = SystemAudioOutput(kind: SystemAudioOutputKind.speaker);
SystemAudioOutput _bt([String? name]) =>
    SystemAudioOutput(kind: SystemAudioOutputKind.bluetooth, name: name);

SilenceReading _r({
  int index = 8,
  int min = 0,
  int max = 15,
  bool muted = false,
  bool fixed = false,
  SystemAudioOutput output = _speaker,
  int own = 100,
  bool ownCounts = false,
  bool noSystem = false,
}) => SilenceReading(
  system: noSystem
      ? null
      : SystemAudioState(
          index: index,
          min: min,
          max: max,
          muted: muted,
          fixed: fixed,
          output: output,
        ),
  ownLevel: own,
  ownCounts: ownCounts,
);

SilenceAction _act(
  SilenceReading? last,
  SilenceReading next,
  SilencePlayback p,
) => silenceActionFor(last: last, next: next, playback: p);

void main() {
  const playing = SilencePlayback.playing;
  const held = SilencePlayback.held;

  group('reading', () {
    test('index 0 and muted above 0 are silent', () {
      expect(_r(index: 0).systemSilent, isTrue);
      expect(_r(index: 5, muted: true).systemSilent, isTrue);
      expect(_r(index: 5).systemSilent, isFalse);
    });

    test('min above 0: muted is silent, not muted is audible', () {
      expect(_r(index: 1, min: 1, muted: true).systemSilent, isTrue);
      expect(_r(index: 1, min: 1).systemSilent, isFalse);
    });

    test('fixed output is never silent', () {
      expect(_r(index: 0, fixed: true).systemSilent, isFalse);
      expect(_r(index: 0, muted: true, fixed: true).systemSilent, isFalse);
    });

    test('own level counts only when it is the one in use', () {
      expect(_r(own: 0).ownSilent, isFalse);
      expect(_r(own: 0, ownCounts: true).ownSilent, isTrue);
      expect(_r(own: 0, ownCounts: true).silent, isTrue);
      expect(_r(own: 3, ownCounts: true).silent, isFalse);
      expect(_r(noSystem: true, own: 0, ownCounts: true).silent, isTrue);
      expect(_r(noSystem: true, own: 10, ownCounts: true).silent, isFalse);
    });
  });

  group('same output', () {
    test('playing: became silent pauses and holds', () {
      expect(_act(_r(), _r(index: 0), playing), SilenceAction.pauseAndHold);
      expect(_act(_r(), _r(muted: true), playing), SilenceAction.pauseAndHold);
    });

    test('playing: other changes do nothing', () {
      expect(_act(_r(), _r(index: 3), playing), SilenceAction.nothing);
      expect(_act(_r(index: 0), _r(index: 0), playing), SilenceAction.nothing);
      expect(_act(_r(index: 0), _r(index: 4), playing), SilenceAction.nothing);
    });

    test('held: audible resumes, still silent waits', () {
      expect(_act(_r(index: 0), _r(index: 4), held), SilenceAction.resume);
      expect(
        _act(_r(index: 3, muted: true), _r(index: 3), held),
        SilenceAction.resume,
      );
      expect(_act(_r(index: 0), _r(index: 0), held), SilenceAction.nothing);
      expect(
        _act(_r(index: 0), _r(index: 1, muted: true), held),
        SilenceAction.nothing,
      );
    });

    test('min above 0 muted then unmuted resumes', () {
      expect(
        _act(_r(index: 1, min: 1, muted: true), _r(index: 1, min: 1), held),
        SilenceAction.resume,
      );
    });

    test('fixed output never pauses', () {
      expect(
        _act(_r(fixed: true), _r(index: 0, fixed: true), playing),
        SilenceAction.nothing,
      );
    });

    test('own level on: either level to 0 pauses, both up resumes', () {
      expect(
        _act(_r(ownCounts: true), _r(ownCounts: true, own: 0), playing),
        SilenceAction.pauseAndHold,
      );
      expect(
        _act(_r(ownCounts: true), _r(ownCounts: true, index: 0), playing),
        SilenceAction.pauseAndHold,
      );
      expect(
        _act(
          _r(ownCounts: true, own: 0),
          _r(ownCounts: true, own: 0, index: 5),
          held,
        ),
        SilenceAction.nothing,
      );
      expect(
        _act(_r(ownCounts: true, own: 0), _r(ownCounts: true, own: 20), held),
        SilenceAction.resume,
      );
    });

    test('own level off: own 0 is ignored', () {
      expect(_act(_r(), _r(own: 0), playing), SilenceAction.nothing);
    });

    test('no system volume: only the own level', () {
      final a = _r(noSystem: true, ownCounts: true);
      final b = _r(noSystem: true, ownCounts: true, own: 0);
      expect(_act(a, b, playing), SilenceAction.pauseAndHold);
      expect(_act(b, a, held), SilenceAction.resume);
    });
  });

  group('new output', () {
    test('playing, silent, other than the speaker: pause and hold', () {
      expect(
        _act(_r(), _r(index: 0, output: _bt('A')), playing),
        SilenceAction.pauseAndHold,
      );
    });

    test('playing, silent, the speaker: pause only', () {
      expect(
        _act(_r(output: _bt('A')), _r(index: 0), playing),
        SilenceAction.pauseOnly,
      );
    });

    test('playing, muted on the new output counts as silent', () {
      expect(
        _act(_r(), _r(muted: true, output: _bt('A')), playing),
        SilenceAction.pauseAndHold,
      );
    });

    test('playing, audible: nothing, with or without a level change', () {
      expect(_act(_r(), _r(output: _bt('A')), playing), SilenceAction.nothing);
      expect(
        _act(_r(index: 0), _r(index: 9, output: _bt('A')), playing),
        SilenceAction.nothing,
      );
    });

    test('held: any new output ends the wait', () {
      expect(
        _act(_r(index: 0), _r(index: 0, output: _bt('B')), held),
        SilenceAction.endWait,
      );
      expect(
        _act(_r(index: 0), _r(index: 9, output: _bt('B')), held),
        SilenceAction.endWait,
      );
      expect(
        _act(_r(index: 0, output: _bt('B')), _r(index: 9), held),
        SilenceAction.endWait,
      );
    });

    test('a different min or max is a new output', () {
      expect(
        _act(_r(index: 0), _r(index: 0, max: 30), held),
        SilenceAction.endWait,
      );
      expect(
        _act(_r(index: 0), _r(index: 5, min: 1), held),
        SilenceAction.endWait,
      );
    });

    test('losing the system volume is an output change', () {
      expect(
        _act(_r(index: 0), _r(noSystem: true), held),
        SilenceAction.endWait,
      );
    });
  });

  group('names', () {
    test('missing then known is the same output', () {
      expect(
        _act(_r(output: _bt()), _r(output: _bt('A')), playing),
        SilenceAction.nothing,
      );
      expect(
        _act(_r(index: 0, output: _bt()), _r(output: _bt('A')), held),
        SilenceAction.resume,
      );
      expect(
        _act(_r(output: _bt()), _r(index: 0, output: _bt('A')), playing),
        SilenceAction.pauseAndHold,
      );
    });

    test('two different names are two outputs', () {
      expect(
        _act(_r(output: _bt('A')), _r(index: 0, output: _bt('B')), playing),
        SilenceAction.pauseAndHold,
      );
    });

    test('held: a name that vanished while audible does not resume', () {
      expect(
        _act(_r(index: 0, output: _bt('A')), _r(output: _bt()), held),
        SilenceAction.endWait,
      );
    });

    test('held: a name that vanished while still silent keeps waiting', () {
      expect(
        _act(_r(index: 0, output: _bt('A')), _r(index: 0, output: _bt()), held),
        SilenceAction.nothing,
      );
    });

    test('playing: a name that vanished is nothing', () {
      expect(
        _act(_r(output: _bt('A')), _r(output: _bt()), playing),
        SilenceAction.nothing,
      );
    });

    test('Sony, no name, JBL is seen as a change', () {
      final sony = _r(index: 0, output: _bt('Sony'));
      final unnamed = _r(index: 0, output: _bt()).carryNameFrom(sony);
      expect(unnamed.system!.output.name, 'Sony');
      final jbl = _r(index: 0, output: _bt('JBL'));
      expect(_act(unnamed, jbl, held), SilenceAction.endWait);
      // Without carrying the name the change would be missed.
      expect(
        _act(_r(index: 0, output: _bt()), jbl, held),
        SilenceAction.nothing,
      );
    });

    test('carryNameFrom leaves a different output alone', () {
      final sony = _r(output: _bt('Sony'));
      final other = _r(output: _bt(), max: 30);
      expect(other.carryNameFrom(sony).system!.output.name, isNull);
      expect(_r().carryNameFrom(null).system!.output.name, isNull);
      expect(_r(output: _bt('X')).carryNameFrom(sony).system!.output.name, 'X');
    });
  });

  group('own-volume mode switched', () {
    test('playing: nothing, even if the level that counts is 0', () {
      expect(
        _act(_r(own: 0), _r(own: 0, ownCounts: true), playing),
        SilenceAction.nothing,
      );
      expect(
        _act(_r(own: 0, ownCounts: true), _r(own: 0), playing),
        SilenceAction.nothing,
      );
    });

    test('held: ends the wait', () {
      expect(
        _act(_r(index: 0), _r(index: 0, ownCounts: true), held),
        SilenceAction.endWait,
      );
      expect(
        _act(_r(own: 0, ownCounts: true), _r(index: 5), held),
        SilenceAction.endWait,
      );
    });
  });

  test('the system side starting to be read is a starting point', () {
    final own = _r(noSystem: true, ownCounts: false);
    final sys = _r(index: 0);
    expect(_act(own, sys, playing), SilenceAction.nothing);
    expect(_act(own, sys, held), SilenceAction.nothing);
    expect(_act(own, _r(index: 5), held), SilenceAction.nothing);
  });

  test('the first reading is a starting point', () {
    expect(_act(null, _r(index: 0), playing), SilenceAction.nothing);
    expect(_act(null, _r(index: 5), held), SilenceAction.nothing);
  });
}
