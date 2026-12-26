import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';

const LyricsScene _scene = (
  rest: 'assets/r.png',
  played: 'assets/p.png',
  tileHeight: 300,
  restTint: null,
);

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const ui.Rect.fromLTWH(0, 0, 168, 300),
    ui.Paint()..color = const ui.Color(0xFF000000),
  );
  final image = await recorder.endRecording().toImage(168, 300);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<int> _alpha(ui.Image image, int x) async {
  final data = (await image.toByteData())!;
  return data.getUint8((10 * image.width + x) * 4 + 3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a tenth of the picture stays under the words, and nothing of it lives '
      'once no one watches', () async {
    final bytes = await _png();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final key = (
      files: LyricsSceneFiles('a', (_) async => bytes),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    final watching = container.listen(lyricsSceneProvider(key), (_, _) {});
    final pictures = (await container.read(lyricsSceneProvider(key).future))!;
    expect(await _alpha(pictures.rest, 0), closeTo(26, 1));
    expect(await _alpha(pictures.played, 71), closeTo(26, 1));
    expect(await _alpha(pictures.played, 80), closeTo(140, 12));
    expect(await _alpha(pictures.played, 90), 255);
    watching.close();
    await Future<void>.delayed(Duration.zero);
    expect(pictures.rest.debugDisposed, isTrue);
    expect(pictures.played.debugDisposed, isTrue);
  });

  test('the whole width is dimmed when the words run over it', () async {
    final bytes = await _png();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final key = (
      files: LyricsSceneFiles('b', (_) async => bytes),
      scene: _scene,
      under: lyricsSceneWidth,
      dpr: 1.0,
    );
    container.listen(lyricsSceneProvider(key), (_, _) {});
    final pictures = (await container.read(lyricsSceneProvider(key).future))!;
    expect(await _alpha(pictures.played, 167), closeTo(26, 1));
  });

  test('a read that timed out once is tried again', () async {
    final bytes = await _png();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var reads = 0;
    final key = (
      files: LyricsSceneFiles('slow', (_) async {
        if (reads++ == 0) throw TimeoutException('read');
        return bytes;
      }),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    container.listen(lyricsSceneProvider(key), (_, _) {});
    expect(await container.read(lyricsSceneProvider(key).future), isNotNull);
    expect(container.read(lyricsSceneFailuresProvider), isEmpty);
  });

  test(
    'a scene that cannot be decoded is remembered and gives nothing',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final key = (
        files: LyricsSceneFiles('broken', (_) async => Uint8List(3)),
        scene: _scene,
        under: 72.0,
        dpr: 1.0,
      );
      container.listen(lyricsSceneProvider(key), (_, _) {});
      expect(await container.read(lyricsSceneProvider(key).future), isNull);
      expect(container.read(lyricsSceneFailuresProvider), {'broken'});
    },
  );
}
