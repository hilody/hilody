import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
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

/// Gives the pictures the test made: no real decode under a fake clock.
class _Loader extends SeekSkinLoader {
  _Loader(this.images);

  final List<ui.Image> images;
  var _next = 0;

  /// Decodes that time out before one gives a picture.
  var refusals = 0;

  @override
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) async {
    if (refusals > 0) {
      refusals--;
      return const SkinImageRefused('timeout');
    }
    return SkinImageDecoded(images[_next++]);
  }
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

  testWidgets('a scene a busy machine was too slow for is not broken: it is '
      'tried again, later each time', (tester) async {
    final images = (await tester.runAsync(
      () async => [
        for (var i = 0; i < 2; i++)
          await createTestImage(width: 168, height: 300, cache: false),
      ],
    ))!;
    var reads = 0;
    final key = (
      files: LyricsSceneFiles('slow', (_) async {
        if (++reads <= 2) throw TimeoutException('read');
        return Uint8List(1);
      }),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    final container = ProviderContainer(
      overrides: [seekSkinLoaderProvider.overrideWithValue(_Loader(images))],
    );
    final watching = container.listen(lyricsSceneProvider(key), (_, _) {});
    await tester.pump();
    expect(reads, 1);
    expect(watching.read().value, isNull);
    expect(container.read(lyricsSceneFailuresProvider), isEmpty);
    expect(container.read(lyricsSkinSlowProvider), {'slow'});

    await tester.pump(const Duration(seconds: 9));
    expect(reads, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(reads, 2);
    await tester.pump(const Duration(seconds: 18));
    expect(reads, 2);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(watching.read().value, isNotNull);
    expect(container.read(lyricsSkinSlowProvider), isEmpty);
    container.dispose();
  });

  testWidgets('a picture decoded too slowly does not break the scene', (
    tester,
  ) async {
    final images = (await tester.runAsync(
      () async => [
        for (var i = 0; i < 2; i++)
          await createTestImage(width: 168, height: 300, cache: false),
      ],
    ))!;
    final key = (
      files: LyricsSceneFiles('slow', (_) async => Uint8List(1)),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    final container = ProviderContainer(
      overrides: [
        seekSkinLoaderProvider.overrideWithValue(_Loader(images)..refusals = 1),
      ],
    );
    final watching = container.listen(lyricsSceneProvider(key), (_, _) {});
    await tester.pump();
    expect(container.read(lyricsSceneFailuresProvider), isEmpty);
    expect(container.read(lyricsSkinSlowProvider), {'slow'});

    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(watching.read().value, isNotNull);
    container.dispose();
  });

  testWidgets('lyrics opened while others wait for the timer try at once, and '
      'once for all that open together', (tester) async {
    var reads = 0;
    Completer<Uint8List?>? gate;
    final key = (
      files: LyricsSceneFiles('slow', (_) {
        reads++;
        return gate?.future ?? Future.error(TimeoutException('read'));
      }),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    final container = ProviderContainer();
    void watch() => container.listen(lyricsSceneProvider(key), (_, _) {});
    watch();
    await tester.pump();
    expect(reads, 1);

    gate = Completer();
    watch();
    watch();
    await tester.pump(const Duration(milliseconds: 1));
    expect(reads, 2);
    watch();
    await tester.pump(const Duration(milliseconds: 1));
    expect(reads, 2);
    container.dispose();
  });

  testWidgets('nothing is tried while no lyrics show the skin, and they try at '
      'once when they show again', (tester) async {
    var reads = 0;
    final key = (
      files: LyricsSceneFiles('slow', (_) async {
        reads++;
        throw TimeoutException('read');
      }),
      scene: _scene,
      under: 72.0,
      dpr: 1.0,
    );
    final container = ProviderContainer();
    final watching = container.listen(lyricsSceneProvider(key), (_, _) {});
    await tester.pump();
    watching.close();
    await tester.pump(const Duration(minutes: 10));
    expect(reads, 1);
    container.listen(lyricsSceneProvider(key), (_, _) {});
    await tester.pump();
    expect(reads, 2);
    container.dispose();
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
