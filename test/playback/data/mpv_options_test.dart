import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/mpv_options.dart';

class _Mpv implements MpvProperties {
  _Mpv(this.overrides);
  final Map<String, String> overrides;
  final props = <String, String>{'keep-open': 'yes'};

  @override
  Future<String> get(String name) async => overrides[name] ?? props[name] ?? '';

  @override
  Future<void> set(String name, String value) async => props[name] = value;
}

class _Throwing implements MpvProperties {
  _Throwing(this.values);
  final Map<String, String> values;

  @override
  Future<String> get(String name) async =>
      values[name] ?? (throw StateError('property unavailable'));

  @override
  Future<void> set(String name, String value) async {}
}

void main() {
  test('remote playback options are set and expected', () {
    expect(mpvOptions['network-timeout'], '45');
    // mpv's own pause at the end would flush the tail of the last file.
    expect(mpvOptions['keep-open-pause'], 'no');
    expect(mpvOptions['prefetch-playlist'], 'no');
    expect(mpvExpected['demuxer'], 'lavf');
    expect(mpvExpected['prefetch-playlist'], 'no');
  });

  test('the pitch stays when the speed changes', () async {
    expect(mpvOptions['audio-pitch-correction'], 'yes');
    expect(mpvExpected['audio-pitch-correction'], 'yes');
    // A libmpv with other defaults that refuses it shows in the report.
    final wrong = await applyMpvOptions(_Mpv({'audio-pitch-correction': 'no'}));
    expect(wrong, {'audio-pitch-correction': 'no'});
  });

  test('everything sticks: nothing is reported', () async {
    expect(await applyMpvOptions(_Mpv({})), isEmpty);
  });

  test('a wrong demuxer or prefetch-playlist is reported', () async {
    final wrong = await applyMpvOptions(
      _Mpv({'demuxer': 'auto', 'prefetch-playlist': 'yes'}),
    );
    expect(wrong, {'demuxer': 'auto', 'prefetch-playlist': 'yes'});
  });

  test('Android plays through AudioTrack and reports a refusal', () async {
    final mpv = _Mpv({});
    expect(await applyMpvOptions(mpv, output: androidAudioOutput), isEmpty);
    expect(mpv.props['ao'], 'audiotrack,opensles');
    expect(mpv.props['audio-format'], 'float');
    expect(mpv.props['audiotrack-pcm-float'], 'yes');
    // One output for every song, whatever its rate or channels.
    expect(mpv.props['gapless-audio'], 'yes');
    expect(mpv.props['audio-channels'], 'stereo');
    // Two blocks of 150 ms, or a gap follows every start.
    expect(mpv.props['audio-buffer'], '0.300000');
    expect(mpv.props['audio-samplerate'], '48000');
    final wrong = await applyMpvOptions(
      _Mpv({'ao': 'opensles'}),
      output: androidAudioOutput,
    );
    expect(wrong, {'ao': 'opensles'});
  });

  test('other platforms keep their audio output', () async {
    final mpv = _Mpv({});
    await applyMpvOptions(mpv);
    expect(mpv.props.keys, isNot(contains('ao')));
    expect(mpv.props.keys, isNot(contains('audio-format')));
    expect(mpv.props.keys, isNot(contains('audiotrack-pcm-float')));
    expect(mpv.props['gapless-audio'], 'weak');
    expect(mpv.props.keys, isNot(contains('audio-channels')));
  });

  group('MpvPropertyRead', () {
    final mpv = _Throwing({'a': '12', 'b': '1.5', 'c': 'yes'});

    test('tryGet returns the value, null when mpv throws', () async {
      expect(await mpv.tryGet('c'), 'yes');
      expect(await mpv.tryGet('missing'), isNull);
    });

    test('tryInt parses, null when unreadable or not an int', () async {
      expect(await mpv.tryInt('a'), 12);
      expect(await mpv.tryInt('missing'), isNull);
      expect(await mpv.tryInt('c'), isNull);
    });

    test('tryDouble parses, null when unreadable or not a number', () async {
      expect(await mpv.tryDouble('b'), 1.5);
      expect(await mpv.tryDouble('missing'), isNull);
      expect(await mpv.tryDouble('c'), isNull);
    });
  });
}
