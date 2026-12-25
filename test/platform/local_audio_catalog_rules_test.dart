import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';

void main() {
  test('lyrics sidecars are .lrc in any case', () {
    expect(isLyricsSidecarPath('/m/a.lrc'), isTrue);
    expect(isLyricsSidecarPath('/m/a.LRC'), isTrue);
    expect(isLyricsSidecarPath('/m/a.lrc.txt'), isFalse);
    expect(isLyricsSidecarPath('/m/lrc'), isFalse);
  });
}
