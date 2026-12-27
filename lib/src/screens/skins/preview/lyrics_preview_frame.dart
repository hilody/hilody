import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../lyrics/state/lyrics_code_art_provider.dart';
import '../../../lyrics/state/lyrics_scene_provider.dart';
import '../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../lyrics/ui/lyrics_line.dart';
import '../../../lyrics/ui/style/code_art.dart';
import '../../../lyrics/ui/style/code_skin.dart';
import '../../../lyrics/ui/style/dialog_skin.dart';
import '../../../lyrics/ui/style/lyrics_skin_paint.dart';
import '../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../lyrics/ui/style/scene_layer.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import 'lyrics_preview_sample.dart';
import 'skin_preview_capture.dart';
import 'skin_preview_frame.dart';

/// Size of the words in the preview picture.
const double _lineSize = 20;

/// The still 400×160 dp picture of a lyrics skin: the sung line of the sample
/// between the one before it and the next. No clock, nothing from the user's
/// settings.
class LyricsPreviewFrame extends StatelessWidget {
  const LyricsPreviewFrame({
    super.key,
    required this.spec,
    required this.brightness,
    this.scene,
    this.art = const {},
  });

  /// The decoded pictures of a code skin, owned by the caller.
  final Map<String, ui.Image> art;

  /// The decoded pictures of a scene skin, owned by the caller.
  final LyricsScenePictures? scene;

  final LyricsSpec spec;
  final Brightness brightness;

  Widget _row(LyricsStyleLook look, ValueNotifier<int> active, int index) {
    final row = LyricsLine(
      index: index,
      line: lyricsPreviewSample.lines[index],
      active: active,
      onTap: () {},
      size: _lineSize,
      dim: LyricsDim.light,
      align: look.aligned(LyricsAlign.style),
      look: look,
      bubbleMax: ({required big}) => 300,
      column: skinPreviewLogicalSize.width - 2 * KSpace.x4,
      // Only a style that marks the word being sung asks for a time.
      clock: look.clocksStill(index)
          ? AlwaysStoppedAnimation(lyricsPreviewStillAt)
          : null,
    );
    return index == lyricsPreviewStillLine
        ? look.stillRow(row, size: _lineSize)
        : row;
  }

  @override
  Widget build(BuildContext context) {
    final theme = buildHilodyTheme(brightness: brightness);
    final look = lyricsStyleLook(
      lyricsSkinBaseStyle(spec.kind),
      lyricsPreviewSample.lines,
      skin: spec,
    );
    final active = ValueNotifier(lyricsPreviewStillLine);
    final lines = ClipRect(
      // The sung line stays in the middle; the others run off.
      child: OverflowBox(
        maxHeight: double.infinity,
        child: Padding(
          padding: EdgeInsets.only(
            left: KSpace.x4,
            right: scene == null ? KSpace.x4 : lyricsSceneRoom,
          ),
          child: lyricsSkinFace(
            spec,
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = -1; i <= 1; i++)
                  _row(look, active, lyricsPreviewStillLine + i),
              ],
            ),
          ),
        ),
      ),
    );
    return Localizations(
      locale: const Locale('en'),
      delegates: AppLocalizations.localizationsDelegates,
      child: MediaQuery(
        data: const MediaQueryData(
          size: skinPreviewLogicalSize,
          devicePixelRatio: skinPreviewPixelRatio,
          disableAnimations: true,
          textScaler: TextScaler.noScaling,
        ),
        child: Theme(
          data: theme,
          child: Material(
            color: theme.colorScheme.surface,
            child: SizedBox.fromSize(
              size: skinPreviewLogicalSize,
              child: _behind(
                theme.colorScheme,
                CodeArtScope(images: art, child: look.stillPicture(lines)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [rows] with the scene behind them, lit down to the middle.
  Widget _behind(ColorScheme scheme, Widget rows) => switch (scene) {
    null => rows,
    final pictures => SceneTinted(
      image: pictures.rest,
      tint:
          lyricsSkinColour(spec.scene!.restTint, scheme) ??
          scheme.onSurfaceVariant,
      builder: (rest) => CustomPaint(
        painter: LyricsScenePainter(
          pictures: (rest: rest, played: pictures.played),
          tileHeight: spec.scene!.tileHeight,
          pixel: 1 / skinPreviewPixelRatio,
          place: () => (shift: 0, edge: skinPreviewLogicalSize.height / 2),
        ),
        child: rows,
      ),
    ),
  };
}

/// Light and dark 800×320 PNG pictures of the lyrics skin [spec].
Future<SkinPreviewPngPair> captureLyricsPreviewPair(
  LyricsSpec spec, {
  LyricsSceneFiles? files,
  ui.FlutterView? view,
  Future<LyricsScenePictures?> Function(LyricsSceneKey key) decode =
      decodeLyricsScene,
  Future<ui.Image?> Function(
        LyricsSceneFiles files,
        LyricsArtRequest request,
        double dpr,
      )
      decodeArt =
      decodeLyricsArt,
}) async {
  LyricsScenePictures? scene;
  if (spec.scene != null && files != null) {
    scene = await decode((
      files: files,
      scene: spec.scene!,
      under: lyricsSceneBeside,
      dpr: skinPreviewPixelRatio,
    ));
    // A picture without its scene is not the picture of the skin.
    if (scene == null) throw StateError('the scene took too long to decode');
  }
  final art = <String, ui.Image>{};
  Future<Uint8List> capture(Brightness brightness) => captureWidgetPng(
    Directionality(
      textDirection: TextDirection.ltr,
      child: LyricsPreviewFrame(
        spec: spec,
        brightness: brightness,
        scene: scene,
        art: art,
      ),
    ),
    logicalSize: skinPreviewLogicalSize,
    pixelRatio: skinPreviewPixelRatio,
    view: view,
  );
  try {
    if (files != null) {
      final drawing = DialogDrawing.of(spec);
      final requests = <LyricsArtRequest>{
        for (final path in CodeDrawing.of(spec).art)
          (path: path, width: codeArtBox, height: codeArtBox, full: false),
        // Both themes are drawn below.
        for (final brightness in Brightness.values) ...drawing.art(brightness),
      };
      for (final request in requests) {
        final image = await decodeArt(files, request, skinPreviewPixelRatio);
        // Nor one without a picture it brings.
        if (image == null) throw StateError('a picture did not decode');
        art[request.path] = image;
      }
    }
    return (
      light: await capture(Brightness.light),
      dark: await capture(Brightness.dark),
    );
  } finally {
    scene?.rest.dispose();
    scene?.played.dispose();
    for (final image in art.values) {
      image.dispose();
    }
  }
}
