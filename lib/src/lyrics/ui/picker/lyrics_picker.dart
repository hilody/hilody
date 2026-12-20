import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/track_id.dart';
import '../../state/playing_lyrics_providers.dart';
import '../lyrics_keep_notice.dart';
import 'picker_actions.dart';
import 'picker_desktop.dart';
import 'picker_mobile.dart';

export 'picker_actions.dart' show PickedLyrics, PickerUse;

/// Width of the desktop dialog (the mockup's 780 dp).
const double _dialogWidth = 780;

/// Opens "Chọn lời" for [trackId]: a dialog of 780 dp on the desktop shell, a
/// full-height sheet on the touch shells, over every navigator. It searches
/// the sources that are on at once; the ones that are off are asked only when
/// the user taps Tìm.
///
/// [onBack] runs when the user taps ← (and also on Back / Esc when not
/// [stacked]): it opens "Lời cho bài này" again; without it they only close.
/// When [stacked] is true (opened as a child of a song menu), ← invokes
/// [onBack] directly to replace this sheet in place without un-receding the
/// menu, while Back, Esc, ✕ and tapping outside return to the menu.
/// [use] is what "Dùng lời này" does with the chosen result; the default
/// keeps it as the song's own copy. With [followsPlaying], a track change or
/// playback stop closes the picker once. While any route covers it (including
/// the sources page), it waits until uncovered. A choice returned from the
/// preview still applies to the original [trackId] even after a track change.
Future<PickedLyrics?> showLyricsPicker(
  BuildContext context,
  TrackId trackId, {
  VoidCallback? onBack,
  void Function(Route<dynamic> route)? onBackReplace,
  VoidCallback? onNavigate,
  PickerUse? use,
  bool followsPlaying = false,
  ValueListenable<bool>? trackChanged,
  bool stacked = false,
  Route<dynamic>? replace,
}) {
  Widget content(BuildContext _) => LyricsPickerHost(
    trackId: trackId,
    onBack: onBack,
    onBackReplace: onBackReplace,
    onNavigate: onNavigate,
    use: use,
    followsPlaying: followsPlaying,
    trackChanged: trackChanged,
    stacked: stacked,
  );
  return showKSheet<PickedLyrics>(
    context,
    maxWidth: _dialogWidth,
    maxHeightFraction: 1,
    useRootNavigator: true,
    fixedHeight: true,
    stacked: stacked,
    replace: replace,
    builder: content,
  );
}

/// The picker's route: closes it once (whatever asks first), follows the
/// playing track, and gives its two layouts the actions they call.
class LyricsPickerHost extends ConsumerStatefulWidget {
  const LyricsPickerHost({
    super.key,
    required this.trackId,
    this.onBack,
    this.onBackReplace,
    this.onNavigate,
    this.use,
    this.followsPlaying = false,
    this.trackChanged,
    this.stacked = false,
  });

  final TrackId trackId;
  final VoidCallback? onBack;
  final void Function(Route<dynamic> route)? onBackReplace;
  final VoidCallback? onNavigate;
  final PickerUse? use;
  final bool followsPlaying;
  final ValueListenable<bool>? trackChanged;
  final bool stacked;

  @override
  ConsumerState<LyricsPickerHost> createState() => _LyricsPickerHostState();
}

class _LyricsPickerHostState extends ConsumerState<LyricsPickerHost>
    with KModalCloseOnce<LyricsPickerHost> {
  bool _trackChanged = false;
  bool _replacing = false;

  void _onExternalTrackChanged() {
    if (_trackChanged || closing || widget.trackChanged?.value != true) return;
    setState(() => _trackChanged = true);
  }

  @override
  void initState() {
    super.initState();
    final external = widget.trackChanged;
    if (external != null) {
      _trackChanged = external.value;
      external.addListener(_onExternalTrackChanged);
      return;
    }
    if (!widget.followsPlaying) return;
    // Keep listening under the preview, even if playback returns to this song.
    ref.listenManual(playingLyricsProvider.select((p) => p.trackId), (
      _,
      playing,
    ) {
      if (_trackChanged || closing || playing == widget.trackId) return;
      setState(() => _trackChanged = true);
    });
  }

  @override
  void dispose() {
    widget.trackChanged?.removeListener(_onExternalTrackChanged);
    super.dispose();
  }

  void _back() {
    final onBack = widget.onBack;
    if (widget.stacked) {
      final onBackReplace = widget.onBackReplace;
      if (closing ||
          _replacing ||
          _trackChanged ||
          (onBackReplace == null && onBack == null)) {
        return;
      }
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive || !route.isCurrent) return;
      _replacing = true;
      if (onBackReplace != null) {
        onBackReplace(route);
      } else {
        onBack!();
      }
      return;
    }
    if (!requestModalClose()) return;
    if (onBack == null) return;
    // After the pop has started: the next modal opens over the same
    // navigator, so its context outlives this one.
    WidgetsBinding.instance.addPostFrameCallback((_) => onBack());
  }

  void _pick(PickedLyrics picked) {
    if (!mounted || closing) return;
    // The notice is taken before the route closes.
    final use =
        widget.use ??
        keepForTrack(ref, widget.trackId, notices: LyricsNotices.of(context));
    if (requestModalClose(picked)) runPickerUse(use, picked);
  }

  bool _closeForNavigation() {
    if (!requestModalClose()) return false;
    widget.onNavigate?.call();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // A covered picker must give the preview a chance to return its choice
    // before a track change claims the one close. Back returns no choice.
    if (_trackChanged && !closing && ModalRoute.isCurrentOf(context) == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !closing && ModalRoute.isCurrentOf(context) == true) {
          requestModalClose();
        }
      });
    }
    final actions = PickerActions(
      close: requestModalClose,
      closeForNavigation: _closeForNavigation,
      back: _back,
      pick: _pick,
    );
    // When stacked over a menu, Back / Esc / scrim pop the picker back to the
    // menu while ← replaces it with "Lời cho bài này". Standalone Back / Esc
    // mirror ← when [onBack] is given.
    return PopScope(
      canPop: widget.stacked || widget.onBack == null || closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Semantics(
        scopesRoute: true,
        explicitChildNodes: true,
        child: FormFactor.of(context) == FormFactor.desktop
            ? PickerDesktop(trackId: widget.trackId, actions: actions)
            : PickerMobile(trackId: widget.trackId, actions: actions),
      ),
    );
  }
}
