import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/lyrics/state/lyric_portrait_provider.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';

import '../../support/test_app_paths.dart';

const _id = TrackId(1);
const _cover = 'aa/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

TrackInfo _info({String? artist, List<String> artists = const []}) => TrackInfo(
  id: _id,
  title: 'Song',
  status: TrackAvailability.present,
  relPath: 'song.flac',
  artist: artist,
  artists: artists,
  coverKey: _cover,
);

/// A dark picture, its left quarter white: the middle of it is dark all over.
Future<File> _picture() async {
  final dir = Directory.systemTemp.createTempSync('tones');
  addTearDown(() => dir.deleteSync(recursive: true));
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(
      const ui.Rect.fromLTWH(0, 0, 48, 48),
      ui.Paint()..color = const ui.Color(0xFF282828),
    )
    ..drawRect(
      const ui.Rect.fromLTWH(0, 0, 9, 48),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
  final image = await recorder.endRecording().toImage(48, 48);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return File('${dir.path}/picture.png')
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

/// The portrait of [info] when the user chose a picture for [pictured] only,
/// read once [files] has answered.
Future<LyricPortrait> _portrait(
  TrackInfo info, {
  String? pictured,
  Stream<File?>? files,
}) async {
  final picture = File('artist.jpg');
  final container = ProviderContainer(
    overrides: [
      trackInfoProvider.overrideWith((ref, id) => Stream.value(info)),
      customCoverFileProvider.overrideWith(
        (ref, item) =>
            files ??
            Stream.value(
              pictured != null &&
                      item ==
                          (
                            kind: CustomCoverKind.artist,
                            itemKey: ArtistKey(pictured).encode(),
                          )
                  ? picture
                  : null,
            ),
      ),
    ],
  );
  addTearDown(container.dispose);
  final sub = container.listen(lyricPortraitProvider(_id), (_, _) {});
  await pumpEventQueue();
  return sub.read();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the picture chosen for the first artist', () async {
    final shown = await _portrait(
      _info(artist: 'Adele, Sia', artists: ['Adele', 'Sia']),
      pictured: 'adele',
    );
    expect(shown.artist?.path, 'artist.jpg');
  });

  test('the first artist of a text that names several', () async {
    final shown = await _portrait(
      _info(artist: 'Adele feat. Sia'),
      pictured: 'adele',
    );
    expect(shown.artist?.path, 'artist.jpg');
  });

  test('without a picture of that artist, the cover of the song', () async {
    final shown = await _portrait(
      _info(artists: ['Adele', 'Sia']),
      pictured: 'sia',
    );
    expect(shown.artist, isNull);
    expect(shown.cover.coverKey, _cover);
  });

  test(
    'the tones of a picture, of its middle alone when cut from it',
    () async {
      final file = await _picture();

      final container = ProviderContainer();
      addTearDown(container.dispose);
      Future<PictureTones?> tones(bool crop) {
        final of = pictureTonesProvider((path: file.path, crop: crop));
        container.listen(of, (_, _) {});
        return container.read(of.future);
      }

      final whole = (await tones(false))!;
      expect(whole.low, closeTo(40, 1));
      expect(whole.mid, closeTo(40, 1));
      expect(whole.high, closeTo(255, 1));
      expect((await tones(true))!.high, closeTo(40, 1));
    },
  );

  // Grey levels by their share of the picture, in columns.
  for (final (name, levels, least, most) in [
    ('a flat light ground', [(.6, 205), (.25, 150), (.15, 40)], .15, .85),
    ('a flat dark ground', [(.65, 20), (.2, 140), (.15, 230)], .15, .85),
    ('a full range', [for (var i = 0; i < 12; i++) (1 / 12, i * 23)], .4, .6),
    // Nothing to part: the light colour, never the dark one.
    ('one colour', [(1.0, 90)], 1.0, 1.0),
    ('one colour and specks', [(.02, 75), (.96, 90), (.02, 105)], .98, 1.0),
  ]) {
    test('two tones of a picture with $name both show', () async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      var from = 0.0;
      for (final (share, grey) in levels) {
        canvas.drawRect(
          ui.Rect.fromLTWH(from * 480, 0, share * 480 + 1, 480),
          ui.Paint()..color = ui.Color.fromARGB(255, grey, grey, grey),
        );
        from += share;
      }
      final image = await recorder.endRecording().toImage(480, 480);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = Directory.systemTemp.createTempSync('cut');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/p.png')
        ..writeAsBytesSync(png!.buffer.asUint8List());

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final of = pictureTonesProvider((path: file.path, crop: false));
      container.listen(of, (_, _) {});
      final cut = (await container.read(of.future))!.mid;
      final light = levels
          .where((l) => l.$2 > cut)
          .fold(0.0, (sum, l) => sum + l.$1);
      expect(light, inInclusiveRange(least - .001, most + .001));
    });
  }

  test('a picture is measured once', () async {
    final file = await _picture();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final of = pictureTonesProvider((path: file.path, crop: false));
    final first = container.listen(of, (_, _) {});
    await container.read(of.future);
    first.close();
    await pumpEventQueue();
    file.deleteSync();
    container.listen(of, (_, _) {});
    expect((await container.read(of.future))?.high, closeTo(255, 1));
  });

  for (final (name, chosen, high) in [
    ('the cover, cut from its middle', false, 40),
    ('the artist picture, whole', true, 255),
  ]) {
    test('the tones of a portrait are those of $name', () async {
      final picture = await _picture();
      final cache = picture.parent;
      File('${cache.path}/${coverRelativePath(_cover, CoverSize.thumb)}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(picture.readAsBytesSync());
      final container = ProviderContainer(
        overrides: [
          appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
          lyricPortraitProvider.overrideWith(
            (ref, id) => (
              artist: chosen ? picture : null,
              searching: false,
              cover: TrackArt.ofOrNone(_info()),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final tones = portraitTonesProvider(_id);
      container.listen(tones, (_, _) {});
      expect((await container.read(tones.future))!.high, closeTo(high, 1));
    });
  }

  test('a picture that is not there has no tones', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final of = pictureTonesProvider((path: 'no-such.png', crop: false));
    container.listen(of, (_, _) {});
    expect(await container.read(of.future), isNull);
  });

  test('the cover of the song while the picture is looked for', () async {
    final files = StreamController<File?>();
    addTearDown(files.close);
    final shown = await _portrait(_info(artist: 'Adele'), files: files.stream);
    expect(shown.artist, isNull);
    expect(shown.cover.coverKey, _cover);
    expect(shown.searching, isTrue);
  });
}
