import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/domain/lyrics_display_prefs.dart';
import '../../../lyrics/state/resolved_lyrics_style_provider.dart';
import '../../../lyrics/ui/lyrics_line.dart';
import '../../../lyrics/ui/style/lyrics_skin_paint.dart';
import '../../../lyrics/ui/style/lyrics_style_look.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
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
  });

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
      align: LyricsAlign.style,
      look: look,
      bubbleMax: ({required big}) => 300,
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
              child: ClipRect(
                // The sung line stays in the middle; the others run off.
                child: OverflowBox(
                  maxHeight: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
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
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Light and dark 800×320 PNG pictures of the lyrics skin [spec].
Future<SkinPreviewPngPair> captureLyricsPreviewPair(
  LyricsSpec spec, {
  ui.FlutterView? view,
}) async {
  Future<Uint8List> capture(Brightness brightness) => captureWidgetPng(
    Directionality(
      textDirection: TextDirection.ltr,
      child: LyricsPreviewFrame(spec: spec, brightness: brightness),
    ),
    logicalSize: skinPreviewLogicalSize,
    pixelRatio: skinPreviewPixelRatio,
    view: view,
  );
  return (
    light: await capture(Brightness.light),
    dark: await capture(Brightness.dark),
  );
}
