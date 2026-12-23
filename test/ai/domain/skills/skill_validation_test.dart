import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/skill_validation.dart';

List<SkillIssue> issues({
  String name = 'Mix',
  String description = '',
  String instructions = 'Do it.',
  List<String>? tools,
  List<String> existing = const [],
}) => validateSkill(
  name: name,
  description: description,
  instructions: instructions,
  tools: tools,
  existingNames: existing,
);

List<SkillIssueKind> kinds(List<SkillIssue> found) => [
  for (final i in found) i.kind,
];

void main() {
  test('a variable name is shown as one short clean line', () {
    expect(shortVariableName(' a\n\n b\u2028\t c\u0085d\u202E '), 'a b c d');
    expect(shortVariableName('x' * 40), 'x' * 40);
    expect(shortVariableName('x' * 41), '${'x' * 40}…');
    expect(shortVariableName('abc def', maxChars: 4), 'abc…');
  });

  // One emoji is one code point and two UTF-16 units.
  const e = '🎵';

  final cases = <(String, List<SkillIssue>, List<SkillIssueKind>)>[
    ('a good skill', issues(), []),
    ('blank name', issues(name: ' \u200B\n'), [SkillIssueKind.nameEmpty]),
    ('name at the limit', issues(name: e * 40), []),
    ('name over', issues(name: e * 41), [SkillIssueKind.nameTooLong]),
    ('hidden characters do not count', issues(name: '${e * 40}\u200B'), []),
    ('description at the limit', issues(description: e * 1024), []),
    (
      'description over',
      issues(description: e * 1025),
      [SkillIssueKind.descriptionTooLong],
    ),
    (
      'blank instructions',
      issues(instructions: ' \n\u3164\t'),
      [SkillIssueKind.instructionsEmpty],
    ),
    ('instructions at the limit', issues(instructions: e * 8000), []),
    (
      'instructions over',
      issues(instructions: e * 8001),
      [SkillIssueKind.instructionsTooLong],
    ),
    ('CRLF counts once', issues(instructions: '${'a' * 7999}\r\n'), []),
    ('64 tools of 64', issues(tools: List.filled(64, 'a' * 64)), []),
    (
      '65 tools',
      issues(tools: List.filled(65, 'a')),
      [SkillIssueKind.tooManyTools],
    ),
    for (final name in ['a' * 65, 'x search', '🎵', 'é', ''])
      (
        'tool name "$name"',
        issues(tools: ['x', name]),
        [SkillIssueKind.badToolName],
      ),
    (
      'input variable',
      issues(instructions: 'Read {{ input }}'),
      [SkillIssueKind.inputVariable],
    ),
    ('known variable', issues(instructions: 'About {{title}}'), []),
    (
      'duplicate ignores case',
      issues(name: 'LỜI', existing: ['lời']),
      [SkillIssueKind.duplicateName],
    ),
    (
      'description is judged clean',
      issues(description: '${e * 1024}\u200B'),
      [],
    ),
    (
      'existing names are cleaned',
      issues(name: 'Mix', existing: [' mix ']),
      [SkillIssueKind.duplicateName],
    ),
    ('tone marks differ', issues(name: 'Lời', existing: ['Lối']), []),
    (
      'everything at once',
      issues(
        name: '',
        description: 'd' * 1025,
        instructions: '{{input}} {{nope}}',
      ),
      [
        SkillIssueKind.nameEmpty,
        SkillIssueKind.descriptionTooLong,
        SkillIssueKind.inputVariable,
        SkillIssueKind.unknownVariable,
      ],
    ),
  ];
  for (final (label, found, expected) in cases) {
    test(label, () => expect(kinds(found), expected));
  }

  test('each unknown variable is named once', () {
    expect(issues(instructions: '{{a}} {{b}} {{a}}'), [
      (kind: SkillIssueKind.unknownVariable, variable: 'a'),
      (kind: SkillIssueKind.unknownVariable, variable: 'b'),
    ]);
  });

  test('clipSkillName keeps the suffix inside the limit', () {
    final clipped = clipSkillName(e * 40, ' (bản sao)');
    expect(clipped, '${e * 30} (bản sao)');
    expect(clipped.runes.length, 40);
    expect(clipSkillName('Mix', ' (2)'), 'Mix (2)');
    expect(clipSkillName('a' * 40, ' $e'), '${'a' * 38} $e');
    expect(clipSkillName('${'a' * 35} bcdef', ' (2)'), '${'a' * 35} (2)');
  });
}
