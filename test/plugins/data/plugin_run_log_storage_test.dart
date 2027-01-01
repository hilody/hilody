import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/logs/plugin_run_log.dart';
import 'package:hilody/src/plugins/domain/logs/run_log_event.dart';

void main() {
  late Directory root;
  late PluginRunLog log;
  final id = 'plugin-${'a' * 32}';

  setUp(() {
    root = Directory.systemTemp.createTempSync('plugin_log_storage');
    log = PluginRunLog(Directory('${root.path}/plugin-logs'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  void write(String name, int length) => File('${root.path}/$name')
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(length, 0));

  test('measures and clears the log files only', () async {
    expect(await log.sizeBytes(), 0);
    write('plugin-logs/$id.jsonl', 10);
    write('plugin-logs/$id.jsonl.1', 5);
    write('plugin-logs/notes.txt', 100);
    write('beside.jsonl', 100);
    expect(await log.sizeBytes(), 15);
    await log.clear();
    expect(await log.sizeBytes(), 0);
    expect(File('${root.path}/plugin-logs/notes.txt').existsSync(), isTrue);
    expect(File('${root.path}/beside.jsonl').existsSync(), isTrue);
  });

  test('clear also drops writes still waiting', () async {
    for (var i = 0; i < 20; i++) {
      log.append(
        RunLogEvent(
          time: DateTime.utc(2026),
          installId: id,
          pluginName: 'Plugin',
          version: '1',
          script: 'lyrics.search',
          kind: runLogKindOk,
        ),
      );
    }
    await log.clear();
    await log.whenIdle();
    expect(log.fileOf(id)!.existsSync(), isFalse);
  });

  /// Sets the mode of the log folder for this test only.
  void restrict(String mode) {
    final path = '${root.path}/plugin-logs';
    Process.runSync('chmod', [mode, path]);
    addTearDown(() => Process.runSync('chmod', ['755', path]));
  }

  final withoutPath = throwsA(
    isA<FileSystemException>().having((e) => e.path, 'path', anyOf(isNull, '')),
  );

  test('clear reports a file it cannot delete', () async {
    write('plugin-logs/$id.jsonl', 10);
    restrict('555');
    await expectLater(log.clear(), withoutPath);
  });

  test('clear reports a folder it cannot list', () async {
    write('plugin-logs/$id.jsonl', 10);
    restrict('000');
    await expectLater(log.clear(), withoutPath);
  });
}
