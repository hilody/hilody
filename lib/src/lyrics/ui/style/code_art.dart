import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/seek_skin_providers.dart' show normalizeSkinDpr;
import '../../../plugins/domain/package/lyrics_spec.dart';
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

/// The files of [skin]: of the package being previewed, or of the installed
/// skin.
LyricsSceneFiles? watchSkinFiles(
  BuildContext context,
  WidgetRef ref,
  LyricsSpec? skin,
) =>
    context.dependOnInheritedWidgetOfExactType<LyricsSceneScope>()?.files ??
    ref.watch(
      installedLyricsSkinsSourceProvider.select(
        (s) =>
            s.value?.where((r) => identical(r.spec, skin)).firstOrNull?.scene,
      ),
    );

/// Decodes [art] of [skin] and hands the pictures to [child].
class CodeArt extends ConsumerWidget {
  const CodeArt({
    super.key,
    required this.skin,
    required this.art,
    this.strict = false,
    required this.child,
  });

  /// The pictures of a `code` skin.
  CodeArt.of(CodeDrawing drawing, {super.key, required this.child})
    : skin = drawing.skin,
      art = [
        for (final path in drawing.art)
          (path: path, width: codeArtBox, height: codeArtBox, full: false),
      ],
      strict = false;

  final LyricsSpec? skin;
  final List<LyricsArtRequest> art;
  final bool strict;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = art.isEmpty ? null : watchSkinFiles(context, ref, skin);
    final images = files == null
        ? null
        : ref
              .watch(
                lyricsCodeArtProvider((
                  files: files,
                  art: LyricsArtList(art),
                  dpr: normalizeSkinDpr(MediaQuery.devicePixelRatioOf(context)),
                  strict: strict,
                )),
              )
              .value;
    return CodeArtScope(images: images ?? const {}, child: child);
  }
}
