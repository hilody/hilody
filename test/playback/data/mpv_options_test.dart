import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/mpv_options.dart';

class _Mpv implements MpvProperties {
  _Mpv(this.overrides);
  final Map<String, String> overrides;
  final props = <String, String>{'keep-open': 'yes'};

  @override
  Future<String> get(String name) async => overrides[name] ?? props[name] ?? '';

  @override
  Future<void> set(String name, String value) async => props[name] = value;
}

void main() {
  test('remote playback options are set and expected', () {
    expect(mpvOptions['network-timeout'], '45');
    expect(mpvOptions['prefetch-playlist'], 'no');
    expect(mpvExpected['demuxer'], 'lavf');
    expect(mpvExpected['prefetch-playlist'], 'no');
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
}
