import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/skill_md_codec.dart';

SkillMdResult read(String text) {
  final parsed = parseSkillMd(text);
  if (parsed is SkillMdError) {
    fail('${parsed.kind} at line ${parsed.line}');
  }
  return parsed as SkillMdResult;
}

String file(String frontmatter, [String body = 'Do it.']) =>
    '---\n$frontmatter\n---\n\n$body\n';

AiSkill skill({
  String name = 'Mix',
  String description = 'Short',
  String instructions = 'Do it.',
  List<String>? tools,
}) => AiSkill(
  id: '12',
  name: name,
  description: description,
  instructions: instructions,
  tools: tools,
);

void main() {
  final longTools = [for (var i = 0; i < 64; i++) 't${'$i'.padLeft(63, '0')}'];
  final roundTrips = <AiSkill>[
    skill(),
    skill(tools: []),
    skill(tools: ['search', 'no_such_tool']),
    skill(tools: ['*', 'Bash(git:*)', 'a/b.c-d']),
    skill(tools: longTools),
    skill(name: 'a: b'),
    skill(name: '# not a comment', description: 'x # y'),
    skill(name: 'say "hi"', description: "it's"),
    skill(name: r'back\slash \n', description: r'C:\new\u0041'),
    skill(name: 'Đường về', description: 'Lời bài hát tiếng Việt'),
    skill(name: '🎵 Mix 🎵', description: '❤️'),
    skill(name: '[list]', description: '{map}'),
    skill(name: '|pipe', description: '>fold'),
    skill(name: '&anchor', description: '*alias'),
    skill(name: '!tag', description: '---'),
    skill(name: 'x' * 40, description: '"' * skillDescriptionMaxChars),
    skill(description: ''),
    skill(instructions: 'one\ntwo\n\nthree'),
    skill(instructions: 'before\n---\nafter'),
    skill(instructions: '---'),
    skill(instructions: '\nstarts and ends with a break\n'),
    skill(instructions: '  indented\n\tand tabbed  '),
    skill(instructions: 'name: x\nallowed-tools: all'),
    skill(instructions: ''),
  ];
  for (final (i, s) in roundTrips.indexed) {
    test('round trip $i keeps "${s.name}"', () {
      final back = read(writeSkillMd(s));
      expect(back.name, s.name);
      expect(back.description, s.description);
      expect(back.instructions, s.instructions);
      expect(back.tools, s.tools);
      expect(back.removedInvisible, isFalse);
    });
  }

  test('a line break or control in a written scalar stays escaped', () {
    final written = writeSkillMd(
      skill(name: 'a\nb', description: 'c\r\u2028d\u0001e'),
    );
    final back = read(written);
    expect(back.name, 'a b');
    expect(back.description, 'c  de');
    expect(back.instructions, 'Do it.');
    expect(written, contains(r'"c\r\u2028d\u0001e"'));
  });

  test('BOM and CRLF are read', () {
    final back = read('\uFEFF---\r\nname: a-b\r\n---\r\n\r\nx\r\ny\r\n');
    expect(back.name, 'A b');
    expect(back.instructions, 'x\ny');
    expect(back.tools, isNull);
    expect(back.hasToolsLine, isFalse);
  });

  test('a body right after the closing line is kept', () {
    expect(read('---\nname: a\n---\nx').instructions, 'x');
    expect(read('---\nname: a\n---').instructions, '');
  });

  final toolForms = <String, List<String>>{
    'allowed-tools: a b,c ,  d': ['a', 'b', 'c', 'd'],
    'allowed-tools: "a b"': ['a', 'b'],
    "allowed-tools: 'a b'": ['a', 'b'],
    'allowed-tools: [a, "b", \'c\', d e,]': ['a', 'b', 'c', 'd', 'e'],
    'allowed-tools:\n  - a\n  - "b c"': ['a', 'b', 'c'],
    'allowed-tools:\n- a\n- b': ['a', 'b'],
    'allowed-tools: # mine\n  - a': ['a'],
    'allowed-tools: Read Bash(git:*)': ['Read', 'Bash(git:*)'],
    'allowed-tools:': [],
    'allowed-tools: []': [],
    'allowed-tools: *': ['*'],
    'allowed-tools: [a] # note': ['a'],
    'allowed-tools: a # note': ['a'],
    'allowed-tools: "a" # note': ['a'],
    'allowed-tools:\n  - a # note\n  - "b" # it\'s': ['a', 'b'],
    'allowed-tools: Bash(git:*) ns:tool': ['Bash(git:*)', 'ns:tool'],
  };
  for (final MapEntry(key: form, value: names) in toolForms.entries) {
    test('tools: $form', () {
      final back = read(file('name: a\n$form'));
      expect(back.tools, names);
      expect(back.declaredTools, names);
      expect(back.hasToolsLine, isTrue);
    });
  }

  test('hilody-tools: none means no tool', () {
    final back = read(file('name: a\nmetadata:\n  hilody-tools: none'));
    expect(back.tools, isNotNull);
    expect(back.tools, isEmpty);
    expect(back.hasToolsLine, isFalse);
  });

  test('a scope word that is not a misplaced key is skipped', () {
    for (final lines in [
      'hooks:\n  - matcher: x\n    allowed-tools: Read',
      'hooks:\n- matcher: x\n  allowed-tools: Read',
      'compatibility: Agents that read\n  allowed-tools from the file.',
    ]) {
      expect(read(file(lines)).hasToolsLine, isFalse, reason: lines);
    }
  });

  test('unknown keys and their nested lines are skipped', () {
    final back = read(
      file(
        '# comment\n'
        'license: MIT\n'
        'extra:\n  allowed-tools: x\n  list:\n    - y\n\n'
        'tags:\n- z\n'
        'metadata:\n  other: 1\n  nested:\n    hilody-tools: none\n'
        '  hilody-display-name: Shown\n'
        'name: a',
      ),
    );
    expect(back.name, 'Shown');
    expect(back.tools, isNull);
  });

  final blocks = <String, String>{
    'description: |\n  one\n  two': 'one two',
    'description: >\n  one\n  two': 'one two',
    'description: |-\n  one': 'one',
    'description: >+ # note\n  one': 'one',
    'description: |\n\n  one\n\n    # two\n\n  k: v': 'one # two k: v',
    'description: >-\n  "a" [b] &c': '"a" [b] &c',
    'description: |\n  allowed-tools: Read\n  hilody-tools: none':
        'allowed-tools: Read hilody-tools: none',
    'description: d\nlicense: |\n  allowed-tools: Read': 'd',
    'description: |': '',
    'description: |\n# c\nlicense: MIT': '',
  };
  for (final MapEntry(key: form, value: text) in blocks.entries) {
    test('block: $form', () {
      for (final source in [
        file('name: a\n$form'),
        file('name: a\n$form').replaceAll('\n', '\r\n'),
      ]) {
        final back = read(source);
        expect((back.name, back.description), ('A', text));
        expect(back.tools, isNull);
      }
    });
  }

  test('a scope key after a block still counts', () {
    const block = 'description: |\n  allowed-tools: Write\n';
    expect(read(file('${block}allowed-tools: Read')).tools, ['Read']);
    expect(
      read(file('${block}metadata:\n  hilody-tools: none')).tools,
      isEmpty,
    );
  });

  test('a block name is one line and reports hidden characters', () {
    final back = read(file('name: >\n  a\n  b\uFEFF'));
    expect((back.name, back.removedInvisible), ('A b', true));
  });

  test('a long or missing display name', () {
    final long = read(file('name: ${'a' * 64}'));
    expect(long.name, 'A${'a' * 39}');
    expect(read(file('description: d')).name, '');
  });

  test('a plain value is not cut at #', () {
    expect(read(file('description: use C # here')).description, 'use C # here');
  });

  test('a CR alone is a line break', () {
    final back = read('---\rname: a\r---\rx');
    expect((back.name, back.instructions), ('A', 'x'));
  });

  test('quoted values are read by their quote', () {
    expect(read(file("name: 'it''s'")).name, "It's");
    expect(read(file(r"description: 'a\nb'")).description, r'a\nb');
    expect(read(file('description: "a" # c')).description, 'a');
  });

  test('a clipped display name ends in no space', () {
    final back = read(file('name: ${'a' * 39} b'));
    expect(back.name, 'A${'a' * 38}');
  });

  test('controls in a written name are escaped', () {
    final written = writeSkillMd(skill(name: 'a\u007F\u0085\u009Fb'));
    expect(written, contains(r'"a\u007f\u0085\u009fb"'));
    expect(read(written).name, 'a b');
  });

  test('hidden characters are removed and reported', () {
    final tag = String.fromCharCode(0xE0041);
    for (final text in [
      file('name: a', 'x${tag}y'),
      file('name: a${tag}b'),
      file('name: a\ndescription: "\\u200B"'),
      file('name: a\nmetadata:\n  hilody-display-name: "b\u202Ec"'),
    ]) {
      expect(read(text).removedInvisible, isTrue, reason: text);
    }
    expect(read(file('name: a', 'x${tag}y')).instructions, 'xy');
  });

  test('a U+FEFF at either end is a removal', () {
    for (final text in [
      file('name: a', '\uFEFFx'),
      file('name: a', 'x\uFEFF'),
      file('name: a\ndescription: x\uFEFF'),
      file('name: a\ndescription: \uFEFFx'),
      file('name: a\ndescription: "x\uFEFF"'),
    ]) {
      expect(read(text).removedInvisible, isTrue, reason: text);
    }
  });

  test('line breaks, tabs and outer spaces are not a removal', () {
    for (final text in [
      file('name: a', 'x\u2028y\u0085z\u2029\tw'),
      file('name: a\ndescription: "a\\nb\\tc"'),
      file('name: " a "\ndescription:   b  ', '  x  '),
    ]) {
      expect(read(text).removedInvisible, isFalse, reason: text);
    }
  });

  test('frontmatter at the byte limit and one past it', () {
    // "k: " plus the line break are 4 bytes; "é" is 2.
    String sized(int bytes) => file('k: é${'a' * (bytes - 6)}');
    read(sized(skillMdFrontmatterMaxBytes));
    final over = parseSkillMd(sized(skillMdFrontmatterMaxBytes + 1));
    expect((over as SkillMdError).kind, SkillMdErrorKind.frontmatterTooLarge);
    expect(over.line, 2);
  });

  const k = SkillMdErrorKind.badValue;
  final tools65 = List.filled(65, 'a').join(' ');
  final errors = <(String, SkillMdErrorKind, int)>[
    ('', SkillMdErrorKind.missingOpening, 1),
    ('name: a', SkillMdErrorKind.missingOpening, 1),
    ('--- \nname: a\n---', SkillMdErrorKind.missingOpening, 1),
    ('---\nname: a\n', SkillMdErrorKind.missingClosing, 1),
    (file('name: a\n\tx: 1'), SkillMdErrorKind.tab, 3),
    (file('name: a\nnonsense'), SkillMdErrorKind.badLine, 3),
    (file('  name: a'), SkillMdErrorKind.badLine, 2),
    (file('"allowed-tools": a'), SkillMdErrorKind.badLine, 2),
    (file('allowed\u200B-tools: a'), SkillMdErrorKind.badLine, 2),
    (file('{allowed-tools: a}'), SkillMdErrorKind.badLine, 2),
    (file('name: a\n  more'), SkillMdErrorKind.badLine, 3),
    (file('name: a\n- x'), SkillMdErrorKind.badLine, 3),
    (file('name: a\nname: b'), SkillMdErrorKind.duplicateKey, 3),
    (file('metadata:\n  a: 1\n  a: 2'), SkillMdErrorKind.duplicateKey, 4),
    for (final head in ['|2', '>-1', '| x', '|#c'])
      (file('description: $head\n  x'), SkillMdErrorKind.blockScalar, 2),
    (file('allowed-tools: |\n  Read'), SkillMdErrorKind.blockScalar, 2),
    (file('metadata: >\n  x: 1'), SkillMdErrorKind.blockScalar, 2),
    (
      file('metadata:\n  hilody-display-name: |\n    x'),
      SkillMdErrorKind.blockScalar,
      3,
    ),
    (file('metadata:\n  other: >-\n    x'), SkillMdErrorKind.blockScalar, 3),
    (file('hilody-tools: |\n  none'), SkillMdErrorKind.badLine, 2),
    (file('description: |\n  x\nnonsense'), SkillMdErrorKind.badLine, 4),
    (file('description: |\n  x\n\ty'), SkillMdErrorKind.tab, 4),
    (file('description: |\n  x\u0001'), SkillMdErrorKind.badLine, 3),
    (
      file('description: |\n  ${'a' * skillMdFrontmatterMaxBytes}'),
      SkillMdErrorKind.frontmatterTooLarge,
      3,
    ),
    (file('description: |\n- x'), SkillMdErrorKind.badLine, 3),
    (
      file('description: |\n  x\n# c\n  allowed-tools: Read'),
      SkillMdErrorKind.badLine,
      5,
    ),
    (
      file('description: |\n  x\nlicense: MIT\n  allowed-tools: Read'),
      SkillMdErrorKind.badLine,
      5,
    ),
    (file('name: &a x'), SkillMdErrorKind.anchorOrTag, 2),
    (file('name: *a'), SkillMdErrorKind.anchorOrTag, 2),
    (file('license: &a x'), SkillMdErrorKind.anchorOrTag, 2),
    (file('name: !!str x'), SkillMdErrorKind.anchorOrTag, 2),
    (file('allowed-tools:\n  - *a'), SkillMdErrorKind.anchorOrTag, 3),
    (file('allowed-tools: [&a x]'), SkillMdErrorKind.anchorOrTag, 2),
    (file('name: "open'), k, 2),
    (file('name: "a" b'), k, 2),
    (file(r'name: "\x41"'), k, 2),
    (file(r'name: "\uZZZZ"'), k, 2),
    (file('license: MIT\n- x'), SkillMdErrorKind.badLine, 3),
    (file(r'name: "\u00"'), k, 2),
    (file('name: [a]'), k, 2),
    (file('allowed-tools: [a'), k, 2),
    (file('allowed-tools: [a, [b]]'), k, 2),
    (file('allowed-tools: {a: b}'), k, 2),
    (file('allowed-tools:\n  a: b'), SkillMdErrorKind.badLine, 3),
    (file('allowed-tools: a\n  b'), SkillMdErrorKind.badLine, 3),
    (file('metadata: {hilody-tools: none}'), k, 2),
    (file('metadata:\n  hilody-tools: all'), k, 3),
    (file('metadata:\n  hilody-tools:'), k, 3),
    (file('metadata:\n  hilody-tools:\n    - x'), SkillMdErrorKind.badLine, 4),
    (
      file('metadata:\n    a: 1\n  hilody-tools: none'),
      SkillMdErrorKind.badLine,
      4,
    ),
    (file('allowed-tools: a;b'), SkillMdErrorKind.badToolName, 2),
    (file('allowed-tools: ${'a' * 65}'), SkillMdErrorKind.badToolName, 2),
    (file('allowed-tools: [a, "b!"]'), SkillMdErrorKind.badToolName, 2),
    (file('allowed-tools: "a # b"'), SkillMdErrorKind.badToolName, 2),
    (file(r'allowed-tools: "\" # b"'), SkillMdErrorKind.badToolName, 2),
    (file('allowed-tools: a#b'), SkillMdErrorKind.badToolName, 2),
    (file('allowed-tools: [a # b]'), k, 2),
    for (final c in ['\u0001', '\u0085', '\u2028', '\u2029'])
      (file('# note${c}allowed-tools: a'), SkillMdErrorKind.badLine, 2),
    (file('allowed-tools:\n  - note: a'), k, 3),
    (file('allowed-tools:\n  - a:'), k, 3),
    (file('allowed-tools:\n  - - a'), k, 3),
    (file('allowed-tools: [a: b]'), k, 2),
    (file('allowed-tools: $tools65'), SkillMdErrorKind.tooManyTools, 2),
    (
      file('allowed-tools: a\nmetadata:\n  hilody-tools: none'),
      SkillMdErrorKind.conflictingTools,
      4,
    ),
    (file('hilody-tools: none'), SkillMdErrorKind.badLine, 2),
    (file('metadata:\n  allowed-tools: Read'), SkillMdErrorKind.badLine, 3),
    (file('license: MIT\n allowed-tools: Read'), SkillMdErrorKind.badLine, 3),
    (
      file('metadata:\n  x: 1\n   hilody-tools: none'),
      SkillMdErrorKind.badLine,
      4,
    ),
    for (final hidden in [
      '"allowed-tools": Read',
      "'hilody-tools': none",
      '- allowed-tools: Read',
      '{allowed-tools: Read}',
      '\u200Ballowed-tools: Read',
    ])
      (file('license: MIT\n  $hidden'), SkillMdErrorKind.badLine, 3),
    for (final blank in ['\u00A0', '\uFEFF'])
      (
        file('license: $blank\n  allowed-tools: Read'),
        SkillMdErrorKind.badLine,
        3,
      ),
    (
      file('license: MIT\n  x:\n    allowed-tools: Read'),
      SkillMdErrorKind.badLine,
      4,
    ),
  ];
  for (final (i, (text, kind, line)) in errors.indexed) {
    test('error $i is ${kind.name}', () {
      final parsed = parseSkillMd(text);
      expect(parsed, isA<SkillMdError>(), reason: text);
      parsed as SkillMdError;
      expect((parsed.kind, parsed.line), (kind, line), reason: text);
    });
  }

  final gap = ' ' * 16000;
  final slow = <String>[
    'allowed-tools: [a,$gap[]',
    'allowed-tools: [a$gap[]',
    'allowed-tools: [a,$gap"x]',
    'k:$gap\u2028',
    'a:$gap\u2028x',
  ];
  for (final (i, line) in slow.indexed) {
    test('a long run of spaces is refused quickly $i', () {
      final watch = Stopwatch()..start();
      expect(parseSkillMd(file(line)), isA<SkillMdError>());
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  }

  test('64 tools are the limit', () {
    final names = List.filled(64, 'a').join(' ');
    expect(read(file('allowed-tools: $names')).tools, hasLength(64));
  });

  test('slugs', () {
    expect(skillSlug('Đường về', '1'), 'duong-ve');
    expect(skillSlug('  A -- b!  ', '1'), 'a-b');
    expect(skillSlug('!!!', '12'), 'skill-12');
    expect(skillSlug('a' * 64, '1'), 'a' * 64);
    expect(skillSlug('a' * 65, '1'), 'a' * 64);
    expect(skillSlug('${'a' * 63} b', '1'), 'a' * 63);
  });

  test('humanised slugs', () {
    expect(humaniseSkillSlug('mix-nhac_vui'), 'Mix nhac vui');
    expect(humaniseSkillSlug('--'), '');
    expect(humaniseSkillSlug('éo'), 'Éo');
  });

  test('a scope key written another way is refused, not skipped', () {
    SkillMdParse parse(String lines) =>
        parseSkillMd('---\nname: a\ndescription: d\n$lines\n---\n\nDo it.\n');
    for (final lines in [
      'Allowed-Tools: get_queue',
      'allowed_tools: Read',
      'ALLOWED-TOOLS: none',
      'Hilody_Tools: none',
      'metadata:\n  Hilody-Tools: none',
      'metadata:\n  hilody_tools: none',
      'metadata:\n  Allowed_Tools: a',
      '"Allowed-Tools": a',
      'x: 1\n  Allowed_Tools: a',
      'x: 1\n  allowedTools: a',
      'allowedTools: Read',
      'allowed.tools: Read',
      'allowed--tools: Read',
      'Metadata:\n  hilody-tools: none',
    ]) {
      final result = parse(lines);
      expect(result, isA<SkillMdError>(), reason: lines);
      expect((result as SkillMdError).kind, SkillMdErrorKind.badLine);
    }
    expect((parse('allowed-tools: a') as SkillMdResult).tools, ['a']);
    expect(
      (parse('metadata:\n  hilody-tools: none') as SkillMdResult).tools,
      isEmpty,
    );
  });

  test('a description key with no value counts as missing', () {
    bool has(String line) => (parseSkillMd(
      '---\nname: a\n$line\n---\n\nDo it.\n',
    ) as SkillMdResult).hasDescription;
    expect(has('description:'), isFalse);
    expect(has('description:   '), isFalse);
    expect(has('description: ""'), isTrue);
  });
}
