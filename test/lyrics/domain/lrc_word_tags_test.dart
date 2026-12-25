import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lrc_word_tags.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

void main() {
  const line = Duration(seconds: 10);

  test('text before the first tag starts at the line time', () {
    expect(splitWordTags('Hi <00:11.00>there', lineTime: line), [
      (line, 'Hi '),
      (_ms(11000), 'there'),
    ]);
  });

  test('every fraction length and the colon form', () {
    expect(
      splitWordTags(
        '<00:01.5>a<00:02.25>b<00:03.125>c<00:04:50>d',
        lineTime: line,
      ),
      [
        (line, ''),
        (_ms(1500), 'a'),
        (_ms(2250), 'b'),
        (_ms(3125), 'c'),
        (_ms(4500), 'd'),
      ],
    );
  });

  test('empty pieces are kept with their times', () {
    expect(splitWordTags('<00:01.00><00:02.00>x<00:03.00>', lineTime: line), [
      (line, ''),
      (_ms(1000), ''),
      (_ms(2000), 'x'),
      (_ms(3000), ''),
    ]);
  });

  test('stripWordTags removes only time tags', () {
    expect(stripWordTags('a<00:01.00>b <i> <1:2>c'), 'ab <i> c');
    expect(hasWordTags('no tags <i>'), isFalse);
    expect(hasWordTags('x<00:01>y'), isTrue);
  });
}
