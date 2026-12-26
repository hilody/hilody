import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/seek_skin_providers.dart' show normalizeSkinDpr;
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../state/lyrics_code_art_provider.dart';
import 'code_skin.dart';
import 'scene_layer.dart' show LyricsSceneScope;

/// The decoded pictures of a skin, for the rows under it.
class CodeArtScope extends InheritedWidget {
  const CodeArtScope({super.key, required this.images, required super.child});

  /// By path in the package.
  final Map<String, ui.Image> images;

  static ui.Image? of(BuildContext context, String? path) =>
      context.dependOnInheritedWidgetOfExactType<CodeArtScope>()?.images[path];

  @override
  bool updateShouldNotify(CodeArtScope old) => old.images != images;
}

/// Decodes the pictures of [drawing]'s skin and hands them to [child]: of the
/// installed skin, or of the package being previewed.
class CodeArt extends ConsumerWidget {
  const CodeArt({super.key, required this.drawing, required this.child});

  final CodeDrawing drawing;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = drawing.skin;
    final paths = drawing.art.join('\n');
    final files =
        context.dependOnInheritedWidgetOfExactType<LyricsSceneScope>()?.files ??
        ref.watch(
          installedLyricsSkinsSourceProvider.select(
            (s) => s.value
                ?.where((r) => identical(r.spec, skin))
                .firstOrNull
                ?.scene,
          ),
        );
    final images = files == null
        ? null
        : ref
              .watch(
                lyricsCodeArtProvider((
                  files: files,
                  paths: paths,
                  dpr: normalizeSkinDpr(MediaQuery.devicePixelRatioOf(context)),
                )),
              )
              .value;
    return CodeArtScope(images: images ?? const {}, child: child);
  }
}
