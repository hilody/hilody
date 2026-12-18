import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/domain/plugin_seek_style.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/state/installed_seek_styles_provider.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../playback/state/seek_skin_providers.dart';
import '../../../playback/ui/seek_style_render.dart';
import '../../../plugins/domain/package/seekbar_spec.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import '../../settings/ui/appearance/seek_bar_previews.dart'
    show sampleSeekLevels;

/// "Xem trước" of an installed seek bar plugin (its page): the real band on a
/// pretend clock, as the plugin ships (no tuning of the user), in the page's
/// colours where the plugin has none. A plugin that cannot be read leaves the
/// card empty.
class InstalledSeekbarPreview extends ConsumerWidget {
  const InstalledSeekbarPreview({super.key, required this.installId});

  final String installId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(
      installedSeekStylesProvider.select((s) => s.value?.byId[installId]),
    );
    if (style == null || !style.isReadable) return const _PreviewCard();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final skin = ref.watch(seekSkinProvider(seekSkinKey(style, dpr)));
    return _PreviewCard(
      child: _PreviewBand(style: style, skin: skin),
    );
  }
}

/// "Xem trước" of a package that is not installed yet (the install screen):
/// same band, skin decoded from the held package's checked assets.
class PackageSeekbarPreview extends StatefulWidget {
  const PackageSeekbarPreview({
    super.key,
    required this.spec,
    required this.assets,
    this.name = '',
  });

  final SeekbarSpec spec;

  /// Checked assets by bare file name.
  final Map<String, Uint8List> assets;
  final String name;

  @override
  State<PackageSeekbarPreview> createState() => _PackageSeekbarPreviewState();
}

class _PackageSeekbarPreviewState extends State<PackageSeekbarPreview> {
  HeldSkinPackage? _held;
  double _dpr = 1;

  /// One held package per spec, assets and density: the provider compares it
  /// by identity, so a rebuild must not make a new one.
  HeldSkinPackage _heldFor(double dpr) {
    final held = _held;
    if (held != null &&
        identical(held.spec, widget.spec) &&
        identical(held.assets, widget.assets) &&
        _dpr == dpr) {
      return held;
    }
    _dpr = dpr;
    return _held = HeldSkinPackage(
      spec: widget.spec,
      assets: widget.assets,
      dpr: dpr,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dpr = normalizeSkinDpr(MediaQuery.devicePixelRatioOf(context));
    final style = InstalledSeekStyle(
      installId: 'preview',
      packageDir: null,
      name: widget.name,
      revision: 0,
      spec: widget.spec,
    );
    return _PreviewCard(
      child: Consumer(
        builder: (context, ref, _) => _PreviewBand(
          style: style,
          skin: ref.watch(packageSkinProvider(_heldFor(dpr))),
        ),
      ),
    );
  }
}

/// The card under the "Xem trước" title: the band, 72 dp tall, empty while
/// there is nothing to draw.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: KShape.of(KRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: seekBandHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
          child: KSeekBleedFrame(
            bleed: seekSkinBleedCard,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// The band: a seek bar of the plugin's base on its own clock. It takes no
/// input and has no slider semantics; under reduced motion the clock stays
/// paused, so the band is one still frame.
class _PreviewBand extends ConsumerStatefulWidget {
  const _PreviewBand({required this.style, required this.skin});

  final InstalledSeekStyle style;
  final AsyncValue<DecodedSkin> skin;

  @override
  ConsumerState<_PreviewBand> createState() => _PreviewBandState();
}

class _PreviewBandState extends ConsumerState<_PreviewBand>
    with SingleTickerProviderStateMixin {
  late final SeekPreviewClock _clock = SeekPreviewClock(vsync: this);

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clock.motionAllowed = !MediaQuery.disableAnimationsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final draw = seekStyleDrawOf(
      DrawnPlugin(widget.style),
      SeekStyleTuning.empty,
    );
    final render = renderSeekStyle(
      draw,
      paint: ref.watch(seekPaintProvider),
      scheme: scheme,
      decoded: widget.skin,
    );
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: ListenableBuilder(
              listenable: _clock,
              builder: (context, _) => _bar(draw, render),
            ),
          ),
        ),
      ),
    );
  }

  Widget _bar(SeekStyleDraw draw, SeekStyleRender render) {
    final position = _clock.position;
    final duration = _clock.duration;
    void noSeek(Duration _) {}
    final playing = _clock.playing;
    Widget wave(KSeekKind kind) => KWaveformSeekBar(
      position: position,
      duration: duration,
      onSeek: noSeek,
      levels: sampleSeekLevels,
      status: KWaveformStatus.ready,
      kind: kind,
      look: render.wave(draw),
      skin: render.skin,
      skinBleed: seekSkinBleedCard,
      playing: playing,
    );
    return switch (draw.base) {
      SeekBarStyle.bars => wave(KSeekKind.bars),
      SeekBarStyle.dots => wave(KSeekKind.dots),
      SeekBarStyle.line => wave(KSeekKind.line),
      SeekBarStyle.mirror => wave(KSeekKind.mirror),
      SeekBarStyle.squiggle => KSquiggleSeekBar(
        position: position,
        duration: duration,
        onSeek: noSeek,
        look: render.squiggle(draw),
        skin: render.skin,
        skinBleed: seekSkinBleedCard,
        playing: playing,
        levels: sampleSeekLevels,
      ),
      SeekBarStyle.strands => KStrandsSeekBar(
        position: position,
        duration: duration,
        onSeek: noSeek,
        look: render.strands(draw),
        skin: render.skin,
        skinBleed: seekSkinBleedCard,
        playing: playing,
        levels: sampleSeekLevels,
      ),
      SeekBarStyle.flat => KFlatStyledSeekBar(
        position: position,
        duration: duration,
        onSeek: noSeek,
        look: render.flat(draw),
        skin: render.skin,
        skinBleed: seekSkinBleedCard,
        playing: playing,
      ),
    };
  }
}
