import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/local_file_check_io.dart';
import 'package:hilody/src/playback/domain/local_file_check.dart';

void main() {
  test('a file is found, a deleted one is missing', () async {
    final dir = await Directory.systemTemp.createTemp('hilody_check');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/a.flac').writeAsBytes([1]);

    expect(await checkLocalFile(file.path), LocalFileState.found);
    await file.delete();
    expect(await checkLocalFile(file.path), LocalFileState.missing);
  });

  test('a check that hangs or throws counts as missing', () async {
    expect(
      await checkLocalFile(
        '/x',
        limit: const Duration(milliseconds: 10),
        exists: (_) => Completer<bool>().future,
      ),
      LocalFileState.missing,
    );
    expect(
      await checkLocalFile(
        '/x',
        exists: (_) => Future.error(const FileSystemException('no')),
      ),
      LocalFileState.missing,
    );
  });

  test('a blocked permission is asked before the file', () async {
    var asked = 0;
    expect(
      await checkLocalFile(
        '/x',
        audioBlocked: () async => true,
        exists: (_) async {
          asked++;
          return true;
        },
      ),
      LocalFileState.noPermission,
    );
    expect(asked, 0);
    expect(
      await checkLocalFile(
        '/x',
        audioBlocked: () => Future.error(StateError('no')),
        exists: (_) async => true,
      ),
      LocalFileState.found,
    );
  });
}
