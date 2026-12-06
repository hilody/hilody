import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Self-test of `tool/check_names`: the real script runs against small temp
/// repos. `git grep` reads tracked files, so the repos only `git add`; nothing
/// is committed and no git identity is needed.
///
/// The old names are built from parts so this file does not trip the gate.
final _oldOrg = ['kanaru', '313'].join();
final _oldAppId = ['io.github.', _oldOrg, '.kanaru', '_community'].join();
final _oldName = ['Kan', 'aru'].join();
final _oldLower = _oldName.toLowerCase();

void main() {
  late String script;
  final temps = <Directory>[];

  setUpAll(() {
    script = p.absolute('..', 'check_names');
    expect(
      File(script).existsSync(),
      isTrue,
      reason: 'run from tool/architecture_lint',
    );
  });

  tearDownAll(() {
    for (final d in temps) {
      d.deleteSync(recursive: true);
    }
  });

  /// A git repo with [files] (path -> content), all tracked.
  Directory repo(Map<String, String> files) {
    final root = Directory.systemTemp.createTempSync('check_names_');
    temps.add(root);
    _git(root, ['init', '-q']);
    for (final e in files.entries) {
      File(p.join(root.path, e.key))
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    if (files.isNotEmpty) _git(root, ['add', ...files.keys]);
    return root;
  }

  ProcessResult check(Directory root, {Map<String, String>? environment}) =>
      Process.runSync('bash', [script, root.path], environment: environment);

  String err(ProcessResult r) => '${r.stderr}';

  test('a clean tree passes, internal names included', () {
    final r = check(
      repo({
        'lib/a.dart':
            "import 'package:kanaru/x.dart';\n"
            "const channel = 'kanaru/documents';\n"
            "const title = 'Hilody';\n"
            'class ${_oldName}Logo {}\n'
            'void run$_oldName() {}\n',
        'test/a_test.dart': "const artist = '$_oldName Fixture';\n",
      }),
    );
    expect(r.exitCode, 0, reason: err(r));
  });

  test('the old org fails anywhere in the tree', () {
    final r = check(repo({'test/fixture.json': '{"author": "$_oldOrg"}\n'}));
    expect(r.exitCode, 1);
    expect(err(r), contains('old org or app id: test/fixture.json:1:'));
  });

  test('the old platform id fails', () {
    final r = check(
      repo({'android/app/build.gradle.kts': 'applicationId = "$_oldAppId"\n'}),
    );
    expect(r.exitCode, 1);
    expect(err(r), contains('android/app/build.gradle.kts'));
  });

  test('the old name fails in every place users see', () {
    for (final path in [
      'lib/l10n/parts/app_en.arb',
      'lib/src/shell/ui/top_bar.dart',
      'android/app/src/main/AndroidManifest.xml',
      'linux/runner/my_application.cc',
      'packaging/linux/app.desktop',
      'README.md',
      'LICENSE',
      'rust/crates/kanaru_plugin_runtime/src/globals/no_eval.rs',
    ]) {
      final r = check(repo({path: 'Welcome to $_oldName\n'}));
      expect(r.exitCode, 1, reason: path);
      expect(err(r), contains('old app name: $path:1:'), reason: path);
    }
  });

  test('the old name in lowercase fails in platform files', () {
    for (final MapEntry(key: path, value: line) in {
      'linux/runner/my_application.cc':
          'gtk_window_set_title(window, "$_oldLower");',
      'packaging/linux/app.desktop': 'Exec=$_oldLower %U',
      'packaging/linux/app.metainfo.xml': '<binary>$_oldLower</binary>',
      'linux/CMakeLists.txt': 'set(BINARY_NAME "$_oldLower")',
      'android/app/build.gradle.kts': 'applicationId = "io.$_oldLower.app"',
      'android/app/src/main/AndroidManifest.xml':
          'android:label="${_oldName.toUpperCase()}"',
    }.entries) {
      final r = check(repo({path: '$line\n'}));
      expect(r.exitCode, 1, reason: path);
      expect(
        err(r),
        contains('old app name (platform, any case): $path:1:'),
        reason: path,
      );
    }
  });

  test('internal names in platform files pass', () {
    final r = check(
      repo({
        'android/app/src/main/AndroidManifest.xml':
            'android:icon="@drawable/ic_stat_$_oldLower"\n',
        'linux/CMakeLists.txt': 'list(APPEND PLUGINS rust_lib_$_oldLower)\n',
        'linux/flutter/generated_plugins.cmake': 'rust_lib_$_oldLower\n',
        'lib/a.dart': "const channel = '$_oldLower/documents';\n",
      }),
    );
    expect(r.exitCode, 0, reason: err(r));
  });

  test('the old name in lowercase outside platform files passes', () {
    final r = check(
      repo({
        'lib/a.dart': "import 'package:$_oldLower/x.dart';\n",
        'rust/crates/x/src/lib.rs': 'const T: &str = "$_oldLower-lyrics";\n',
      }),
    );
    expect(r.exitCode, 0, reason: err(r));
  });

  test('the old name outside the visible places passes', () {
    final r = check(
      repo({
        'test/a_test.dart': "const s = '$_oldName';\n",
        'docs/history.md': '$_oldName\n',
      }),
    );
    expect(r.exitCode, 0, reason: err(r));
  });

  test('history files may keep every old name', () {
    final r = check(
      repo({
        'CHANGELOG.md': '$_oldName $_oldOrg $_oldAppId\n',
        'docs/project-changelog.md': '$_oldName $_oldOrg\n',
      }),
    );
    expect(r.exitCode, 0, reason: err(r));
  });

  test('a git failure is reported, not taken as clean', () {
    final notRepo = Directory.systemTemp.createTempSync('check_names_');
    temps.add(notRepo);
    // Stop git at the temp dir's parent, so a git work tree above the temp
    // folder (TMPDIR inside a checkout) cannot answer for it.
    final r = check(
      notRepo,
      environment: {
        ...Platform.environment,
        'GIT_CEILING_DIRECTORIES': notRepo.parent.path,
      },
    );
    expect(r.exitCode, 2, reason: err(r));
  });
}

void _git(Directory root, List<String> args) {
  final r = Process.runSync('git', args, workingDirectory: root.path);
  if (r.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${r.stderr}');
  }
}
