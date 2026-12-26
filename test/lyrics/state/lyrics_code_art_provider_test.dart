import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/state/lyrics_code_art_provider.dart';
import 'package:hilody/src/lyrics/state/lyrics_scene_provider.dart';
import 'package:hilody/src/playback/data/seek_skin_loader.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_lyrics_source.dart';

/// Gives the pictures the test made, one decode per [gate].
class _Loader extends SeekSkinLoader {
  _Loader(this.images);

  final List<ui.Image> images;
  Completer<void>? gate;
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
    await gate?.future;
    if (refusals > 0) {
      refusals--;
      return const SkinImageRefused('timeout');
    }
    return SkinImageDecoded(images[_next++]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final files = LyricsSceneFiles('skin', (_) async => Uint8List(1));
  const art = LyricsArtList([
    (path: 'assets/a.png', width: 24, height: 24, full: false),
    (path: 'assets/b.png', width: 24, height: 24, full: false),
  ]);
  final key = (files: files, art: art, dpr: 1.0, strict: false);

  test('a picture a style needs and cannot read drops the skin', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final strict = (
      files: LyricsSceneFiles('broken', (_) async => null),
      art: art,
      dpr: 1.0,
      strict: true,
    );
    final held = container.listen(lyricsCodeArtProvider(strict), (_, _) {});
    await container.read(lyricsCodeArtProvider(strict).future);
    expect(container.read(lyricsSceneFailuresProvider), {'broken'});
    held.close();
  });

  testWidgets('a picture read or decoded too slowly drops no skin and is '
      'tried again', (tester) async {
    for (final slowRead in [true, false]) {
      final images = (await tester.runAsync(
        () async => [
          for (var i = 0; i < 2; i++)
            await createTestImage(width: 1, height: 1, cache: false),
        ],
      ))!;
      final loader = _Loader(images)..refusals = slowRead ? 0 : 1;
      var reads = 0;
      final strict = (
        files: LyricsSceneFiles('slow', (_) async {
          if (reads++ == 0 && slowRead) throw TimeoutException('read');
          return Uint8List(1);
        }),
        art: art,
        dpr: 1.0,
        strict: true,
      );
      final container = ProviderContainer(
        overrides: [seekSkinLoaderProvider.overrideWithValue(loader)],
      );
      final held = container.listen(lyricsCodeArtProvider(strict), (_, _) {});
      await tester.pump();
      expect(container.read(lyricsSceneFailuresProvider), isEmpty);
      expect(container.read(lyricsSkinSlowProvider), {'slow'});
      await tester.pump(const Duration(seconds: 11));
      await tester.pump();
      expect(held.read().value?.keys, ['assets/a.png', 'assets/b.png']);
      expect(container.read(lyricsSkinSlowProvider), isEmpty);
      container.dispose();
    }
  });

  testWidgets('lyrics opened while others wait for the timer try at once, and '
      'once for all that open together', (tester) async {
    var reads = 0;
    Completer<Uint8List?>? gate;
    final slow = (
      files: LyricsSceneFiles('slow', (_) {
        reads++;
        return gate?.future ?? Future.error(TimeoutException('read'));
      }),
      art: art,
      dpr: 1.0,
      strict: false,
    );
    final container = ProviderContainer();
    void watch() => container.listen(lyricsCodeArtProvider(slow), (_, _) {});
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

  test(
    'the pictures are disposed with the last lyrics that show them',
    () async {
      final images = [
        await createTestImage(width: 1, height: 1, cache: false),
        await createTestImage(width: 1, height: 1, cache: false),
      ];
      final container = ProviderContainer(
        overrides: [seekSkinLoaderProvider.overrideWithValue(_Loader(images))],
      );
      addTearDown(container.dispose);
      final held = container.listen(lyricsCodeArtProvider(key), (_, _) {});
      final shown = await container.read(lyricsCodeArtProvider(key).future);
      expect(shown.keys, ['assets/a.png', 'assets/b.png']);
      expect(images.map((i) => i.debugDisposed), everyElement(isFalse));

      held.close();
      await container.pump();
      expect(images.map((i) => i.debugDisposed), everyElement(isTrue));
    },
  );

  test('one that decodes after they are gone is disposed too', () async {
    final image = await createTestImage(width: 1, height: 1, cache: false);
    final loader = _Loader([image])..gate = Completer<void>();
    final container = ProviderContainer(
      overrides: [seekSkinLoaderProvider.overrideWithValue(loader)],
    );
    addTearDown(container.dispose);
    final held = container.listen(lyricsCodeArtProvider(key), (_, _) {});
    await container.pump();
    held.close();
    await container.pump();
    loader.gate!.complete();
    await pumpEventQueue();
    expect(image.debugDisposed, isTrue);
  });
}
