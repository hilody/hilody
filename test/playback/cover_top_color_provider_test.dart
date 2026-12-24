import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/cover_files.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/state/cover_top_color_provider.dart';
import 'package:hilody/src/playback/state/track_info_providers.dart';
import 'package:path/path.dart' as p;

import '../support/test_app_paths.dart';

void main() {
  test('the colour is read from the top of the cover\'s small file', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const key = 'ab/0123456789abcdef0123456789abcdef';
    final cache = Directory.systemTemp.createTempSync('top_colour');
    addTearDown(() => cache.deleteSync(recursive: true));
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(const ui.Color(0xFF000000), ui.BlendMode.src)
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, 64, 32),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
    final image = await recorder.endRecording().toImage(64, 64);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    File(p.join(cache.path, coverRelativePath(key, CoverSize.thumb)))
      ..createSync(recursive: true)
      ..writeAsBytesSync(png.buffer.asUint8List());
    const id = TrackId(1);
    final container = ProviderContainer(
      overrides: [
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
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(coverTopColorProvider(id), (_, _) {});
    addTearDown(sub.close);
    expect(
      await container.read(coverTopColorProvider(id).future),
      const ui.Color(0xFFFFFFFF),
    );
  });
}
