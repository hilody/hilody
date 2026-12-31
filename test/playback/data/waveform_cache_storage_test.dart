import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/waveform_cache.dart';

void main() {
  late Directory root;
  late Directory dir;
  late WaveformCache cache;

  setUp(() {
    root = Directory.systemTemp.createTempSync('waveform_storage');
    dir = Directory('${root.path}/v1');
    cache = WaveformCache(dir);
  });
  tearDown(() => root.deleteSync(recursive: true));

  void write(String path, int length) => File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(length, 0));

  test('an absent folder holds nothing', () async {
    expect(await cache.sizeBytes(), 0);
    await cache.clear();
  });

  test('measures and clears its own files only', () async {
    write('${dir.path}/a.kwf', 10);
    write('${dir.path}/b.kwf.tmp0', 5);
    write('${dir.path}/other.txt', 100);
    write('${root.path}/beside.kwf', 100);
    expect(await cache.sizeBytes(), 15);
    await cache.clear();
    expect(await cache.sizeBytes(), 0);
    expect(File('${dir.path}/other.txt').existsSync(), isTrue);
    expect(File('${root.path}/beside.kwf').existsSync(), isTrue);
  });

  test('clear reports a file it cannot delete, without its path', () async {
    write('${dir.path}/a.kwf', 10);
    Process.runSync('chmod', ['555', dir.path]);
    addTearDown(() => Process.runSync('chmod', ['755', dir.path]));
    await expectLater(
      cache.clear(),
      throwsA(isA<FileSystemException>().having((e) => e.path, 'path', isNull)),
    );
  });

  test('a link is neither counted nor followed', () async {
    write('${root.path}/music/song.kwf', 100);
    write('${dir.path}/a.kwf', 10);
    Link('${dir.path}/folder').createSync('${root.path}/music');
    Link('${dir.path}/file.kwf').createSync('${root.path}/music/song.kwf');
    expect(await cache.sizeBytes(), 10);
    await cache.clear();
    expect(File('${root.path}/music/song.kwf').existsSync(), isTrue);
  });
}
