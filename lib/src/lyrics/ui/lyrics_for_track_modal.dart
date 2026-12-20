import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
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
/// When [stacked] is true (opened from a song menu), the sheet opens stacked
/// over the menu (the menu recedes behind it on mobile), "Tìm lời trực tuyến…"
/// replaces the modal in place with the lyrics picker so the menu stays receded
/// without flickering, `←` replaces back to this modal, and Back/Close returns
/// to the menu. Resolves to `true` when the caller should also close the menu
/// underneath (the user picked online lyrics with "Dùng", navigated out to
/// settings/plugins, or the playing track changed under [followsPlaying]), and
/// `false` otherwise.
Future<bool> showLyricsForTrack(
  BuildContext context,
  TrackId id, {
  bool followsPlaying = false,
  bool stacked = false,
}) {
  if (!stacked) {
    return showKSheet<void>(
      context,
      maxWidth: KLayout.dialog,
      // Only the sheet has an 85% cap. The desktop card fits its content.
      desktopMaxHeight: double.infinity,
      useRootNavigator: true,
      builder: (_) =>
          _LyricsForTrackModal(trackId: id, followsPlaying: followsPlaying),
    ).then((_) => false);
  }
  return _showStackedLyricsForTrack(
    context,
    id,
    followsPlaying: followsPlaying,
  );
}

enum _StackedModalExit { navigate }

Future<bool> _showStackedLyricsForTrack(
  BuildContext context,
  TrackId id, {
  required bool followsPlaying,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final done = Completer<bool>();
  ValueNotifier<bool>? trackChanged;
  ProviderSubscription<TrackId?>? playingSub;
  if (followsPlaying) {
    final notifier = ValueNotifier<bool>(false);
    trackChanged = notifier;
    final container = ProviderScope.containerOf(context, listen: false);
    playingSub = container.listen<TrackId?>(
      playingLyricsProvider.select((p) => p.trackId),
      (_, playing) {
        if (playing != id) notifier.value = true;
      },
    );
  }

  void finish(bool closeMenu) {
    if (done.isCompleted) return;
    playingSub?.close();
    trackChanged?.dispose();
    done.complete(closeMenu);
  }

  late void Function({Route<dynamic>? replace}) openModal;
  late void Function({Route<dynamic>? replace}) openPicker;

  openModal = ({Route<dynamic>? replace}) {
    if (!navigator.mounted) {
      finish(false);
      return;
    }
    if (replace != null &&
        (!replace.isActive ||
            !replace.isCurrent ||
            !identical(replace.navigator, navigator))) {
      return;
    }
    var replaced = false;
    unawaited(
      showKSheet<_StackedModalExit>(
        navigator.context,
        maxWidth: KLayout.dialog,
        desktopMaxHeight: double.infinity,
        useRootNavigator: true,
        stacked: true,
        replace: replace,
        builder: (_) => _LyricsForTrackModal(
          trackId: id,
          followsPlaying: followsPlaying,
          trackChanged: trackChanged,
          onFindOnlineStacked: (route) {
            replaced = true;
            openPicker(replace: route);
          },
        ),
      ).then((exit) {
        if (replaced) return;
        finish(
          exit == _StackedModalExit.navigate || (trackChanged?.value ?? false),
        );
      }),
    );
  };

  openPicker = ({Route<dynamic>? replace}) {
    if (!navigator.mounted) {
      finish(false);
      return;
    }
    if (replace != null &&
        (!replace.isActive ||
            !replace.isCurrent ||
            !identical(replace.navigator, navigator))) {
      return;
    }
    var replaced = false;
    var navigated = false;
    unawaited(
      showLyricsPicker(
        navigator.context,
        id,
        followsPlaying: followsPlaying,
        trackChanged: trackChanged,
        stacked: true,
        replace: replace,
        onBackReplace: (route) {
          replaced = true;
          openModal(replace: route);
        },
        onNavigate: () => navigated = true,
      ).then((picked) {
        if (replaced) return;
        finish(picked != null || navigated || (trackChanged?.value ?? false));
      }),
    );
  };

  openModal();
  return done.future;
}

class _LyricsForTrackModal extends ConsumerStatefulWidget {
  const _LyricsForTrackModal({
    required this.trackId,
    required this.followsPlaying,
    this.trackChanged,
    this.onFindOnlineStacked,
  });

  final TrackId trackId;
  final bool followsPlaying;
  final ValueListenable<bool>? trackChanged;
  final void Function(Route<dynamic> route)? onFindOnlineStacked;

  @override
  ConsumerState<_LyricsForTrackModal> createState() =>
      _LyricsForTrackModalState();
}

class _LyricsForTrackModalState extends ConsumerState<_LyricsForTrackModal>
    with KModalCloseOnce<_LyricsForTrackModal> {
  bool _openingPicker = false;

  void _onExternalTrackChanged() {
    if (widget.trackChanged?.value == true) requestModalClose();
  }

  @override
  void initState() {
    super.initState();
    final external = widget.trackChanged;
    if (external != null) {
      external.addListener(_onExternalTrackChanged);
      if (external.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) requestModalClose();
        });
      }
    } else if (widget.followsPlaying) {
      ref.listenManual(playingLyricsProvider.select((p) => p.trackId), (
        _,
        playing,
      ) {
        if (playing != widget.trackId) requestModalClose();
      });
    }
  }

  @override
  void dispose() {
    widget.trackChanged?.removeListener(_onExternalTrackChanged);
    super.dispose();
  }

  /// "Tìm lời trực tuyến…": in stacked mode replaces this sheet in place with
  /// the picker so the parent menu stays receded; standalone closes and opens
  /// the picker in its place with ← reopening this modal.
  void _openPicker() {
    if (closing || widget.trackChanged?.value == true) return;
    final stackedOpen = widget.onFindOnlineStacked;
    if (stackedOpen != null) {
      final route = ModalRoute.of(context);
      if (_openingPicker ||
          route == null ||
          !route.isActive ||
          !route.isCurrent) {
        return;
      }
      _openingPicker = true;
      stackedOpen(route);
      return;
    }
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
      onOpenSettings: widget.onFindOnlineStacked == null
          ? null
          : () => requestModalClose(_StackedModalExit.navigate),
    ),
  );
}
