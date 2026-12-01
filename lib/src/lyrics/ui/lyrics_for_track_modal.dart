import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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
Future<void> showLyricsForTrack(
  BuildContext context,
  TrackId id, {
  bool followsPlaying = false,
}) {
  Widget content(BuildContext _) =>
      _LyricsForTrackModal(trackId: id, followsPlaying: followsPlaying);
  if (FormFactor.of(context) == FormFactor.desktop) {
    return showKDialog<void>(
      context,
      maxWidth: KLayout.dialog,
      // The 440 dp cap already leaves room to the window edges, so the
      // dialog's own side inset must not shrink it.
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(vertical: KSpace.x6),
        child: content(context),
      ),
    );
  }
  return showKSheet<void>(context, useRootNavigator: true, builder: content);
}

class _LyricsForTrackModal extends ConsumerStatefulWidget {
  const _LyricsForTrackModal({
    required this.trackId,
    required this.followsPlaying,
  });

  final TrackId trackId;
  final bool followsPlaying;

  @override
  ConsumerState<_LyricsForTrackModal> createState() =>
      _LyricsForTrackModalState();
}

class _LyricsForTrackModalState extends ConsumerState<_LyricsForTrackModal>
    with KModalCloseOnce<_LyricsForTrackModal> {
  @override
  void initState() {
    super.initState();
    if (widget.followsPlaying) {
      ref.listenManual(playingLyricsProvider.select((p) => p.trackId), (
        _,
        playing,
      ) {
        if (playing != widget.trackId) requestModalClose();
      });
    }
  }

  /// "Tìm lời trực tuyến…": the modal closes and the picker opens in its
  /// place; ← of the picker opens this modal again. The navigator's context
  /// is kept because this one is gone once the modal pops.
  void _openPicker() {
    final navigator = Navigator.of(context);
    final id = widget.trackId;
    final follows = widget.followsPlaying;
    if (!requestModalClose()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      unawaited(
        showLyricsPicker(
          navigator.context,
          id,
          followsPlaying: follows,
          onBack: () {
            if (!navigator.mounted) return;
            unawaited(
              showLyricsForTrack(
                navigator.context,
                id,
                followsPlaying: follows,
              ),
            );
          },
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: LyricsForTrackBody(
      trackId: widget.trackId,
      close: requestModalClose,
      onFindOnline: _openPicker,
    ),
  );
}
