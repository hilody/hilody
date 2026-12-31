import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/playing_lyrics_providers.dart';
import '../lyrics_keep_notice.dart';
import 'picker_actions.dart';
import 'picker_controller.dart';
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
/// When [stacked], ←, Back, Esc, ✕ and Cancel return to the modal below.
/// [use] is what "Dùng lời này" does with the chosen result; the default
/// keeps it as the song's own copy. With [followsPlaying], a track change or
/// playback stop closes the picker once. While any route covers it (including
/// the sources page), it waits until uncovered. A choice returned from the
/// preview still applies to the original [trackId] even after a track change.
Future<PickedLyrics?> showLyricsPicker(
  BuildContext context,
  TrackId trackId, {
  VoidCallback? onNavigate,
  PickerUse? use,
  bool followsPlaying = false,
  bool stacked = false,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
  GlobalKey? toastTarget,
}) {
  Widget content(BuildContext _) => LyricsPickerHost(
    key: toastTarget,
    trackId: trackId,
    onNavigate: onNavigate,
    use: use,
    followsPlaying: followsPlaying,
    stacked: stacked,
  );
  return showKSheet<PickedLyrics>(
    context,
    maxWidth: _dialogWidth,
    maxHeightFraction: 1,
    useRootNavigator: true,
    fixedHeight: true,
    stacked: stacked,
    onRoutePushed: onRoutePushed,
    builder: toastTarget == null
        ? content
        : (context) =>
              KSheetToastHost(overBottom: true, child: content(context)),
  );
}

/// The picker's route: closes it once (whatever asks first), follows the
/// playing track, and gives its two layouts the actions they call.
class LyricsPickerHost extends ConsumerStatefulWidget {
  const LyricsPickerHost({
    super.key,
    required this.trackId,
    this.onNavigate,
    this.use,
    this.followsPlaying = false,
    this.stacked = false,
  });

  final TrackId trackId;
  final VoidCallback? onNavigate;
  final PickerUse? use;
  final bool followsPlaying;
  final bool stacked;

  @override
  ConsumerState<LyricsPickerHost> createState() => _LyricsPickerHostState();
}

class _LyricsPickerHostState extends ConsumerState<LyricsPickerHost>
    with KModalCloseOnce<LyricsPickerHost> {
  bool _trackChanged = false;

  @override
  void initState() {
    super.initState();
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

  void _back() {
    if (closing) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || !route.isCurrent) return;
    requestModalClose();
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
    final queryEdited = ref.watch(
      pickerControllerProvider(widget.trackId)
          .select((s) => s.text.trim() != s.defaultText.trim()),
    );
    final l10n = AppLocalizations.of(context);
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
      showBack: widget.stacked,
      pick: _pick,
    );
    return KSheetDiscardGuard(
      needed: queryEdited,
      ask: () => confirmAction(
        context,
        title: l10n.lyricsDiscardTitle,
        confirmLabel: l10n.lyricsDiscardConfirm,
        cancelLabel: l10n.lyricsDiscardKeep,
        destructive: true,
      ),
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
