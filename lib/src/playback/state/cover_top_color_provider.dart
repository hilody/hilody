import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../media/domain/cover_files.dart';
import '../../media/domain/remote_covers.dart';
import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../media/state/remote_covers_provider.dart';
import '../../platform/state/platform_providers.dart';
import 'track_info_providers.dart';

final _log = Logger('coverTopColor');

/// The average colour of the top eighth of a song's cover, read from its
/// small picture; null while the song has none on disk.
final coverTopColorProvider = FutureProvider.autoDispose
    .family<ui.Color?, TrackId>((ref, id) async {
      final art = TrackArt.ofOrNone(
        await ref.watch(trackInfoProvider(id).future),
      );
      final key = art.coverKey;
      String? path;
      if (key != null && isCoverKey(key)) {
        path = p.join(
          ref.read(appPathsProvider).cacheDir.path,
          coverRelativePath(key, CoverSize.thumb),
        );
      } else if (art.remote case final remote?) {
        final result = await ref.watch(
          remoteCoverProvider((ref: remote, urgent: false)).future,
        );
        if (result is RemoteCoverFiles) path = result.thumbPath;
      }
      return path == null ? null : _topColor(File(path));
    });

Future<ui.Color?> _topColor(File file) async {
  const side = 8;
  try {
    final codec = await ui.instantiateImageCodec(
      await file.readAsBytes(),
      targetWidth: side,
      targetHeight: side,
    );
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData();
    image.dispose();
    codec.dispose();
    if (data == null) return null;
    var r = 0, g = 0, b = 0;
    for (var i = 0; i < side * 4; i += 4) {
      r += data.getUint8(i);
      g += data.getUint8(i + 1);
      b += data.getUint8(i + 2);
    }
    return ui.Color.fromARGB(255, r ~/ side, g ~/ side, b ~/ side);
  } on Object catch (e, s) {
    // The picture stands without it: the bar follows the theme's choice.
    _log.fine('cover colour not read', e, s);
    return null;
  }
}
