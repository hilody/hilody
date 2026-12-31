import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/free_space.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('df'));
  tearDown(() => dir.delete(recursive: true));

  Future<String> script(String body) async {
    final file = File('${dir.path}/df.sh');
    await file.writeAsString('#!/bin/sh\n$body\n', flush: true);
    await Process.run('chmod', ['+x', file.path]);
    return file.path;
  }

  test('reads the available column, spaces in names included', () {
    expect(
      parseDfAvailableBytes(
        'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
        '/dev/my disk 1000 400 600 40% /mnt/a b\n',
      ),
      600 * 1024,
    );
    expect(parseDfAvailableBytes('x 10 12 -2 100% /\n'), 0);
    expect(parseDfAvailableBytes('nothing here'), isNull);
  });

  test('asks the real df', () async {
    expect(await freeSpaceBytes(dir), greaterThan(0));
  });

  test('a failing or missing df is unknown, not an error', () async {
    expect(await freeSpaceBytes(Directory('${dir.path}/absent')), isNull);
    expect(await freeSpaceBytes(dir, executable: '${dir.path}/none'), isNull);
  });

  // Last: a hung answer turns asking off for the rest of this run.
  test('a hung df is killed and not asked again', () async {
    final hang = await script('exec sleep 30');
    expect(
      await freeSpaceBytes(
        dir,
        executable: hang,
        timeout: const Duration(milliseconds: 100),
      ),
      isNull,
    );
    expect(await freeSpaceBytes(dir), isNull);
  });
}
