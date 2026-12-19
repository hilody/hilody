import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/domain/seek_paint.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/state/seek_skin_providers.dart' show DecodedSkin;
import '../../../playback/ui/seek_style_render.dart';
import '../../../plugins/domain/skins/skin_limits.dart';
import '../../settings/ui/appearance/seek_bar_draw_views.dart';
import '../../settings/ui/appearance/seek_bar_previews.dart'
    show sampleSeekLevels;

/// Pixel ratio at which preview images are decoded and rasterised (2× -> 800×320).
const double skinPreviewPixelRatio = 2.0;

/// Logical width of the canonical preview frame in dp (400 dp @ 2× = 800 px).
const double skinPreviewLogicalWidth =
    seekbarPreviewWidth / skinPreviewPixelRatio;

/// Logical height of the canonical preview frame in dp (160 dp @ 2× = 320 px).
const double skinPreviewLogicalHeight =
    seekbarPreviewHeight / skinPreviewPixelRatio;

/// Logical size of [SkinPreviewFrame] (400×160 dp).
const Size skinPreviewLogicalSize = Size(
  skinPreviewLogicalWidth,
  skinPreviewLogicalHeight,
);

/// Inner width of the seek bar inside [SkinPreviewFrame]: 88 % of 400 dp =
/// 352 dp, so a 12 dp horizontal bleed on each side spans 376 dp inside the
/// 400 dp frame with clean surface margins.
const double skinPreviewBarWidth = skinPreviewLogicalWidth * 0.88;

/// Frozen timestamp used for preview snapshots (>= [skinMaxLife] = 3 s so
/// particle density has reached steady state).
const double skinPreviewFrozenTime = 3.0;

/// Canonical progress fraction (40 %) shown in preview snapshots.
const double skinPreviewProgress = 0.40;

const Duration _previewDuration = Duration(seconds: 100);

/// Canonical 400×160 dp (800×320 px at DPR 2) seekbar preview frame shared by
/// in-app export and the headless CLI renderer.
///
/// Takes explicit inputs with no Riverpod reads: always uses
/// [buildHilodyTheme], `surface` background, [SeekPaint.defaults],
/// [SeekStyleTuning.empty] for skins, [sampleSeekLevels], 40 % playing state,
/// [KSeekFrozenTime], and `MediaQuery(disableAnimations: false,
/// devicePixelRatio: 2, textScaler: TextScaler.noScaling)`.
class SkinPreviewFrame extends StatelessWidget {
  const SkinPreviewFrame({
    super.key,
    required this.draw,
    required this.decoded,
    required this.brightness,
    this.frozenTime = skinPreviewFrozenTime,
  });

  final SeekStyleDraw draw;
  final DecodedSkin decoded;
  final Brightness brightness;
  final double frozenTime;

  @override
  Widget build(BuildContext context) {
    final theme = buildHilodyTheme(brightness: brightness);
    final scheme = theme.colorScheme;
    final effectiveDraw = draw.skin != null
        ? seekStyleDrawOf(DrawnSkin(draw.skin!), SeekStyleTuning.empty)
        : draw;
    final render = renderSeekStyle(
      effectiveDraw,
      paint: SeekPaint.defaults,
      scheme: scheme,
      decodedSkin: decoded,
    );
    return MediaQuery(
      data: const MediaQueryData(
        size: skinPreviewLogicalSize,
        devicePixelRatio: skinPreviewPixelRatio,
        disableAnimations: false,
        highContrast: false,
        textScaler: TextScaler.noScaling,
      ),
      child: Theme(
        data: theme,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ExcludeSemantics(
            child: ExcludeFocus(
              child: IgnorePointer(
                child: KSeekFrozenTime(
                  time: frozenTime,
                  child: SizedBox(
                    width: skinPreviewLogicalWidth,
                    height: skinPreviewLogicalHeight,
                    child: ColoredBox(
                      color: scheme.surface,
                      child: Center(
                        child: SizedBox(
                          width: skinPreviewBarWidth,
                          height: seekBandHeight,
                          child: KSeekBleedFrame(
                            bleed: seekSkinBleedCard,
                            child: buildSeekDrawBar(
                              draw: effectiveDraw,
                              render: render,
                              position: _previewDuration * skinPreviewProgress,
                              duration: _previewDuration,
                              onSeek: (_) {},
                              playing: true,
                              animate: true,
                              skinBleed: seekSkinBleedCard,
                              levels: sampleSeekLevels,
                            ),
                          ),
                        ),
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
