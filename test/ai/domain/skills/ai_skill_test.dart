import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';

void main() {
  test('null means every enabled tool', () {
    final read = readSkillTools(null);
    expect(read.tools, isNull);
    expect(read.damaged, isFalse);
  });

  final good = <String, List<String>>{
    '[]': [],
    '["search","no_such_tool"]': ['search', 'no_such_tool'],
  };
  for (final MapEntry(key: json, value: names) in good.entries) {
    test('reads $json', () {
      final read = readSkillTools(json);
      expect(read.tools, names);
      expect(read.damaged, isFalse);
    });
  }

  const damaged = [
    '',
    ' ',
    'null',
    'true',
    '1',
    '"search"',
    '{"tools":[]}',
    '["a",1]',
    '["a",null]',
    '[["a"]]',
    '["a"',
    'search',
  ];
  for (final json in damaged) {
    test('fails closed on "$json"', () {
      final read = readSkillTools(json);
      expect(read.tools, isNotNull);
      expect(read.tools, isEmpty);
      expect(read.damaged, isTrue);
    });
  }
}
