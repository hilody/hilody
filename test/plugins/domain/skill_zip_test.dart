import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/zip_reader.dart';

import '../fixtures/zip_builders.dart';

const _md = '---\nname: "mix"\n---\nDo it.\n';

Matcher _refused<T extends PackageProblem>([String? detail]) => throwsA(
  isA<PackageProblemError>()
      .having((e) => e.problem, 'problem', isA<T>())
      .having((e) => e.problem.detail, 'detail', contains(detail ?? '')),
);

void main() {
  test('SKILL.md at the root or in the one folder is read', () {
    for (final entries in <Map<String, Object>>[
      {'SKILL.md': _md},
      {'mix/': '', 'mix/SKILL.md': _md},
      {'mix/SKILL.md': _md, '__MACOSX/mix/._SKILL.md': 'x', '.DS_Store': 'x'},
    ]) {
      final read = readSkillZip(buildZip(entries));
      expect(utf8.decode(read.skillMd), _md);
      expect(read.ignored, 0);
    }
  });

  test('every other file is left out and counted', () {
    final read = readSkillZip(
      buildZip({
        'mix/SKILL.md': _md,
        'mix/LICENSE.txt': 'x',
        'mix/references/': '',
        'mix/references/a.md': 'x',
        'mix/references/b.md': 'x',
      }),
    );
    expect(read.ignored, 3);
  });

  test('a zip with code is refused, naming the first such file', () {
    for (final name in ['plugin.json', 'scripts/run.py', 'RUN.SH']) {
      expect(
        () => readSkillZip(buildZip({'SKILL.md': _md, name: 'x'})),
        _refused<CodeNotAllowed>(name),
      );
    }
    expect(
      () => readSkillZip(buildZip({'SKILL.md': _md, 'z.js': 'x', 'b.py': 'x'})),
      _refused<CodeNotAllowed>('b.py'),
    );
  });

  test('a plugin zip is told it has code, not that SKILL.md is missing', () {
    expect(
      () => readSkillZip(buildZip({'p/plugin.json': '{}', 'p/src/a.js': 'x'})),
      _refused<CodeNotAllowed>(),
    );
    expect(
      () => readSkillZip(buildZip({'__MACOSX/._run.py': 'x'})),
      _refused<MissingManifest>(),
    );
  });

  test('SKILL.md is looked for in one folder only, spelled as is', () {
    for (final entries in <Map<String, Object>>[
      {'a/SKILL.md': _md, 'b/SKILL.md': _md},
      {'a/b/SKILL.md': _md},
      {'skill.md': _md},
    ]) {
      expect(
        () => readSkillZip(buildZip(entries)),
        _refused<MissingManifest>(),
      );
    }
  });

  test('unsafe and oversized zips are refused', () {
    final zip = buildZip({'SKILL.md': _md});
    expect(
      () => readSkillZip(buildZip({'../SKILL.md': _md})),
      _refused<UnsafeEntry>(),
    );
    expect(
      () => readSkillZip(
        buildZip(
          {'SKILL.md': _md, 'link': 'SKILL.md'},
          modes: {'link': 0xa1ff},
        ),
      ),
      _refused<UnsafeEntry>(),
    );
    expect(
      () => readSkillZip(
        buildZip({for (var i = 0; i < 50; i++) '$i': 'x', 'SKILL.md': _md}),
      ),
      _refused<TooManyEntries>(),
    );
    expect(
      () => readSkillZip(
        patchEntry(
          buildZip({'SKILL.md': _md, 'a.bin': 'x'}),
          'a.bin',
          size: 1024 * 1024 + 1,
        ),
      ),
      _refused<PackageTooLarge>(),
    );
    expect(
      () => readSkillZip(Uint8List(1024 * 1024 + 1)),
      _refused<PackageTooLarge>(),
    );
    expect(
      () => readSkillZip(buildZip({'SKILL.md': Uint8List(64 * 1024 + 1)})),
      _refused<PackageTooLarge>(),
    );
    expect(
      () => readSkillZip(
        patchEntry(
          buildZip({'SKILL.md': Uint8List(3 * 1024 * 1024)}),
          'SKILL.md',
          size: 100,
        ),
      ),
      _refused<PackageTooLarge>(),
    );
    expect(
      () => readSkillZip(patchEntry(zip, 'SKILL.md', flags: 1)),
      _refused<NotAZip>('encrypted'),
    );
  });
}
