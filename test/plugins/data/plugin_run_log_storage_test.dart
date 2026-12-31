import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/logs/plugin_run_log.dart';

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
}
