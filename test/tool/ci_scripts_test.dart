import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The shell of the runners and workflows, run against fake tools.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('hilody_ci_scripts'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void script(String path, String body) {
    File('${tmp.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/usr/bin/env bash\n$body\n');
    Process.runSync('chmod', ['+x', '${tmp.path}/$path']);
  }

  group('repeat-tests merge step', () {
    ProcessResult merge(String results, {int summaryExit = 0}) {
      final yml = File('.github/workflows/repeat-tests.yml').readAsStringSync();
      final step = yml.substring(yml.indexOf('- name: Merge'));
      final run = step.substring(step.indexOf('run: |\n') + 'run: |\n'.length);
      script('tool/repeat_tests.sh', 'echo TABLE; exit $summaryExit');
      // GitHub's default shell for `run` is `bash -e`.
      return Process.runSync(
        'bash',
        ['-e', '-c', run],
        workingDirectory: tmp.path,
        environment: {
          'RESULTS': results,
          'FILES': 'test/a_test.dart',
          'TOTAL': '4',
          'GITHUB_STEP_SUMMARY': '${tmp.path}/summary.md',
        },
      );
    }

    String summary() {
      final file = File('${tmp.path}/summary.md');
      return file.existsSync() ? file.readAsStringSync() : '';
    }

    test('a red repeat run still prints the table, then fails', () {
      expect(merge('success failure').exitCode, 1);
      expect(summary(), contains('TABLE'));
    });

    test('a red summary fails', () {
      expect(merge('success success', summaryExit: 1).exitCode, 1);
    });

    test('all green passes', () {
      expect(merge('success success').exitCode, 0);
    });

    test('without the file list there is nothing to summarize', () {
      expect(merge('failure skipped').exitCode, 1);
      expect(summary(), isEmpty);
    });
  });

  group('integration_test.sh android', () {
    String phone(String path) => '${tmp.path}/phone/$path';
    File log() => File('${tmp.path}/adb.log');

    ProcessResult run({
      int sdk = 33,
      String grant = 'true',
      String flutter = 'sleep 2',
      List<String> args = const [],
      String? tmpdir,
    }) {
      for (final name in ['integration_test.sh', 'android_writable_sdk.sh']) {
        script('repo/tool/$name', File('tool/$name').readAsStringSync());
      }
      File('${tmp.path}/repo/pubspec.yaml').createSync();
      File('${tmp.path}/repo/integration_test/a_test.dart')
          .createSync(recursive: true);
      File('${tmp.path}/repo/integration_test/fixtures/music/a.mp3')
          .createSync(recursive: true);
      Directory('${tmp.path}/sdk/packages/integration_test/android')
          .createSync(recursive: true);
      script('sdk/bin/flutter', flutter);
      // The "phone": `shell` runs here, with /sdcard moved under the temp dir.
      script('bin/adb', r'''
shift 2
case $1 in
  push) cp -a "$2" "${3/\/sdcard/$PHONE}" ;;
  shell)
    shift
    command=$*
    PATH=$PHONE_BIN:$PATH bash -c "${command//\/sdcard/$PHONE}"
    ;;
esac''');
      script('phone-bin/pm', '''
if [ "\$1" = grant ]; then
  echo "grant \$3" >>"\$LOG"
  $grant
else
  echo package:x
fi''');
      script('phone-bin/getprop', 'echo $sdk');
      script('phone-bin/content', 'true');
      return Process.runSync(
        'bash',
        ['${tmp.path}/repo/tool/integration_test.sh', ...args, 'android'],
        environment: {
          'PATH':
              '${tmp.path}/bin:${tmp.path}/sdk/bin:'
              '${Platform.environment['PATH']}',
          'PHONE': '${tmp.path}/phone',
          'PHONE_BIN': '${tmp.path}/phone-bin',
          'LOG': log().path,
          'TMPDIR': ?tmpdir,
        },
      );
    }

    setUp(() => Directory(phone('Music')).createSync(recursive: true));

    test('a run removes the folder it made', () {
      final r = run();
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(Directory(phone('Music/hilody-it')).existsSync(), isFalse);
    });

    test('kept fixtures are replaced by the next run', () {
      expect(run(args: ['--keep-fixtures']).exitCode, 0);
      expect(File(phone('Music/hilody-it/a.mp3')).existsSync(), isTrue);
      expect(run().exitCode, 0);
    });

    test('a folder it did not make is left alone', () {
      final other = File(phone('Music/hilody-it/mine.mp3'))
        ..createSync(recursive: true);
      final r = run();
      expect(r.exitCode, isNot(0));
      expect(r.stderr, contains('shell rm -rf /sdcard/Music/hilody-it'));
      expect(other.existsSync(), isTrue);
    });

    test('a refused SDK setup keeps the previous run\'s fixtures', () {
      expect(run(args: ['--keep-fixtures']).exitCode, 0);
      File('${tmp.path}/repo/pubspec_overrides.yaml').createSync();
      Process.runSync('chmod', [
        'a-w',
        '${tmp.path}/sdk/packages/integration_test',
      ]);
      addTearDown(
        () => Process.runSync('chmod', [
          'u+w',
          '${tmp.path}/sdk/packages/integration_test',
        ]),
      );
      expect(run().exitCode, isNot(0));
      expect(File(phone('Music/hilody-it/a.mp3')).existsSync(), isTrue);
    });

    group('with a read-only SDK', () {
      File override() => File('${tmp.path}/repo/pubspec_overrides.yaml');
      File seen() => File('${tmp.path}/seen.yaml');
      const build = r'''
if [ "$1" = test ]; then cp pubspec_overrides.yaml ../seen.yaml; exit 1; fi''';

      void sdkMode(String mode) => Process.runSync('chmod', [
        mode,
        '${tmp.path}/sdk/packages/integration_test',
      ]);

      ProcessResult readOnly() {
        Directory('${tmp.path}/sdk/packages/integration_test/android')
            .createSync(recursive: true);
        Directory('${tmp.path}/repo').createSync();
        sdkMode('a-w');
        addTearDown(() => sdkMode('u+w'));
        // The backups live under TMPDIR; keep them inside this test's folder.
        return run(flutter: build, tmpdir: tmp.path);
      }

      void write(String text) => override()
        ..createSync(recursive: true)
        ..writeAsStringSync(text);

      List<File> backups() => tmp
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('pubspec_overrides.yaml.orig'))
          .toList();

      test('an existing override is merged and restored after a red run', () {
        // No final newline: the appended entry must still start a line.
        const own = 'dependency_overrides:\n  # local\n  a:\n    path: ../a';
        write(own);
        final r = readOnly();
        expect(r.exitCode, 1, reason: '${r.stderr}');
        expect(
          seen().readAsStringSync(),
          startsWith('$own\n  integration_test:\n    path: '),
        );
        expect(override().readAsStringSync(), own);
        expect(backups(), isEmpty);
      });

      test('without an override none is left behind', () {
        readOnly();
        expect(seen().readAsStringSync(), contains('integration_test:'));
        expect(override().existsSync(), isFalse);
      });

      for (final (name, text) in [
        ('empty', ''),
        ('another first key', 'name: x\n'),
        ('four-space entries', 'dependency_overrides:\n    a: any\n'),
        ('a second top key', 'dependency_overrides:\n  a: any\nname: x\n'),
        ('a killed run', 'dependency_overrides:\n  integration_test:\n'),
      ]) {
        test('refuses $name and changes nothing', () {
          write(text);
          final r = readOnly();
          expect(r.exitCode, isNot(0));
          expect(r.stderr, contains('cannot add to pubspec_overrides.yaml'));
          expect(override().readAsStringSync(), text);
          expect(seen().existsSync(), isFalse);
        });
      }

      test('a refusal keeps and names the backup of a killed run', () {
        write('dependency_overrides:\n  a: any\n');
        // The run dies during the build, before cleanup can restore.
        Directory('${tmp.path}/sdk/packages/integration_test/android')
            .createSync(recursive: true);
        Directory('${tmp.path}/repo').createSync(recursive: true);
        sdkMode('a-w');
        addTearDown(() => sdkMode('u+w'));
        // Its granter goes too: left alive it would hold the output pipe.
        run(
          flutter: r'''
if [ "$1" = test ]; then
  for c in $(pgrep -P "$PPID"); do [ "$c" = $$ ] || kill -9 "$c"; done
  kill -9 "$PPID"
fi''',
          tmpdir: tmp.path,
        );
        final backup = backups().single;
        final r = run(tmpdir: tmp.path);
        expect(r.stderr, contains(backup.path));
        expect(backup.readAsStringSync(), 'dependency_overrides:\n  a: any\n');
      });
    });

    test('API 32 and lower get the storage permission', () {
      expect(run(sdk: 32).exitCode, 0);
      final granted = log().readAsStringSync();
      expect(granted, contains('READ_EXTERNAL_STORAGE'));
      expect(granted, isNot(contains('READ_MEDIA')));
    });

    test('API 33 gets the media permissions', () {
      expect(run().exitCode, 0);
      final granted = log().readAsStringSync();
      expect(granted, contains('READ_MEDIA_AUDIO'));
      expect(granted, contains('READ_MEDIA_IMAGES'));
      expect(granted, isNot(contains('READ_EXTERNAL_STORAGE')));
    });

    test('a grant that keeps failing is reported', () {
      final r = run(grant: 'exit 1', flutter: 'sleep 4');
      expect(r.stderr, contains('keeps failing'));
    });

    test('cleanup finishes when the granter has already gone', () {
      // The grant kills its own loop; the run is then interrupted.
      final r = run(
        grant: r'''
# The topmost ancestors running the script are the script and its granter.
p=$$; chain=()
while [ "$p" -gt 1 ]; do
  grep -qa "${PHONE%/phone}/repo/tool/integration_test" "/proc/$p/cmdline" && chain+=("$p")
  p=$(ps -o ppid= -p "$p" | tr -d " ")
done
kill "${chain[-2]}"''',
        flutter: r'sleep 2; kill -TERM "$PPID"',
      );
      expect(r.exitCode, 143, reason: '${r.stderr}');
      expect(Directory(phone('Music/hilody-it')).existsSync(), isFalse);
    });
  });

  test('no integration test writes under a personal home folder', () {
    for (final f in Directory('integration_test').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      expect(f.readAsStringSync(), isNot(contains("'/home/")), reason: f.path);
    }
  });
}
