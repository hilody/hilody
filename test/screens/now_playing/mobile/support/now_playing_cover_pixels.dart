import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:hilody/src/playback/ui/track_cover.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/cover_swiper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../../support/async_settle.dart';
import '../../../../support/test_app_paths.dart';

/// The pixels of the whole window at [points].
Future<List<Color>> windowPixels(
  WidgetTester tester,
  List<Offset> points,
) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final colors = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final data = (await image.toByteData())!;
    final out = [
      for (final p in points)
        () {
          final i = (p.dy.floor() * image.width + p.dx.floor()) * 4;
          return Color.fromARGB(
            255,
            data.getUint8(i),
            data.getUint8(i + 1),
            data.getUint8(i + 2),
          );
        }(),
    ];
    image.dispose();
    return out;
  });
  return colors!;
}

/// Writes a plain [color] cover under [cache] in every size; returns its key.
Future<String> writePlainCover(
  WidgetTester tester,
  Directory cache,
  Color color,
) async {
  const key = 'ab/0123456789abcdef0123456789abcdef';
  await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(color, BlendMode.src);
    final image = await recorder.endRecording().toImage(64, 64);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    for (final size in CoverSize.values) {
      File(p.join(cache.path, coverRelativePath(key, size)))
        ..createSync(recursive: true)
        ..writeAsBytesSync(png.buffer.asUint8List());
    }
  });
  return key;
}

/// Overrides under which every song has a plain [color] cover on disk.
Future<List<Override>> plainCoverOverrides(
  WidgetTester tester,
  Color color,
) async {
  final cache = Directory.systemTemp.createTempSync('bleed_cover');
  addTearDown(() => cache.deleteSync(recursive: true));
  final key = await writePlainCover(tester, cache, color);
  return [
    appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
    trackInfoProvider.overrideWith(
      (ref, id) => Stream.value(
        TrackInfo(
          id: id,
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'a.mp3',
          coverKey: key,
        ),
      ),
    ),
  ];
}

/// The icons the panel asks of the status bar; null when it asks nothing.
Brightness? statusBarIcons(WidgetTester tester) {
  final region = find.byWidgetPredicate(
    (w) =>
        w is AnnotatedRegion<SystemUiOverlayStyle> &&
        w.value.statusBarIconBrightness != null &&
        w.value.systemNavigationBarIconBrightness == null &&
        w.child is SizedBox,
  );
  if (region.evaluate().isEmpty) return null;
  return tester
      .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region)
      .value
      .statusBarIconBrightness;
}

/// Waits until the playing song's plain cover is drawn: it is read from disk,
/// which takes as long as it takes.
Future<void> waitForPlainCover(WidgetTester tester) async {
  await pumpUntil(tester, () {
    final images = tester.widgetList<RawImage>(
      find.descendant(
        of: find
            .descendant(
              of: find.byType(CoverSwiper),
              matching: find.byType(TrackCover),
            )
            .first,
        matching: find.byType(RawImage),
      ),
    );
    return images.isNotEmpty && images.every((i) => i.image != null);
  }, what: 'the cover');
}
