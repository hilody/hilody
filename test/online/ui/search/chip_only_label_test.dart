import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/search/chip_only_label.dart';

void main() {
  test('a word with only its first letter capital is lower-cased', () {
    expect(chipTitleInSentence('Bài hát'), 'bài hát');
    expect(chipTitleInSentence('Videos & Music'), 'videos & music');
    expect(chipTitleInSentence('Songs'), 'songs');
    expect(chipTitleInSentence('Đài phát thanh'), 'đài phát thanh');
  });

  test('names and acronyms stay as written', () {
    expect(chipTitleInSentence('MV'), 'MV');
    expect(chipTitleInSentence('EP'), 'EP');
    expect(chipTitleInSentence('YouTube'), 'YouTube');
    expect(chipTitleInSentence('K-Pop Hits'), 'K-Pop hits');
    expect(chipTitleInSentence('  Live   MV '), 'live MV');
  });
}
