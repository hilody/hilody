import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../domain/playback_views.dart';
import '../domain/seek_bar_style.dart';
import '../domain/seek_paint.dart';
import '../domain/seek_style_draw.dart';
import '../domain/waveform.dart';
import '../state/playback_position_provider.dart';
import '../state/playback_providers.dart';
import 'play_mark_for.dart';
import 'playback_time_label.dart';
import '../state/playback_scrub_provider.dart';
import '../state/seek_bar_style_provider.dart';
import '../state/seek_skin_providers.dart';
import '../state/seek_skin_random_provider.dart';
import '../state/seek_style_draw_provider.dart';
import '../state/waveform_providers.dart';
import 'seek_bar_look.dart';
import 'seek_style_render.dart';
import '../../foundation/format/duration_clock.dart';

/// Waveform seek bar bound to the player: position in, `seek` out. Watching
/// the waveform here is what keeps the decoder busy: it runs only while one of
/// these is mounted in a style that [needsWaveform]. The style picks the bar:
/// the wave kinds a [KWaveformSeekBar] (dotted row until the playing entry's
/// status is known, then the shapes, or the ★ fallback track), the squiggle a
/// [KSquiggleSeekBar], the flat style a [KFlatStyledSeekBar]; the last two do
/// not watch the waveform unless the squiggle follows the music.
///
/// With [arc] the flat bar is bent along the round cover (see
/// [seekArcDrawProvider] for which style that draws).
///
/// A hold or drag is published as [playbackScrubProvider], so the elapsed
/// labels that follow it and the spoken value show the time under the finger.
/// A seek from the bar (release, tap, keys) keeps its target there while it
/// settles, so they go straight to it instead of showing the old position
/// until the player reports the new one: until the position is within
/// [seekLandedWindow] of the target, the entry changes, or
/// [seekSettleTimeoutProvider] passes.
class PlaybackWaveformSeekBar extends ConsumerStatefulWidget {
  const PlaybackWaveformSeekBar({
    super.key,
    this.skinBleed = 0,
    this.arc,
    this.onArcOut,
  });

  /// The cover edge to bend along; the bar then fills a box of the cover's
  /// width and [ArcGeometry.barHeight].
  final ArcGeometry? arc;

  /// How far the bent bar is out, 0 to 1 (see [KArcSeekBar.onOut]).
  final ValueChanged<double>? onArcOut;

  /// Horizontal room already included at each side of this bar's box for a
  /// plugin skin layer (see [KSeekBand.skinBleed]).
  final double skinBleed;

  @override
  ConsumerState<PlaybackWaveformSeekBar> createState() =>
      _PlaybackWaveformSeekBarState();
}

/// A published position this close to the seek target means the seek
/// landed (the controller's own landed window).
const Duration seekLandedWindow = Duration(seconds: 1);

typedef _RenderKey = (
  SeekStyleDraw,
  SeekPaint,
  ColorScheme,
  AsyncValue<DecodedSkin>?,
);

/// Caches one [SeekStyleRender] in widget state across position ticks until any
/// input changes or its decoded skin is disposed.
class _RenderCache {
  _RenderKey? _key;
  SeekStyleRender? _value;

  SeekStyleRender resolve(
    SeekStyleDraw draw, {
    required SeekPaint paint,
    required ColorScheme scheme,
    required AsyncValue<DecodedSkin>? decoded,
  }) {
    final nextKey = (draw, paint, scheme, decoded);
    final currentKey = _key;
    final currentValue = _value;
    final cachedSkin = currentKey?.$4?.value;
    if (currentValue != null &&
        currentKey == nextKey &&
        !(cachedSkin?.isDisposed ?? false)) {
      return currentValue;
    }
    final rendered = renderSeekStyle(
      draw,
      paint: paint,
      scheme: scheme,
      decoded: decoded,
    );
    _key = nextKey;
    _value = rendered;
    return rendered;
  }

  void clear() {
    _key = null;
    _value = null;
  }
}

class _PlaybackWaveformSeekBarState
    extends ConsumerState<PlaybackWaveformSeekBar> {
  late final PlaybackScrubNotifier _scrub;
  final _mainRender = _RenderCache();
  final _fallbackRender = _RenderCache();

  /// The target this bar wrote while its seek settles; null otherwise.
  PlaybackScrub? _settling;
  Timer? _settleTimer;

  @override
  void initState() {
    super.initState();
    _scrub = ref.read(playbackScrubProvider.notifier);
  }

  @override
  void dispose() {
    _mainRender.clear();
    _fallbackRender.clear();
    _settleTimer?.cancel();
    final settling = _settling;
    if (settling != null) {
      // Not while the tree is being torn down: after the frame.
      final scrub = _scrub;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => scrub.clear(settling),
      );
    }
    super.dispose();
  }

  void _onScrub(int? entryId, Duration? at) {
    _endSettle(clear: false);
    // A hold that ends because the bar is torn down (its gesture recognizer
    // gives the pointer up while the tree unmounts) reports during the
    // frame, when a provider must not change: say it after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      final scrub = _scrub;
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => scrub.report(entryId, at),
      );
      return;
    }
    _scrub.report(entryId, at);
  }

  void _onSeek(int? entryId, Duration to) {
    ref.read(playerControllerProvider).seek(to);
    _endSettle(clear: false);
    _settling = _scrub.report(entryId, to);
    if (_settling != null) {
      _settleTimer = Timer(ref.read(seekSettleTimeoutProvider), _endSettle);
    }
  }

  void _onPosition(PlaybackPosition? p) {
    final settling = _settling;
    if (settling == null) return;
    if (p == null ||
        p.entryId != settling.entryId ||
        (p.position - settling.at).abs() <= seekLandedWindow) {
      _endSettle();
    }
  }

  void _endSettle({bool clear = true}) {
    _settleTimer?.cancel();
    _settleTimer = null;
    final settling = _settling;
    _settling = null;
    if (clear && settling != null) _scrub.clear(settling);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(playbackPositionProvider, (_, next) => _onPosition(next.value));
    final pos = ref.watch(playbackPositionProvider).value;
    final position = pos?.position ?? Duration.zero;
    final duration = pos?.seekDuration;
    final positionEntry = pos?.entryId;
    final scrubbed = ref.watch(
      playbackScrubProvider.select((s) => scrubSecondsFor(s, positionEntry)),
    );
    final shown = scrubbed != null ? Duration(seconds: scrubbed) : position;
    final entry = ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
    final dpr = MediaQuery.devicePixelRatioOf(context);
    // Keep the current and next random skins pre-decoded while a seek bar is
    // mounted so track switches never flash an undecoded frame.
    ref.watch(seekRandomSkinPreloadProvider(dpr));
    // Pending (the stored style is a plugin or skin and the installed list
    // still loads): the slot keeps its height, nothing is drawn, no waveform
    // decoded.
    final arc = widget.arc;
    final main = ref.watch(
      arc == null ? seekRandomMainDrawProvider : seekArcDrawProvider,
    );
    if (main == null) {
      _mainRender.clear();
      _fallbackRender.clear();
      return const SizedBox.shrink();
    }
    final fallbackDraw = ref.watch(seekFallbackDrawProvider);
    final paint = ref.watch(seekPaintProvider);
    final scheme = Theme.of(context).colorScheme;
    final mainSkinStyle = main.skin;
    final fallbackSkinStyle = fallbackDraw?.skin;
    final isWave = waveSeekBarStyles.contains(main.base);
    // Skins are watched only for a skin that is drawn: the main one, and the ★
    // one only under a wave kind (the other kinds never show the ★).
    final mainSkin = mainSkinStyle != null
        ? ref.watch(seekSkinStyleProvider(seekSkinStyleKey(mainSkinStyle, dpr)))
        : null;
    final fallbackSkin = isWave && fallbackSkinStyle != null
        ? ref.watch(
            seekSkinStyleProvider(seekSkinStyleKey(fallbackSkinStyle, dpr)),
          )
        : null;
    final render = _mainRender.resolve(
      main,
      paint: paint,
      scheme: scheme,
      decoded: mainSkin,
    );
    final SeekStyleRender? fallbackRender;
    if (isWave && fallbackDraw != null) {
      fallbackRender = _fallbackRender.resolve(
        fallbackDraw,
        paint: paint,
        scheme: scheme,
        decoded: fallbackSkin,
      );
    } else {
      _fallbackRender.clear();
      fallbackRender = null;
    }
    // Moving styles and skins stand still while the player waits for sound.
    final started = ref.watch(isPlayingProvider);
    final waiting = ref.watch(isWaitingForSoundProvider);
    final playing = started && !waiting;
    // Not watched when no waveform is needed, so the decoder never starts for
    // a flat bar or a squiggle that does not follow the music.
    final loaded = main.needsWaveform ? ref.watch(waveformProvider) : null;
    final view = loaded?.value;
    // A view of another entry (or none yet, while the provider loads) is no
    // decision about this track: `unknown`, never the previous track's.
    final mine = view != null && view.entryId == entry;
    final ready = mine && view.status == WaveformStatus.ready;
    final status = !mine
        ? KWaveformStatus.unknown
        : switch (view.status) {
            WaveformStatus.computing => KWaveformStatus.computing,
            WaveformStatus.ready => KWaveformStatus.ready,
            WaveformStatus.none => KWaveformStatus.none,
          };
    final trackId = entry ?? pos?.entryId;
    final label = l10n.playbackSeek;
    final value = duration == null
        ? null
        : l10n.playbackPositionValue(formatClock(shown), formatClock(duration));
    // Hold or drag shows the time under the finger; a drag up cancels.
    final cancel = l10n.playbackSeekCancel;
    void onScrub(Duration? at) => _onScrub(positionEntry, at);
    void onSeek(Duration to) => _onSeek(positionEntry, to);

    return switch (main.base) {
      SeekBarStyle.flat when arc != null => KArcSeekBar(
        geometry: arc,
        track: trackId,
        // Also the settling target, so a release does not step back.
        position: shown,
        duration: duration,
        length: watchPlayingLength(ref),
        look: render.flat(main),
        skin: render.skin,
        playing: started,
        waiting: waiting,
        onOut: widget.onArcOut,
        timeLabel: formatClock,
        semanticLabel: label,
        semanticValue: value,
        cancelLabel: cancel,
        onScrub: onScrub,
        onSeek: onSeek,
      ),
      SeekBarStyle.flat => KFlatStyledSeekBar(
        track: trackId,
        position: position,
        duration: duration,
        look: render.flat(main),
        skin: render.skin,
        skinBleed: widget.skinBleed,
        playing: playing,
        semanticLabel: label,
        semanticValue: value,
        bubbleLabel: formatClock,
        cancelLabel: cancel,
        onScrub: onScrub,
        onSeek: onSeek,
      ),
      SeekBarStyle.squiggle => KSquiggleSeekBar(
        track: trackId,
        position: position,
        duration: duration,
        look: render.squiggle(main),
        skin: render.skin,
        skinBleed: widget.skinBleed,
        playing: playing,
        levels: ready ? view.levels : null,
        levelsDuration: ready ? Duration(milliseconds: view.durationMs) : null,
        semanticLabel: label,
        semanticValue: value,
        bubbleLabel: formatClock,
        cancelLabel: cancel,
        onScrub: onScrub,
        onSeek: onSeek,
      ),
      SeekBarStyle.strands => KStrandsSeekBar(
        track: trackId,
        position: position,
        duration: duration,
        look: render.strands(main),
        skin: render.skin,
        skinBleed: widget.skinBleed,
        playing: playing,
        levels: ready ? view.levels : null,
        levelsDuration: ready ? Duration(milliseconds: view.durationMs) : null,
        semanticLabel: label,
        semanticValue: value,
        bubbleLabel: formatClock,
        cancelLabel: cancel,
        onScrub: onScrub,
        onSeek: onSeek,
      ),
      SeekBarStyle.bars ||
      SeekBarStyle.dots ||
      SeekBarStyle.line ||
      SeekBarStyle.mirror => KWaveformSeekBar(
        track: trackId,
        position: position,
        duration: duration,
        status: status,
        kind: seekKindOf(main.base)!,
        look: render.wave(main),
        skin: render.skin,
        fallbackSkin: fallbackRender?.skin,
        skinBleed: widget.skinBleed,
        playing: playing,
        levels: ready ? view.levels : null,
        levelsDuration: ready ? Duration(milliseconds: view.durationMs) : null,
        fallback: _fallbackTrack(fallbackDraw, fallbackRender, playing),
        semanticLabel: label,
        semanticValue: value,
        bubbleLabel: formatClock,
        cancelLabel: cancel,
        onScrub: onScrub,
        onSeek: onSeek,
      ),
    };
  }

  /// The ★ style shown while the wave has no levels: a track (no input of its
  /// own) with that style's own options and colours. A squiggle that follows
  /// the music drifts there. A plugin ★ skin layer is hosted over the whole
  /// band via [KWaveformSeekBar.fallbackSkin]; while the plugin is still
  /// pending ([fallback] null) nothing is drawn.
  Widget Function(BuildContext, KSeekState) _fallbackTrack(
    SeekStyleDraw? fallback,
    SeekStyleRender? render,
    bool playing,
  ) {
    if (fallback == null || render == null) {
      return (context, state) => const SizedBox.shrink();
    }
    return (context, state) => switch (fallback.base) {
      SeekBarStyle.squiggle => KSquiggleTrack(
        state: state,
        look: render.squiggle(fallback, asFallback: true),
        playing: playing,
      ),
      SeekBarStyle.strands => KStrandsTrack(
        state: state,
        look: render.strands(fallback, asFallback: true),
        playing: playing,
      ),
      SeekBarStyle.flat ||
      SeekBarStyle.bars ||
      SeekBarStyle.dots ||
      SeekBarStyle.line ||
      SeekBarStyle.mirror => KFlatSeekTrack(
        state: state,
        look: render.flat(fallback),
        playing: playing,
      ),
    };
  }
}
