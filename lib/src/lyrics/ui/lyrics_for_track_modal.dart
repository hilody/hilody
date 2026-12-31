import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../state/playing_lyrics_providers.dart';
import 'lyrics_for_track_body.dart';
import 'picker/lyrics_picker.dart';

/// Opens "Lời cho bài này" for [id]: a bottom sheet on the mobile shell, a
/// dialog of [KLayout.dialog] on the desktop shell, over every navigator.
///
/// With [followsPlaying] it closes, once, when the playing track changes or
/// playback stops (the Now Playing entry points). Without it the modal stays
/// on [id] (a song menu). Esc, Back, the close button and the scrim close it.
///
/// "Tìm lời trực tuyến…" opens the online lyrics picker stacked as a child over
/// this modal (receding this modal on mobile, or using Type B dialog stacking
/// on desktop). `←`, Back, Esc, `✕` and Cancel close only the picker back to
/// this modal. Picking online lyrics ("Dùng"), navigating out to
/// settings/plugins, or a playing-track change under [followsPlaying] closes
/// both the picker and this modal; when [stacked] is true (opened from a song
/// menu), this future resolves to `true` so the menu closes underneath too.
Future<bool> showLyricsForTrack(
  BuildContext context,
  TrackId id, {
  bool followsPlaying = false,
  bool stacked = false,
  VoidCallback? beforeNavigate,
}) => showKSheet<bool>(
  context,
  maxWidth: KLayout.dialog,
  desktopMaxHeight: double.infinity,
  useRootNavigator: true,
  stacked: stacked,
  builder: (_) => _LyricsForTrackModal(
    trackId: id,
    followsPlaying: followsPlaying,
    stacked: stacked,
    beforeNavigate: beforeNavigate,
  ),
).then((closeParent) => closeParent ?? false);

class _LyricsForTrackModal extends ConsumerStatefulWidget {
  const _LyricsForTrackModal({
    required this.trackId,
    required this.followsPlaying,
    required this.stacked,
    this.beforeNavigate,
  });

  final TrackId trackId;
  final bool followsPlaying;
  final bool stacked;
  final VoidCallback? beforeNavigate;

  @override
  ConsumerState<_LyricsForTrackModal> createState() =>
      _LyricsForTrackModalState();
}

class _LyricsForTrackModalState extends ConsumerState<_LyricsForTrackModal>
    with KModalCloseOnce<_LyricsForTrackModal> {
  /// Of the picker opened last. One key per opening: a picker still sliding
  /// out keeps its own when the next one opens.
  GlobalKey? _pickerTarget;
  bool _openingPicker = false;
  bool _trackChanged = false;
  ModalRoute<dynamic>? _pickerRoute;

  void _onTrackChanged() {
    if (_trackChanged) return;
    _trackChanged = true;
    final pickerRoute = _pickerRoute;
    if (pickerRoute != null && pickerRoute.isActive && pickerRoute.isCurrent) {
      pickerRoute.navigator?.pop();
    }
    requestModalClose(true);
  }

  @override
  void initState() {
    super.initState();
    if (!widget.followsPlaying) return;
    final track = playingLyricsProvider.select((p) => p.trackId);
    if (ref.read(track) != widget.trackId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onTrackChanged();
      });
      return;
    }
    ref.listenManual(track, (_, playing) {
      if (playing != widget.trackId) _onTrackChanged();
    });
  }

  /// "Tìm lời trực tuyến…": stacks the picker as a child over this modal so
  /// this modal recedes behind it and `←`/Back/`✕` return here.
  Future<void> _openPicker() async {
    if (closing || _openingPicker || _trackChanged) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || !route.isCurrent) return;
    _openingPicker = true;
    var navigated = false;
    ModalRoute<dynamic>? pushedPicker;
    try {
      final picked = await showLyricsPicker(
        context,
        widget.trackId,
        followsPlaying: widget.followsPlaying,
        stacked: true,
        toastTarget: _pickerTarget = GlobalKey(),
        onRoutePushed: (pushed) {
          pushedPicker = pushed;
          _pickerRoute = pushed;
        },
        onNavigate: () {
          navigated = true;
          requestModalClose(true);
          widget.beforeNavigate?.call();
        },
      );
      if (!mounted) return;
      if (picked != null || navigated || _trackChanged) {
        requestModalClose(true);
      }
    } finally {
      if (_pickerRoute == pushedPicker) _pickerRoute = null;
      _openingPicker = false;
    }
  }

  bool _closeForNavigation() {
    final closed = requestModalClose(true);
    if (!closed) return false;
    widget.beforeNavigate?.call();
    return true;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: KSheetToastHost(
      overBottom: true,
      child: LyricsForTrackBody(
        trackId: widget.trackId,
        close: requestModalClose,
        pickerContext: () => _pickerTarget?.currentContext,
        onFindOnline: () => unawaited(_openPicker()),
        onOpenSettings: widget.stacked || widget.beforeNavigate != null
            ? _closeForNavigation
            : null,
      ),
    ),
  );
}
