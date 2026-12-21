import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/track_id.dart';
import '../../../state/playing_lyrics_providers.dart';
import '../shown_translation.dart';
import 'translate_body.dart';
import 'translate_frame.dart';

/// Opens "Dịch lời" for [trackId]: a bottom sheet on the mobile shell, a
/// dialog of [KLayout.dialog] on the desktop shell, over every navigator.
/// Choosing a value opens a page over it (the modal stays dimmed below); Esc
/// and Back close the topmost page, then the modal.
///
/// With [followsPlaying] the modal and its pages close, once, when the
/// playing track changes or playback stops (the Now Playing entry points).
/// Without it the modal stays on [trackId] (a song menu).
///
/// Resolves to `true` when an enclosing menu underneath should also close
/// (navigated out to settings/plugins or playing track changed under
/// [followsPlaying]), and `false` on ordinary dismissal (Back, Esc, ✕, swipe).
Future<bool> showTranslateModal(
  BuildContext context,
  TrackId trackId, {
  bool followsPlaying = false,
  bool stacked = false,
  VoidCallback? beforeNavigate,
}) async {
  final control = TranslateModalControl(
    trackId: trackId,
    followsPlaying: followsPlaying,
    navigator: Navigator.of(context, rootNavigator: true),
    beforeNavigate: beforeNavigate,
  );
  await showTranslateFrame(
    context,
    control,
    (_) => _TranslateModal(control: control),
    stacked: stacked,
  );
  return control.closeParent;
}

class _TranslateModal extends ConsumerStatefulWidget {
  const _TranslateModal({required this.control});

  final TranslateModalControl control;

  @override
  ConsumerState<_TranslateModal> createState() => _TranslateModalState();
}

class _TranslateModalState extends ConsumerState<_TranslateModal> {
  @override
  void initState() {
    super.initState();
    final control = widget.control;
    if (control.followsPlaying) {
      if (ref.read(playingLyricsProvider.select((p) => p.trackId)) !=
          control.trackId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          control.closeAll(closeParent: true);
        });
      }
      ref.listenManual(playingLyricsProvider.select((p) => p.trackId), (
        _,
        playing,
      ) {
        if (playing != control.trackId) control.closeAll(closeParent: true);
      });
    }
  }

  @override
  Widget build(BuildContext context) => TranslationPresence(
    // The modal watches the translation of its song itself (preview, status
    // line): it shows it to the entry points too.
    trackId: widget.control.trackId,
    active: true,
    child: TranslateBody(control: widget.control),
  );
}
