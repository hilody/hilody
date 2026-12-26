import 'dart:async';

import 'package:flutter/rendering.dart' show RenderObject, RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../playback/state/now_playing_panel.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/playback_time_row.dart';
import '../../../../playback/ui/track_cover.dart';
import '../../../../playback/ui/transport_buttons.dart';
import '../now_playing_seek_slot.dart';
import '../track_navigation.dart';
import 'now_playing_auto_hide.dart';
import 'now_playing_chrome.dart';

/// Style of the title under the cover.
TextStyle? desktopTitleStyle(BuildContext context) =>
    Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontWeight: FontWeight.bold);

/// Style of the artist and album lines.
TextStyle? desktopLineStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge;

/// Width and height of the Play disc in the transport row.
const double desktopPlayDiscSize = 48;

/// The column of the split body, or the whole cover-only body: the cover,
/// title with artist and album, the seek slot, the time row (elapsed, format
/// line, total) and the transport row (Shuffle, Previous, Play, Next, Repeat).
/// It keeps the header shown while the pointer is on it, while a pointer is
/// held on it (a seek drag) and while the Repeat menu is open. With
/// [pinBlockOnly] only the block (cover, text, controls) does, not the empty
/// sides of a wide body.
///
/// It is a block of fixed height ([SplitMetrics.blockHeight]) centred in the
/// column, so nothing moves when a title wraps or the album arrives late; a
/// window too short even for the smallest cover scales the block down.
class DesktopTrackColumn extends ConsumerWidget {
  const DesktopTrackColumn({
    super.key,
    required this.chrome,
    required this.metrics,
    this.pinBlockOnly = false,
  });

  final NowPlayingChrome chrome;
  final SplitMetrics metrics;

  /// Pin the chrome only while the pointer is on the block itself, not on the
  /// whole column (the cover-only view, where the column is the whole body).
  final bool pinBlockOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    if (trackId == null) return const SizedBox.shrink();
    final scaler = MediaQuery.textScalerOf(context);
    final textReserve = splitTextReserve(
      scaler,
      titleStyle: desktopTitleStyle(context),
      lineStyle: desktopLineStyle(context),
    );
    final block = FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: metrics.blockWidth,
        height: metrics.blockHeight,
        child: Column(
          children: [
            _Artwork(trackId: trackId, side: metrics.coverSide),
            const SizedBox(height: splitCoverGap),
            SizedBox(
              height: textReserve,
              child: Align(
                alignment: Alignment.topCenter,
                child: _TitleBlock(trackId: trackId, chrome: chrome),
              ),
            ),
            const SizedBox(height: splitSeekGap),
            // Band, time row and transport row share one length, which is
            // shorter than the block in the cover-only view.
            SizedBox(
              width: metrics.seekWidth,
              child: Column(
                children: [
                  NowPlayingSeekSlot(skinBleed: splitColumnPadding.left),
                  // Its own layer: the times repaint every second, not the
                  // cover and the title above.
                  const RepaintBoundary(child: PlaybackTimeRow()),
                  const SizedBox(height: splitTransportGap),
                  _TransportRow(chrome: chrome),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // A drag on the seek bar keeps the header shown until it ends.
    Widget pin(Widget child) =>
        AutoHidePin(controller: chrome, holdPointer: true, child: child);
    if (pinBlockOnly) {
      return Padding(
        padding: splitColumnPadding,
        child: Center(child: pin(block)),
      );
    }
    return pin(
      Padding(
        padding: splitColumnPadding,
        child: Center(child: block),
      ),
    );
  }
}

class _Artwork extends ConsumerWidget {
  const _Artwork({required this.trackId, required this.side});

  final TrackId trackId;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(trackId)).value;
    final radius = BorderRadius.circular(32);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: TrackCover(
        art: TrackArt.ofOrNone(info),
        size: CoverSize.full,
        dimension: side,
        radius: radius,
      ),
    );
  }
}

/// Title (two lines at most), then artist and album, each behind a small icon
/// and a link to its library page.
class _TitleBlock extends ConsumerWidget {
  const _TitleBlock({required this.trackId, required this.chrome});

  final TrackId trackId;
  final NowPlayingChrome chrome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(trackId)).value;
    // Already on that page: no route change closes Now Playing, so a link does.
    void close() => ref.read(nowPlayingPanelProvider.notifier).close();
    final artistTap = info == null
        ? null
        : artistLineTap(context, ref, trackId, info, beforeNavigate: close);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Title(title: info?.title ?? '', style: desktopTitleStyle(context)),
        if (info != null && canGoToArtist(info)) ...[
          const SizedBox(height: splitLineGap),
          _Line(
            icon: KIcons.artists,
            text: trackArtistNames(info).join(', '),
            // The header stays while the artist picker is open.
            onTap: artistTap == null
                ? null
                : () => unawaited(
                    chrome.whilePinned(
                      artistTap,
                      stillOwned: () => context.mounted,
                    ),
                  ),
          ),
        ],
        if (info != null && info.album != null) ...[
          const SizedBox(height: splitLineGap),
          _Line(
            icon: KIcons.album,
            text: info.album!,
            onTap: albumLineTap(
              context,
              ref,
              trackId,
              info,
              beforeNavigate: close,
            ),
          ),
        ],
      ],
    );
  }
}

/// The title, ellipsized after [splitTitleLines] lines; the full title is a
/// tooltip only when it does not fit.
class _Title extends StatefulWidget {
  const _Title({required this.title, required this.style});

  final String title;
  final TextStyle? style;

  @override
  State<_Title> createState() => _TitleState();
}

class _TitleState extends State<_Title> {
  final _textKey = GlobalKey();
  bool _exceeds = false;

  /// Reads the laid-out paragraph after each frame that rebuilt this widget
  /// (a new title, window size or text scale).
  void _measure() {
    if (!mounted) return;
    final paragraph = _firstParagraph(
      _textKey.currentContext?.findRenderObject(),
    );
    final exceeds = paragraph?.didExceedMaxLines ?? false;
    if (exceeds != _exceeds) setState(() => _exceeds = exceeds);
  }

  /// The first paragraph at or below [node], so a render object wrapped
  /// around the text cannot hide it.
  static RenderParagraph? _firstParagraph(RenderObject? node) {
    if (node is RenderParagraph) return node;
    RenderParagraph? found;
    node?.visitChildren((child) => found ??= _firstParagraph(child));
    return found;
  }

  @override
  Widget build(BuildContext context) {
    // A text scale change rebuilds this; a width change comes through the
    // size notification below.
    MediaQuery.textScalerOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final text = Text(
      widget.title,
      key: _textKey,
      maxLines: splitTitleLines,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: widget.style,
    );
    final body = _exceeds ? Tooltip(message: widget.title, child: text) : text;
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
        return false;
      },
      child: SizeChangedLayoutNotifier(child: body),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text, required this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.x2,
      children: [
        Icon(icon, size: splitLineIconSize, color: scheme.onSurfaceVariant),
        Flexible(
          child: Semantics(
            button: onTap != null ? true : null,
            child: KFocusInkWell(
              borderRadius: KRadius.xs,
              onTap: onTap,
              child: KMarqueeText(
                text,
                style: desktopLineStyle(context)
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shuffle, [Previous, Play, Next] and Repeat in a row of fixed height. The
/// Repeat menu opens upwards and may lie outside the column, so while it is
/// open it holds the header through [NowPlayingChrome.pinFloating].
class _TransportRow extends StatelessWidget {
  const _TransportRow({required this.chrome});

  final NowPlayingChrome chrome;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: splitTransportHeight,
        child: Center(
          child: KTransportRow(
            clusterGap: 20,
            start: const ShuffleButton(iconSize: KIconSize.md),
            cluster: const [
              PreviousButton(iconSize: KIconSize.lg, prominent: true),
              PlayPauseButton(
                filled: true,
                iconSize: KIconSize.md,
                size: desktopPlayDiscSize,
              ),
              NextButton(iconSize: KIconSize.lg, prominent: true),
            ],
            end: RepeatButton(
              iconSize: KIconSize.md,
              menuAbove: true,
              onMenuOpen: chrome.pinFloating,
              onMenuClose: chrome.unpinFloating,
            ),
          ),
        ),
      ),
    );
  }
}
