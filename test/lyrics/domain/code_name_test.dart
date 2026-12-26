import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/code_name.dart';

void main() {
  test('a name becomes a variable', () {
    const names = {
      'The Weeknd': 'weeknd',
      'Post Malone': 'postMalone',
      'Florence and the Machine': 'florence',
      'Nghệ sĩ mẫu': 'ngheSiMau',
      'Đen': 'den',
      '5 Seconds of Summer': '_5Seconds',
      r'A$AP Rocky': 'asapRocky',
      'P!nk': 'pink',
      '星野ミナト': '星野ミナト',
      'قمر': 'song',
      '???': 'song',
    };
    expect({for (final name in names.keys) name: codeName(name)}, names);
  });

  test('the same words give the same call, whatever case and punctuation', () {
    expect(codeFunction('Turn it up!'), codeFunction('turn it  up'));
    expect(
      [
        codeFunction('Turn it up, turn it up'),
        codeFunction('Slow down'),
        codeFunction('Good night, harbour'),
      ],
      ['hold', 'call', 'hold'],
    );
  });
}
