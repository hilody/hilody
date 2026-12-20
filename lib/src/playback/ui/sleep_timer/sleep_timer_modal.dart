import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/playback_providers.dart';
import '../../state/sleep_timer_provider.dart';
import 'sleep_timer_announce.dart';
import 'sleep_timer_custom_view.dart';
import 'sleep_timer_draft.dart';
import 'sleep_timer_focus.dart';
import 'sleep_timer_running_view.dart';
import 'sleep_timer_texts.dart';
import 'sleep_timer_tiles_view.dart';

/// Opens the sleep timer in a modal sheet on mobile or a dialog on desktop,
/// on the root navigator. It opens on the running screen while a timer runs,
/// else on the tiles. [returnFocus], when given, gets focus back when it closes.
///
/// Resolves to `true` when the user started or turned off a timer (or playback
/// ended), and `false` when dismissed via Back, Cancel, Esc or scrim tap.
Future<bool> showSleepTimer(
  BuildContext context, {
  FocusNode? returnFocus,
  bool stacked = false,
}) async =>
    await showKSheet<bool>(
      context,
      maxWidth: KLayout.dialog,
      useRootNavigator: true,
      returnFocus: returnFocus,
      stacked: stacked,
      builder: (_) => const _SleepTimerModal(),
    ) ==
    true;

enum _Screen { tiles, custom, running }

class _SleepTimerModal extends ConsumerStatefulWidget {
  const _SleepTimerModal();

  @override
  ConsumerState<_SleepTimerModal> createState() => _SleepTimerModalState();
}

class _SleepTimerModalState extends ConsumerState<_SleepTimerModal>
    with KModalCloseOnce<_SleepTimerModal> {
  final _focus = SleepTimerFocus();
  late _Screen _screen;
  SleepTimerDraft _draft = const SleepTimerDraft();
  late SleepTimerAnnouncer _announcer;

  /// The timer as the running screen last showed it, kept once the modal is
  /// closing: the route animates out for a moment, and the content must not
  /// change (a turned-off timer would shrink the sheet) while it does.
  SleepTimerState? _frozen;
  SleepTimerState? _lastActive;

  /// Whether a song is loaded: "Đổi…" needs one. Stops following once the
  /// modal closes through [requestModalClose] (the track going away is what
  /// closes it); a close by Esc, Back or the scrim does not freeze it.
  late bool _hasTrack;

  @override
  void initState() {
    super.initState();
    _hasTrack = ref.read(hasCurrentTrackProvider);
    _screen = ref.read(sleepTimerProvider).active
        ? _Screen.running
        : _Screen.tiles;
    _lastActive = ref.read(sleepTimerProvider).active
        ? ref.read(sleepTimerProvider)
        : null;
    ref.listenManual(sleepTimerProvider, (_, s) {
      if (s.active) _lastActive = s;
    });
    // The timer turning off by itself while its screen shows.
    ref.listenManual(sleepTimerProvider.select((s) => s.active), (_, active) {
      if (active || _screen != _Screen.running || closing) return;
      _announcer.say(SleepTimerTexts.of(context).announceExpired);
      requestModalClose();
    });
    // No track, no timer entry: the modal has nothing to set.
    ref.listenManual(hasCurrentTrackProvider, (_, has) {
      if (!has) {
        requestModalClose(true);
      } else if (!closing) {
        setState(() => _hasTrack = true);
      }
    });
    _focusScreen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _announcer = SleepTimerAnnouncer.of(context);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// The view stays as the user saw it while the route animates out.
  @override
  void onModalClosing() {
    final now = ref.read(sleepTimerProvider);
    setState(() => _frozen = now.active ? now : _lastActive);
  }

  /// Initial focus of the screen just shown, for the keyboard shell. On touch
  /// shells nothing takes focus (a focused number would raise the keyboard
  /// over the sheet). Content swapped in after the first frame cannot use
  /// `autofocus`, so every switch asks for focus itself.
  void _focusScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || FormFactor.of(context) != FormFactor.desktop) return;
      switch (_screen) {
        case _Screen.tiles:
          if (!ref.read(sleepTimerProvider).active ||
              !_focus.focusRunningCard()) {
            _focus.tile45.requestFocus();
          }
        case _Screen.custom:
          _focus.number.requestFocus();
        case _Screen.running:
          _focusFirstRunningControl();
      }
    });
  }

  void _focusFirstRunningControl() {
    final s = ref.read(sleepTimerProvider);
    final candidates = <(FocusNode, bool)>[
      (_focus.minus, s.canSubtract(s.minusMinutes) || s.canRemoveTrack),
      (_focus.plus, s.mode == SleepTimerMode.minutes || s.canAddTrack),
      (_focus.pause, s.mode == SleepTimerMode.minutes),
      (_focus.off, true),
    ];
    for (final (node, enabled) in candidates) {
      if (enabled && node.canRequestFocus && node.context != null) {
        node.requestFocus();
        return;
      }
    }
  }

  void _show(_Screen screen) {
    setState(() => _screen = screen);
    _focusScreen();
  }

  /// A tile or row: start the timer, say so once, close.
  void _startAndClose(void Function(SleepTimer timer) start) {
    final timer = ref.read(sleepTimerProvider.notifier);
    start(timer);
    final started = ref.read(sleepTimerProvider);
    // A start the engine ignored (no player yet) says nothing.
    if (started.active) {
      _announcer.say(
        SleepTimerTexts.of(context).announceStart(started, DateTime.now()),
      );
    }
    requestModalClose(true);
  }

  void _turnOff() {
    // Closed first: the timer turning off must not read as it ending by
    // itself (no second close, no "ended" announcement).
    requestModalClose(true);
    ref.read(sleepTimerProvider.notifier).cancel();
    _announcer.say(SleepTimerTexts.of(context).announceCancelled);
  }

  /// "Đổi…": minutes and tracks go to the custom screen filled with what runs;
  /// the end-of modes have nothing to fill, so the tiles (with the running
  /// card) are shown.
  void _change() {
    final s = ref.read(sleepTimerProvider);
    final custom =
        s.mode == SleepTimerMode.minutes || s.mode == SleepTimerMode.tracks;
    if (custom) _draft = SleepTimerDraft.fromState(s);
    _show(custom ? _Screen.custom : _Screen.tiles);
  }

  void _openCustom(SleepTimerKind kind) {
    _draft = const SleepTimerDraft().withKind(kind);
    _show(_Screen.custom);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = SleepTimerTexts.of(context).l10n;
    return Semantics(
      explicitChildNodes: true,
      scopesRoute: true,
      namesRoute: true,
      label: l10n.playbackSleepTimer,
      child: SingleChildScrollView(
        child: switch (_screen) {
          _Screen.tiles => SleepTimerTilesView(
            focus: _focus,
            onStart: _startAndClose,
            onCustom: _openCustom,
            onRunning: () => _show(_Screen.running),
            closing: closing,
          ),
          _Screen.custom => SleepTimerCustomView(
            draft: _draft,
            focus: _focus,
            onDraft: (d) => setState(() => _draft = d),
            onBack: () => _show(_Screen.tiles),
            onRunning: () => _show(_Screen.running),
            onStart: () => _startAndClose(_draft.startOn),
            onCancel: requestModalClose,
          ),
          _Screen.running => SleepTimerRunningView(
            focus: _focus,
            announcer: _announcer,
            frozen: _frozen,
            onOff: _turnOff,
            onChange: _hasTrack ? _change : null,
          ),
        },
      ),
    );
  }
}
