import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Self-test of `tool/check_reuse`: the real script runs against canary trees
/// (one planted hit per rule) and small temp repos. `git grep` reads the index,
/// so the repos only `git add`; nothing is committed and no git identity is
/// needed.
void main() {
  late String script;
  late List<String> ruleIds;
  final temps = <Directory>[];

  setUpAll(() {
    script = p.absolute('..', 'check_reuse');
    expect(
      File(script).existsSync(),
      isTrue,
      reason: 'run from tool/architecture_lint',
    );
    ruleIds = _run(script, [
      '--list-rules',
    ]).stdout.toString().trim().split('\n');
  });

  tearDownAll(() {
    for (final d in temps) {
      d.deleteSync(recursive: true);
    }
  });

  Directory tempDir() {
    final d = Directory.systemTemp.createTempSync('check_reuse_');
    temps.add(d);
    return d;
  }

  /// A git repo with [files] (path -> content); [untracked] paths are written
  /// but not added.
  Directory repo(
    Map<String, String> files, {
    Set<String> untracked = const {},
  }) {
    final root = tempDir();
    _git(root, ['init', '-q']);
    for (final e in files.entries) {
      File(p.join(root.path, e.key))
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final tracked = files.keys.where((f) => !untracked.contains(f)).toList();
    if (tracked.isNotEmpty) _git(root, ['add', ...tracked]);
    return root;
  }

  ProcessResult check(Directory root, {String? scriptPath}) =>
      _run(scriptPath ?? script, [root.path]);

  String out(ProcessResult r) => '${r.stdout}${r.stderr}';

  const hit = "const page = '/settings/plugins/p/x';";
  const ruleId = 'plugin-page-location';

  test('lists every rule once, with the duplicate-name rule', () {
    expect(ruleIds.toSet().length, ruleIds.length);
    expect(ruleIds, contains('dup-top-level-name'));
  });

  test('every rule fires on its canary and canaries match the rules', () {
    final fixtures = Directory(p.join('test', 'fixtures', 'reuse_canaries'));
    final root = tempDir();
    final canaryIds = <String>{};
    for (final f in fixtures.listSync(recursive: true).whereType<File>()) {
      final rel = p.relative(f.path, from: fixtures.path);
      expect(rel, endsWith('.dart.fixture'));
      final target =
          File(
              p.join(
                root.path,
                rel.substring(0, rel.length - '.fixture'.length),
              ),
            )
            ..createSync(recursive: true)
            ..writeAsStringSync(f.readAsStringSync());
      var id = p.basename(target.path).replaceAll('.dart', '');
      // A second file of the duplicate-name canary ends in -b.
      if (id.endsWith('-b')) id = id.substring(0, id.length - 2);
      canaryIds.add(id);
    }
    _git(root, ['init', '-q']);
    _git(root, ['add', '.']);

    expect(
      canaryIds,
      ruleIds.toSet(),
      reason: 'one canary per rule, none extra',
    );
    final r = check(root);
    expect(r.exitCode, 1, reason: out(r));
    final lines = out(r).split('\n');
    for (final id in ruleIds) {
      final fired = lines.any((l) {
        final file = l.split(':').first;
        return l.contains('[$id]') &&
            (file.endsWith('/$id.dart') || file.endsWith('/$id-b.dart'));
      });
      expect(
        fired,
        isTrue,
        reason: 'rule $id did not fire on its canary:\n${out(r)}',
      );
    }
    expect(out(r), isNot(contains('grep failed')));
    // One canary line per top-level alternative of a pattern: every planted
    // line fires, so a typo in one alternative fails here. A canary may also
    // hold a line that must NOT fire (test-real-sleep: a Duration.zero yield):
    // an exact count catches a pattern that widened onto it.
    for (final e in _alternatives.entries) {
      final name = '${e.key}.dart';
      final hits = lines
          .where(
            (l) =>
                l.split(':').first.endsWith('/$name') &&
                l.contains('[${e.key}]'),
          )
          .length;
      expect(hits, e.value, reason: '${e.key}: one hit per alternative');
    }
  });

  test('every scope of every rule matches a tracked file in this repo', () {
    final repoRoot = p.dirname(p.dirname(p.normalize(script)));
    final lines = _run(script, [
      '--list-scopes',
    ]).stdout.toString().trim().split('\n');
    expect(lines.length, ruleIds.length - 1);
    for (final l in lines) {
      final tab = l.indexOf('\t');
      final id = l.substring(0, tab);
      final tokens = l.substring(tab + 1).split(' ');
      final cut = tokens.indexOf('--except');
      final scopes = cut < 0 ? tokens : tokens.sublist(0, cut);
      expect(scopes, isNotEmpty, reason: id);
      for (final spec in scopes) {
        final r = Process.runSync('git', [
          'ls-files',
          '--',
          spec,
        ], workingDirectory: repoRoot);
        expect(r.exitCode, 0, reason: '$id $spec: ${r.stderr}');
        expect(
          r.stdout.toString().trim(),
          isNotEmpty,
          reason: 'rule $id: scope $spec matches no tracked file (moved?)',
        );
      }
    }
  });

  test('the three scripts name every source package', () {
    final repoRoot = p.dirname(p.dirname(p.normalize(script)));
    final packages = _sourcePackages(repoRoot);
    final line = RegExp(r'^source_packages=\(([^)\n]*)\)$', multiLine: true);
    for (final name in ['check', 'check_reuse', 'repeat_tests.sh']) {
      final text = File(p.join(repoRoot, 'tool', name)).readAsStringSync();
      final found = line.allMatches(text).toList();
      expect(found, hasLength(1), reason: name);
      expect(found.single[1]!.split(' '), packages, reason: name);
    }
  });

  test('a clean tree passes and counts the rules', () {
    final r = check(repo({'lib/a.dart': 'void main() {}\n'}));
    expect(r.exitCode, 0, reason: out(r));
    expect(out(r), contains('reuse OK (${ruleIds.length} rules)'));
  });

  group('hits and markers', () {
    test('an unmarked hit fails with path, line and rule id', () {
      final r = check(repo({'lib/a.dart': 'a\n$hit\n'}));
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:2: [$ruleId]'));
      expect(out(r), contains('docs/code-standards.md'));
    });

    test('a marker on the line above excuses the hit', () {
      final r = check(
        repo({'lib/a.dart': '// reuse-ok: $ruleId: the helper\n$hit\n'}),
      );
      expect(r.exitCode, 0, reason: out(r));
    });

    test('a marker on the same line excuses the hit', () {
      final r = check(
        repo({'lib/a.dart': '$hit // reuse-ok: $ruleId: the helper\n'}),
      );
      expect(r.exitCode, 0, reason: out(r));
    });

    test('a marker two lines above does not excuse the hit', () {
      final r = check(
        repo({'lib/a.dart': '// reuse-ok: $ruleId: why\nx\n$hit\n'}),
      );
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:3: [$ruleId]'));
      expect(out(r), contains('stale marker'));
    });

    test('a marker naming another rule does not excuse the hit', () {
      final r = check(
        repo({'lib/a.dart': '// reuse-ok: audio-blocked: other\n$hit\n'}),
      );
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:2: [$ruleId]'));
      expect(out(r), contains('[audio-blocked] stale marker'));
    });

    test('a marker without a reason fails', () {
      final r = check(repo({'lib/a.dart': '// reuse-ok: $ruleId:  \n$hit\n'}));
      expect(r.exitCode, 1);
      expect(out(r), contains('no reason'));
    });

    test('a marker without the second colon is malformed', () {
      final r = check(repo({'lib/a.dart': '// reuse-ok: $ruleId\n$hit\n'}));
      expect(r.exitCode, 1);
      expect(out(r), contains('malformed'));
    });

    test('a stale marker fails', () {
      final r = check(
        repo({'lib/a.dart': '// reuse-ok: $ruleId: gone\nvoid f() {}\n'}),
      );
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:1: [$ruleId] stale marker'));
    });

    test('an unknown rule id in a marker fails', () {
      final r = check(
        repo({'lib/a.dart': '// reuse-ok: no-such-rule: x\nvoid f() {}\n'}),
      );
      expect(r.exitCode, 1);
      expect(out(r), contains('[no-such-rule] marker names an unknown rule'));
    });

    test('a comment line is never a hit', () {
      final r = check(repo({'lib/a.dart': "// '/settings/plugins/p/x'\n"}));
      expect(r.exitCode, 0, reason: out(r));
    });

    test('an untracked file is checked', () {
      final r = check(
        repo({'lib/a.dart': '$hit\n'}, untracked: {'lib/a.dart'}),
      );
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:1: [$ruleId]'));
    });

    test('generated files are not checked', () {
      final r = check(
        repo({
          'lib/a.g.dart': '$hit\n',
          'lib/b.drift.dart': '$hit\n',
          'lib/c.freezed.dart': '$hit\n',
          'lib/src/rust/d.dart': '$hit\n',
          'lib/l10n/gen/e.dart': '$hit\n',
        }),
      );
      expect(r.exitCode, 0, reason: out(r));
    });

    test('--except paths are skipped', () {
      const call = 'Future<void> f() => commands.playTracks(ids);\n';
      expect(check(repo({'lib/src/playback/a.dart': call})).exitCode, 0);
      final r = check(repo({'lib/src/library/a.dart': call}));
      expect(r.exitCode, 1);
      expect(out(r), contains('[play-start]'));
    });

    test('test-real-sleep covers every folder of test/', () {
      const sleep = 'Future<void> f() => Future<void>.delayed(d5);\n';
      final r = check(repo({'test/any/folder/a_test.dart': sleep}));
      expect(r.exitCode, 1);
      expect(out(r), contains('[test-real-sleep]'));
    });

    test('hilody_source_api is in the lib and test scopes', () {
      const sleep = 'Future<void> f() => Future<void>.delayed(d5);\n';
      final repoRoot = p.dirname(p.dirname(p.normalize(script)));
      for (final name in _sourcePackages(repoRoot)) {
        final lib = check(repo({'packages/$name/lib/a.dart': '$hit\n'}));
        expect(lib.exitCode, 1, reason: name);
        expect(out(lib), contains('packages/$name/lib/a.dart:1: [$ruleId]'));
        final test = check(repo({'packages/$name/test/a_test.dart': sleep}));
        expect(test.exitCode, 1, reason: name);
        expect(out(test), contains('[test-real-sleep]'));
      }
    });

    test('a rule only looks inside its scope', () {
      final r = check(
        repo({'lib/src/other/a.dart': 'final x = FetchFailureKind.timeout;\n'}),
      );
      expect(r.exitCode, 0, reason: out(r));
    });
  });

  group('duplicate top-level names', () {
    const def = "String twice() => '';\n";

    test('the same public function in two files fails', () {
      final r = check(repo({'lib/a.dart': def, 'lib/b.dart': def}));
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/a.dart:1: [dup-top-level-name]'));
      expect(out(r), contains('lib/b.dart:1: [dup-top-level-name]'));
    });

    test('a name defined once passes', () {
      final r = check(
        repo({'lib/a.dart': def, 'lib/b.dart': "String other() => '';\n"}),
      );
      expect(r.exitCode, 0, reason: out(r));
    });

    test('markers on every definition pass', () {
      const marked =
          '// reuse-ok: dup-top-level-name: same name, other module\n$def';
      final r = check(repo({'lib/a.dart': marked, 'lib/b.dart': marked}));
      expect(r.exitCode, 0, reason: out(r));
    });

    test('a marker on only one definition still fails', () {
      const marked =
          '// reuse-ok: dup-top-level-name: same name, other module\n$def';
      final r = check(repo({'lib/a.dart': marked, 'lib/b.dart': def}));
      expect(r.exitCode, 1);
      expect(out(r), contains('lib/b.dart:1: [dup-top-level-name]'));
    });
  });

  group('fails closed', () {
    test('a pattern git cannot compile (grep exit 2) fails the gate', () {
      final text = File(script).readAsStringSync();
      const end = '# rules end\n';
      expect(text, contains(end));
      final broken = tempDir();
      final copy = File(p.join(broken.path, 'check_reuse'))
        ..writeAsStringSync(
          text.replaceFirst(end, 'broken-rule @@ ( @@ broken @@ lib/\n$end'),
        );
      final r = check(
        repo({'lib/a.dart': 'void f() {}\n'}),
        scriptPath: copy.path,
      );
      expect(r.exitCode, 2, reason: out(r));
      expect(out(r), contains('[broken-rule] grep failed'));
    });

    /// Runs the gate with a stub `git` whose grep says "no hit" (exit 1) after
    /// writing [stderrText] to stderr.
    ProcessResult gateWithStubGit(String stderrText) {
      final broken = tempDir();
      final bin = Directory(p.join(broken.path, 'bin'))..createSync();
      File(p.join(bin.path, 'git'))
        ..writeAsStringSync("#!/bin/sh\necho \"\$STUB_ERR\" >&2\nexit 1\n")
        ..createSync();
      Process.runSync('chmod', ['+x', p.join(bin.path, 'git')]);
      return Process.runSync(
        'bash',
        [
          script,
          repo({'lib/a.dart': 'void f() {}\n'}).path,
        ],
        environment: {
          'PATH': '${bin.path}:${Platform.environment['PATH']}',
          'STUB_ERR': stderrText,
        },
      );
    }

    test('a grep that exits 1 with a message on stderr fails the gate', () {
      final r = gateWithStubGit('oops');
      expect(r.exitCode, 2, reason: out(r));
      expect(out(r), contains('grep failed (exit 1): oops'));
    });

    test('only a missing scope folder warning is ignored', () {
      const warn = "warning: could not open directory 'lib/x/'";
      final missing = gateWithStubGit('$warn: No such file or directory');
      expect(missing.exitCode, 0, reason: out(missing));
      final denied = gateWithStubGit('$warn: Permission denied');
      expect(denied.exitCode, 2, reason: out(denied));
      expect(out(denied), contains('Permission denied'));
    });

    test('a directory that is not a git repo fails the gate', () {
      final r = check(tempDir());
      expect(r.exitCode, 2, reason: out(r));
      expect(out(r), contains('grep failed'));
    });
  });

  group('pattern lint', () {
    test('the lint flags a backslash class inside brackets', () {
      expect(_bracketBackslashClass(r'[^.\w]foo'), isTrue);
      expect(_bracketBackslashClass(r'[a-z\s]'), isTrue);
      expect(_bracketBackslashClass(r'\bfoo\s*[[:alnum:]_]+\('), isFalse);
      expect(_bracketBackslashClass(r'Future<[^>]*>\('), isFalse);
    });

    test('no rule pattern has \\w, \\s or \\d inside a bracket expression', () {
      final lines = _run(script, [
        '--list-patterns',
      ]).stdout.toString().trim().split('\n');
      expect(lines.length, ruleIds.length - 1);
      for (final l in lines) {
        final tab = l.indexOf('\t');
        final pattern = l.substring(tab + 1);
        expect(_bracketBackslashClass(pattern), isFalse, reason: l);
        expect(
          pattern,
          isNot(contains(r'\|')),
          reason: 'literal \\| in ${l.substring(0, tab)}',
        );
      }
    });
  });
}

/// Rules whose pattern has several top-level alternatives -> number of
/// alternatives (one canary line each).
const _alternatives = {
  'raw-snack-bar': 2,
  'raw-page-route': 3,
  'raw-alert-dialog': 2,
  'serial-chain': 3,
  'clock-text': 3,
  'time-of-day': 5,
  'byte-size': 2,
  'date-text': 3,
  'path-helper': 2,
  'mpv-property': 2,
  'play-request': 2,
  'config-bounds': 3,
  'text-fold': 2,
  'test-fake': 5,
  'test-settle-def': 8,
  'test-real-sleep': 5,
};

/// Every hilody_* package is a source package, but the design system and the
/// extension list of the app.
List<String> _sourcePackages(String repoRoot) {
  const others = {'hilody_ui', 'hilody_extensions'};
  return [
    for (final d in Directory(
      p.join(repoRoot, 'packages'),
    ).listSync().whereType<Directory>())
      if (p.basename(d.path).startsWith('hilody_') &&
          !others.contains(p.basename(d.path)) &&
          File(p.join(d.path, 'pubspec.yaml')).existsSync())
        p.basename(d.path),
  ]..sort();
}

ProcessResult _run(String script, List<String> args) =>
    Process.runSync('bash', [script, ...args]);

void _git(Directory root, List<String> args) {
  final r = Process.runSync('git', args, workingDirectory: root.path);
  if (r.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${r.stderr}');
  }
}

/// True when a POSIX bracket expression in [pattern] holds `\w`, `\s` or `\d`
/// (a literal backslash and letter there, not a class).
bool _bracketBackslashClass(String pattern) {
  final bracket = RegExp(r'\[\^?\]?(?:\[:[a-z]+:\]|[^\]])*\]');
  final bad = RegExp(r'\\[wWsSdD]');
  return bracket.allMatches(pattern).any((m) => bad.hasMatch(m[0]!));
}
