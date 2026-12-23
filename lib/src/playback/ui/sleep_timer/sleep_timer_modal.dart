import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/playback_providers.dart';
import '../../state/sleep_timer_provider.dart';
import 'sleep_timer_announce.dart';
import 'sleep_timer_clock_builder.dart';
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
/// Sub-screens ("Tuỳ chỉnh…", "Vào lúc…", "Sau số bài…", and "Đổi…" from the
/// running screen) stack as child sheets over their parent route so Back, drag-down,
/// Esc, `‹` and Cancel close only the child back to the parent, while starting
/// a timer closes the whole stack.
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
      builder: (_) => const _SleepTimerRoot(),
    ) ==
    true;

enum _ChildOutcome { cancel, toRunning, started }

Future<_ChildOutcome?> _showCustomSheet(
  BuildContext context, {
  required SleepTimerDraft initialDraft,
  VoidCallback? onBeforeStart,
}) => showKSheet<_ChildOutcome>(
  context,
  maxWidth: KLayout.dialog,
  useRootNavigator: true,
  stacked: true,
  builder: (_) => _SleepTimerCustomSheet(
    initialDraft: initialDraft,
    onBeforeStart: onBeforeStart,
  ),
);

Future<_ChildOutcome?> _showTilesChildSheet(
  BuildContext context, {
  VoidCallback? onBeforeStart,
}) => showKSheet<_ChildOutcome>(
  context,
  maxWidth: KLayout.dialog,
  useRootNavigator: true,
  stacked: true,
  builder: (_) =>
      _SleepTimerTilesSheet(isChild: true, onBeforeStart: onBeforeStart),
);

Future<_ChildOutcome?> _showRunningChildSheet(BuildContext context) =>
    showKSheet<_ChildOutcome>(
      context,
      maxWidth: KLayout.dialog,
      useRootNavigator: true,
      stacked: true,
      builder: (_) => const _SleepTimerRunningSheet(isChild: true),
    );

class _SleepTimerRoot extends ConsumerStatefulWidget {
  const _SleepTimerRoot();

  @override
  ConsumerState<_SleepTimerRoot> createState() => _SleepTimerRootState();
}

class _SleepTimerRootState extends ConsumerState<_SleepTimerRoot> {
  late final bool _startsRunning;

  @override
  void initState() {
    super.initState();
    _startsRunning = ref.read(sleepTimerProvider).active;
  }

  @override
  Widget build(BuildContext context) => _startsRunning
      ? const _SleepTimerRunningSheet(isChild: false)
      : const _SleepTimerTilesSheet(isChild: false);
}

class _SleepTimerTilesSheet extends ConsumerStatefulWidget {
  const _SleepTimerTilesSheet({required this.isChild, this.onBeforeStart});

  final bool isChild;
  final VoidCallback? onBeforeStart;

  @override
  ConsumerState<_SleepTimerTilesSheet> createState() =>
      _SleepTimerTilesSheetState();
}

class _SleepTimerTilesSheetState extends ConsumerState<_SleepTimerTilesSheet>
    with KModalCloseOnce<_SleepTimerTilesSheet> {
  final _focus = SleepTimerFocus();
  late SleepTimerAnnouncer _announcer;
  bool _openingChild = false;
  bool _childStarted = false;

  @override
  void initState() {
    super.initState();
    // No track, no timer entry: the modal has nothing to set.
    ref.listenManual(hasCurrentTrackProvider, (_, has) {
      if (!has) {
        requestModalClose(widget.isChild ? _ChildOutcome.started : true);
      }
    });
    _focusInitial();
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

  @override
  void onModalClosing() => setState(() {});

  void _focusInitial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || FormFactor.of(context) != FormFactor.desktop) {
        return;
      }
      if (!ref.read(sleepTimerProvider).active || !_focus.focusRunningCard()) {
        _focus.tile45.requestFocus();
      }
    });
  }

  void _restoreDesktopFocus(VoidCallback focusTarget) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || FormFactor.of(context) != FormFactor.desktop) {
        return;
      }
      focusTarget();
    });
  }

  void _startAndClose(void Function(SleepTimer timer) start) {
    widget.onBeforeStart?.call();
    final timer = ref.read(sleepTimerProvider.notifier);
    start(timer);
    final started = ref.read(sleepTimerProvider);
    // A start the engine ignored (no player yet) says nothing.
    if (started.active) {
      _announcer.say(
        SleepTimerTexts.of(context).announceStart(started, DateTime.now()),
      );
    }
    requestModalClose(widget.isChild ? _ChildOutcome.started : true);
  }

  Future<void> _openCustom(SleepTimerKind kind) async {
    if (closing || _openingChild) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || !route.isCurrent) return;
    _openingChild = true;
    try {
      final outcome = await _showCustomSheet(
        context,
        initialDraft: const SleepTimerDraft().withKind(
          kind,
          ref.read(sleepTimerWallClockProvider)(),
        ),
        onBeforeStart: () {
          if (mounted) setState(() => _childStarted = true);
          widget.onBeforeStart?.call();
        },
      );
      if (!mounted) return;
      if (outcome == _ChildOutcome.started) {
        requestModalClose(widget.isChild ? _ChildOutcome.started : true);
      } else if (outcome == _ChildOutcome.toRunning) {
        if (widget.isChild) {
          requestModalClose(_ChildOutcome.toRunning);
        } else {
          _openingChild = false;
          await _openRunningChild();
        }
      } else {
        _restoreDesktopFocus(switch (kind) {
          SleepTimerKind.minutes => _focus.customTile.requestFocus,
          SleepTimerKind.at => _focus.focusAtTime,
          SleepTimerKind.tracks => _focus.focusAfterTracks,
        });
      }
    } finally {
      _openingChild = false;
    }
  }

  Future<void> _openRunningChild() async {
    if (closing || _openingChild) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || !route.isCurrent) return;
    _openingChild = true;
    try {
      final outcome = await _showRunningChildSheet(context);
      if (!mounted) return;
      if (outcome == _ChildOutcome.started) {
        requestModalClose(true);
      } else {
        _restoreDesktopFocus(_focusInitial);
      }
    } finally {
      _openingChild = false;
    }
  }

  void _onRunning() {
    if (widget.isChild) {
      requestModalClose(_ChildOutcome.toRunning);
    } else {
      unawaited(_openRunningChild());
    }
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
        child: SleepTimerTilesView(
          focus: _focus,
          onStart: _startAndClose,
          onCustom: (kind) => unawaited(_openCustom(kind)),
          onRunning: _onRunning,
          onBack: widget.isChild
              ? () => requestModalClose(_ChildOutcome.cancel)
              : null,
          closing: closing || _childStarted,
        ),
      ),
    );
  }
}

class _SleepTimerRunningSheet extends ConsumerStatefulWidget {
  const _SleepTimerRunningSheet({required this.isChild});

  final bool isChild;

  @override
  ConsumerState<_SleepTimerRunningSheet> createState() =>
      _SleepTimerRunningSheetState();
}

class _SleepTimerRunningSheetState
    extends ConsumerState<_SleepTimerRunningSheet>
    with KModalCloseOnce<_SleepTimerRunningSheet> {
  final _focus = SleepTimerFocus();
  late SleepTimerAnnouncer _announcer;
  bool _openingChild = false;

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
    final current = ref.read(sleepTimerProvider);
    _lastActive = current.active ? current : null;
    ref.listenManual(sleepTimerProvider, (_, s) {
      if (s.active) _lastActive = s;
    });
    // The timer turning off by itself while its screen shows.
    ref.listenManual(sleepTimerProvider.select((s) => s.active), (_, active) {
      if (active || closing || _openingChild) return;
      _announcer.say(SleepTimerTexts.of(context).announceExpired);
      requestModalClose(widget.isChild ? _ChildOutcome.cancel : false);
    });
    // No track, no timer entry: the modal has nothing to set.
    ref.listenManual(hasCurrentTrackProvider, (_, has) {
      if (!has) {
        requestModalClose(widget.isChild ? _ChildOutcome.started : true);
      } else if (!closing) {
        setState(() => _hasTrack = true);
      }
    });
    _focusInitial();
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

  void _focusInitial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || FormFactor.of(context) != FormFactor.desktop) {
        return;
      }
      _focusFirstRunningControl();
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

  void _turnOff() {
    // Closed first: the timer turning off must not read as it ending by
    // itself (no second close, no "ended" announcement).
    requestModalClose(widget.isChild ? _ChildOutcome.started : true);
    ref.read(sleepTimerProvider.notifier).cancel();
    _announcer.say(SleepTimerTexts.of(context).announceCancelled);
  }

  /// "Đổi…": minutes and tracks stack the custom screen filled with what runs;
  /// the end-of modes stack the tiles (with the running card).
  Future<void> _change() async {
    if (closing || _openingChild) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive || !route.isCurrent) return;
    _openingChild = true;
    try {
      final s = ref.read(sleepTimerProvider);
      final custom =
          s.mode == SleepTimerMode.minutes || s.mode == SleepTimerMode.tracks;
      final outcome = custom
          ? await _showCustomSheet(
              context,
              initialDraft: SleepTimerDraft.fromState(s),
            )
          : await _showTilesChildSheet(context);
      if (!mounted) return;
      if (outcome == _ChildOutcome.started) {
        requestModalClose(widget.isChild ? _ChildOutcome.started : true);
      } else if (!ref.read(sleepTimerProvider).active) {
        requestModalClose(widget.isChild ? _ChildOutcome.cancel : false);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              closing ||
              FormFactor.of(context) != FormFactor.desktop) {
            return;
          }
          if (outcome == _ChildOutcome.toRunning) {
            _focusFirstRunningControl();
          } else {
            _focus.change.requestFocus();
          }
        });
      }
    } finally {
      _openingChild = false;
    }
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
        child: SleepTimerRunningView(
          focus: _focus,
          announcer: _announcer,
          frozen: _frozen,
          onOff: _turnOff,
          onChange: _hasTrack ? () => unawaited(_change()) : null,
        ),
      ),
    );
  }
}

class _SleepTimerCustomSheet extends ConsumerStatefulWidget {
  const _SleepTimerCustomSheet({
    required this.initialDraft,
    this.onBeforeStart,
  });

  final SleepTimerDraft initialDraft;
  final VoidCallback? onBeforeStart;

  @override
  ConsumerState<_SleepTimerCustomSheet> createState() =>
      _SleepTimerCustomSheetState();
}

class _SleepTimerCustomSheetState extends ConsumerState<_SleepTimerCustomSheet>
    with KModalCloseOnce<_SleepTimerCustomSheet> {
  final _focus = SleepTimerFocus();
  late SleepTimerDraft _draft = widget.initialDraft;
  late SleepTimerAnnouncer _announcer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(hasCurrentTrackProvider, (_, has) {
      if (!has) requestModalClose(_ChildOutcome.started);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || closing || FormFactor.of(context) != FormFactor.desktop) {
        return;
      }
      _focus.number.requestFocus();
    });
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

  void _startAndClose() {
    final now = ref.read(sleepTimerWallClockProvider)();
    // A time too far ahead, or half typed, keeps the screen (and the running
    // timer) as is.
    if (_draft.kind == SleepTimerKind.at &&
        (_draft.unfinished || _draft.tooFar(now))) {
      setState(() {});
      return;
    }
    final timer = ref.read(sleepTimerProvider.notifier);
    if (!_draft.startOn(timer, now)) {
      setState(() {});
      return;
    }
    widget.onBeforeStart?.call();
    final started = ref.read(sleepTimerProvider);
    if (started.active) {
      _announcer.say(
        SleepTimerTexts.of(context).announceStart(started, DateTime.now()),
      );
    }
    requestModalClose(_ChildOutcome.started);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = SleepTimerTexts.of(context).l10n;
    return Semantics(
      explicitChildNodes: true,
      scopesRoute: true,
      namesRoute: true,
      label: l10n.sleepTimerCustomTitle,
      child: SingleChildScrollView(
        child: SleepTimerCustomView(
          draft: _draft,
          focus: _focus,
          onDraft: (d) => setState(() => _draft = d),
          onBack: () => requestModalClose(_ChildOutcome.cancel),
          onRunning: () => requestModalClose(_ChildOutcome.toRunning),
          onStart: _startAndClose,
          onCancel: () => requestModalClose(_ChildOutcome.cancel),
        ),
      ),
    );
  }
}
