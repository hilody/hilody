import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';

void main() {
  ReplayGainOptions opts(
    ReplayGainMode mode, {
    double preamp = 0,
    bool prevent = true,
    bool run = false,
  }) => replayGainOptionsFor(mode, preamp, prevent, albumRun: run);

  group('replayGainOptionsFor', () {
    test('maps every mode, auto by whether an album run plays', () {
      for (final run in [false, true]) {
        expect(opts(ReplayGainMode.off, run: run).mode, 'no');
        expect(opts(ReplayGainMode.track, run: run).mode, 'track');
        expect(opts(ReplayGainMode.album, run: run).mode, 'album');
      }
      expect(opts(ReplayGainMode.auto, run: true).mode, 'album');
      expect(opts(ReplayGainMode.auto, run: false).mode, 'track');
    });

    test('default settings equal what mpv does untold', () {
      expect(opts(ReplayGainMode.off), ReplayGainOptions.engineDefault);
    });

    test('mode off ignores preamp and clip settings', () {
      expect(
        opts(ReplayGainMode.off, preamp: 6, prevent: false),
        ReplayGainOptions.engineDefault,
      );
    });

    test('non-finite preamp is 0', () {
      expect(opts(ReplayGainMode.track, preamp: double.nan).preampDb, 0);
      expect(opts(ReplayGainMode.track, preamp: double.infinity).preampDb, 0);
      expect(opts(ReplayGainMode.track, preamp: -3).preampDb, -3);
    });

    test('clipping is inverted', () {
      expect(opts(ReplayGainMode.track).clip, 'no');
      expect(opts(ReplayGainMode.track, prevent: false).clip, 'yes');
    });
  });

  group('mpvPairs', () {
    test('preamp, clip, then mode, plain decimals', () {
      expect(opts(ReplayGainMode.album, preamp: -3, prevent: false).mpvPairs, [
        ('replaygain-preamp', '-3.00'),
        ('replaygain-clip', 'yes'),
        ('replaygain', 'album'),
      ]);
    });

    test('negative zero is 0.00', () {
      const o = ReplayGainOptions(mode: 'track', preampDb: -0.0, clip: 'no');
      expect(o.mpvPairs.first, ('replaygain-preamp', '0.00'));
    });

    test('equality', () {
      expect(
        opts(ReplayGainMode.track, preamp: 3),
        opts(ReplayGainMode.track, preamp: 3),
      );
      expect(
        opts(ReplayGainMode.track, preamp: 3).hashCode,
        opts(ReplayGainMode.track, preamp: 3).hashCode,
      );
      expect(opts(ReplayGainMode.track) == opts(ReplayGainMode.album), isFalse);
    });
  });

  group('mpv preamp text', () {
    String text(double db) => ReplayGainOptions(
      mode: 'track',
      preampDb: db,
      clip: 'no',
    ).mpvPairs.first.$2;

    test('a tiny negative is 0.00, not -0.00', () {
      expect(text(-0.004), '0.00');
    });

    test('rounds to two decimals', () {
      expect(text(0.126), '0.13');
    });
  });

  group('isAlbumRun', () {
    final a = AlbumKey('x', 'one');
    final b = AlbumKey('x', 'two');

    test('needs a current key equal to a neighbour', () {
      expect(isAlbumRun(a, AlbumKey('x', 'one'), null), isTrue);
      expect(isAlbumRun(a, null, AlbumKey('x', 'one')), isTrue);
      expect(isAlbumRun(a, b, b), isFalse);
      expect(isAlbumRun(a, null, null), isFalse);
      expect(isAlbumRun(null, null, null), isFalse);
      expect(isAlbumRun(null, a, a), isFalse);
    });
  });

  group('presets', () {
    test('list and labels', () {
      expect(replayGainPreampPresets, [-6, -3, 0, 3, 6]);
      expect(formatDb(3), '+3 dB');
      expect(formatDb(0), '0 dB');
      expect(formatDb(-3), '−3 dB');
    });

    test('snap to nearest preset', () {
      expect(snapReplayGainPreamp(2.4), 3);
      expect(snapReplayGainPreamp(-99), -6);
      expect(snapReplayGainPreamp(40), 6);
      expect(snapReplayGainPreamp(0.4), 0);
      expect(snapReplayGainPreamp(double.nan), 0);
      expect(snapReplayGainPreamp(double.infinity), 0);
    });

    test('a tie goes to the lower preset', () {
      expect(snapReplayGainPreamp(1.5), 0);
      expect(snapReplayGainPreamp(-1.5), -3);
    });
  });
}
