import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show clampDouble, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/seek_skin_providers.dart' show normalizeSkinDpr;
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import '../../state/lyrics_scene_provider.dart';
import 'lyrics_skin_paint.dart';

/// Finds the pictures of a scene (tests read their painter).
const Key lyricsSceneKey = ValueKey('lyrics-scene');

/// Height of the soft edge between the two pictures.
const double _fade = 48;

/// Room the words leave for the scene.
const double lyricsSceneRoom = 96;

/// The strip under the words beside a scene: a little more than they leave.
const double lyricsSceneBeside = lyricsSceneWidth - 90;

/// The narrowest column of words beside a scene, and the text scale from which
/// the words take the whole width.
const double _narrowColumn = 200;
const double _bigText = 1.6;

/// Whether the words of an area [width] wide, [left] from its left edge, run
/// over the whole scene.
bool lyricsSceneFull(double width, double left, TextScaler scaler) =>
    scaler.scale(10) >= 10 * _bigText ||
    width - left - lyricsSceneRoom < _narrowColumn;

/// The files of a scene that is not installed: the preview of a package.
class LyricsSceneScope extends InheritedWidget {
  const LyricsSceneScope({
    super.key,
    required this.files,
    required super.child,
  });

  final LyricsSceneFiles files;

  @override
  bool updateShouldNotify(LyricsSceneScope old) => old.files != files;
}

/// How far the pictures have moved, and where the light ends: above it the
/// `played` picture, below it the tinted `rest`. Either may be infinite.
typedef LyricsScenePlace = ({double shift, double edge});

/// The scene of [skin] along the right edge of its box; nothing while its
/// pictures are being decoded.
class LyricsSceneLayer extends ConsumerWidget {
  const LyricsSceneLayer({
    super.key,
    required this.skin,
    required this.under,
    required this.place,
    this.repaint,
  });

  final LyricsSpec skin;

  /// Width of the strip under the words in a box [width] wide.
  final double Function(double width) under;

  /// Asked while painting, with a box that lies where the pictures do.
  final LyricsScenePlace Function(RenderBox box) place;
  final Listenable? repaint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scene = skin.scene!;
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
    if (files == null) return const SizedBox.expand();
    final scheme = Theme.of(context).colorScheme;
    final tint =
        lyricsSkinColour(scene.restTint, scheme) ?? scheme.onSurfaceVariant;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return KAreaBuilder(
      builder: (context, area) => Consumer(
        builder: (context, ref, _) {
          final pictures = ref
              .watch(
                lyricsSceneProvider((
                  files: files,
                  scene: scene,
                  under: under(area.width),
                  dpr: normalizeSkinDpr(dpr),
                )),
              )
              .value;
          if (pictures == null) return const SizedBox.expand();
          return SceneTinted(
            image: pictures.rest,
            tint: tint,
            builder: (rest) => RepaintBoundary(
              child: CustomPaint(
                key: lyricsSceneKey,
                painter: LyricsScenePainter(
                  pictures: (rest: rest, played: pictures.played),
                  tileHeight: scene.tileHeight,
                  pixel: 1 / dpr,
                  place: () {
                    final box = context.findRenderObject();
                    return box is RenderBox && box.hasSize
                        ? place(box)
                        : (shift: 0, edge: double.negativeInfinity);
                  },
                  repaint: repaint,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// [image] filled with [tint], keeping its alpha. The caller owns the result.
ui.Image tintedSceneTile(ui.Image image, Color tint) {
  final recorder = ui.PictureRecorder();
  Canvas(
    recorder,
  ).drawImage(image, Offset.zero, Paint()..colorFilter = skinTintFilter(tint));
  final picture = recorder.endRecording();
  final tinted = picture.toImageSync(image.width, image.height);
  picture.dispose();
  return tinted;
}

/// Tints [image] once for each picture and colour: a filter on the painter's
/// shader would run over the whole tile again at every frame.
class SceneTinted extends StatefulWidget {
  const SceneTinted({
    super.key,
    required this.image,
    required this.tint,
    required this.builder,
  });

  final ui.Image image;
  final Color tint;
  final Widget Function(ui.Image tinted) builder;

  @override
  State<SceneTinted> createState() => _SceneTintedState();
}

class _SceneTintedState extends State<SceneTinted> {
  late ui.Image _tinted = tintedSceneTile(widget.image, widget.tint);

  @override
  void didUpdateWidget(SceneTinted old) {
    super.didUpdateWidget(old);
    if (identical(old.image, widget.image) && old.tint == widget.tint) return;
    // What was painted with it keeps its own hold on the pixels.
    _tinted.dispose();
    _tinted = tintedSceneTile(widget.image, widget.tint);
  }

  @override
  void dispose() {
    _tinted.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_tinted);
}

class LyricsScenePainter extends CustomPainter {
  LyricsScenePainter({
    required this.pictures,
    required this.tileHeight,
    required this.pixel,
    required this.place,
    super.repaint,
  });

  final LyricsScenePictures pictures;
  final double tileHeight;

  /// One pixel of the screen.
  final double pixel;
  final LyricsScenePlace Function() place;

  /// What the last paint used.
  @visibleForTesting
  LyricsScenePlace? drawn;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final at = drawn = place();
    double onPixel(double y) =>
        (clampDouble(y, -_fade, size.height + _fade) / pixel).round() * pixel;
    final edge = clampDouble(at.edge, -_fade, size.height + _fade);
    final top = onPixel(edge - _fade / 2);
    final bottom = onPixel(edge + _fade / 2);
    const width = lyricsSceneWidth;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(size.width - width, 0);
    void tiles(ui.Image image, Rect rect) {
      if (rect.height <= 0) return;
      withSkinTiles(
        image,
        tile: Size(width, tileHeight),
        axis: Axis.vertical,
        shift: at.shift % tileHeight,
        draw: (paint) => canvas.drawRect(rect, paint..isAntiAlias = false),
      );
    }

    final height = size.height;
    tiles(pictures.played, Rect.fromLTRB(0, 0, width, math.min(top, height)));
    tiles(pictures.rest, Rect.fromLTRB(0, math.max(bottom, 0), width, height));
    final band = Rect.fromLTRB(
      0,
      math.max(top, 0),
      width,
      math.min(bottom, height),
    );
    if (band.height > 0) {
      // The two add up to one picture: what lies under the words stays as dim.
      Paint fading(Color from, Color to) => Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          Offset(0, edge - _fade / 2),
          Offset(0, edge + _fade / 2),
          [from, to],
        );
      const clear = Color(0x00FFFFFF);
      const full = Color(0xFFFFFFFF);
      canvas.saveLayer(band, Paint());
      tiles(pictures.rest, band);
      canvas
        ..drawRect(band, fading(clear, full))
        ..saveLayer(band, Paint()..blendMode = BlendMode.plus);
      tiles(pictures.played, band);
      canvas
        ..drawRect(band, fading(full, clear))
        ..restore()
        ..restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LyricsScenePainter old) => true;
}
