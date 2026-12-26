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
      expect(run().exitCode, isNot(0));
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
