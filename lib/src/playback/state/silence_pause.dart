import 'dart:async';

import 'package:logging/logging.dart';

import '../../platform/domain/system_audio.dart';
import '../domain/play_intent.dart';
import '../domain/playback_views.dart';
import '../domain/silence_rule.dart';
import 'player_controller.dart';

/// Android may only resume in the foreground until background starts are safe.
const backgroundResumeFor = Duration(hours: 1); // SPIKE V0: always try

final _log = Logger('SilencePause');

/// Listens outside the command chain. System level and output can arrive in
/// either order, so decide only after they settle. The app's own level is
/// already definitive when the controller publishes it.
class SilencePause {
  SilencePause({
    required this.controller,
    required this.systemAudio,
    required this.enabled,
    required this.limit,
    required this.ownCounts,
    required this.mayResume,
    this.settle = const Duration(milliseconds: 600),
    this.timer = Timer.new,
  }) {
    _own = ownCounts();
    _transport = controller.transport.listen(_onTransport);
  }

  final PlayerController controller;
  final SystemAudio? systemAudio;
  final bool Function() enabled;
  final Duration? Function() limit;
  final bool Function() ownCounts;
  final bool Function() mayResume;
  final Duration settle;
  final Timer Function(Duration, void Function()) timer;

  late final StreamSubscription<TransportView> _transport;
  StreamSubscription<SystemAudioState>? _system;
  Timer? _settling;
  Timer? _expiry;
  Timer? _returnWindow;
  int? _heldAt;
  var _view = const TransportView();
  SilenceReading? _last;
  // A mode switch clears the baseline, but the last system level still
  // counts for an own-volume gesture before the next system event.
  SystemAudioState? _settledSystem;
  late bool _own;
  bool _disposed = false;
  bool _hidden = false;
  bool _returned = false;

  // A raise can settle while the pause is still waiting behind a load.
  bool _sent = false;
  bool get _waiting => _sent || _view.silenceHeld;
  bool get _active =>
      enabled() && (_view.intent == PlayIntent.playing || _view.silenceHeld);

  void _onTransport(TransportView next) {
    if (_disposed) return;
    final before = _view;
    _view = next;
    if (next.intent != PlayIntent.playing) _sent = false;
    if (before.silenceHeld != next.silenceHeld) {
      _heldAt = next.silenceHeld ? controller.nowMs : null;
      _armExpiry();
      if (!next.silenceHeld) _returned = false;
    }
    _listen();
    if (!_active || !_own || (before.volume == 0) == (next.volume == 0)) return;
    if (before.intent != PlayIntent.playing && !before.silenceHeld) return;
    // Own volume works even before the first system event, or without one.
    _last ??= SilenceReading(
      system: _settledSystem,
      ownLevel: before.volume,
      ownCounts: true,
    );
    _read(_last?.system);
  }

  void _listen() {
    if (!_active) {
      _stop();
      return;
    }
    final audio = systemAudio;
    if (_system != null || audio == null || !audio.available) return;
    _last = null;
    _system = audio.watch().listen((state) {
      _log.warning(
        'V0 state t=${DateTime.now().millisecondsSinceEpoch} idx=${state.index} '
        'min=${state.min} max=${state.max} muted=${state.muted} '
        'fixed=${state.fixed} out=${state.output.kind.name} '
        'named=${state.output.name != null}',
      );
      _settling?.cancel();
      _settling = timer(settle, () => _read(state));
    }, onError: (Object e) => _log.warning('Volume stream: ${e.runtimeType}'));
  }

  void _read(SystemAudioState? system) {
    if (_disposed || !_active) return;
    final next = SilenceReading(
      system: system,
      ownLevel: _view.volume,
      ownCounts: _own,
    );
    final previous = _last;
    // Keep the name for later comparisons. The rule must still see a name
    // disappearing at the very moment the volume rises.
    _last = next.carryNameFrom(previous);
    _settledSystem = _last?.system;
    if (_returned) {
      _returned = false;
      if (!next.silent) return _drop();
    }
    final action = silenceActionFor(
      last: previous,
      next: next,
      playback: _waiting ? SilencePlayback.held : SilencePlayback.playing,
    );
    _log.warning(
      'V0 read t=${DateTime.now().millisecondsSinceEpoch} action=${action.name} '
      'waiting=$_waiting silent=${next.silent} out=${system?.output.kind.name}',
    );
    switch (action) {
      case SilenceAction.pauseAndHold:
      case SilenceAction.pauseOnly:
        _sent =
            action == SilenceAction.pauseAndHold && limit() != Duration.zero;
        unawaited(controller.pauseForSilence(hold: _sent));
      case SilenceAction.resume:
        if (!_waiting) return;
        _sent = false;
        _log.warning('V0 resume mayResume=${mayResume()} hidden=$_hidden');
        if (mayResume()) {
          unawaited(controller.resumeFromSilence(limit()));
        } else {
          _drop();
          _log.info('Skipped automatic resume while hidden');
        }
      case SilenceAction.endWait:
        _drop();
      case SilenceAction.nothing:
        break;
    }
  }

  void _drop() {
    if (_disposed) return;
    _sent = false;
    unawaited(controller.dropSilenceHold());
  }

  void settingsChanged() {
    if (_disposed) return;
    final old = _own;
    _own = ownCounts();
    if (!enabled() || old != _own) {
      _last = null;
      if (_waiting) _drop();
    }
    _listen();
    _armExpiry();
  }

  void _armExpiry() {
    _expiry?.cancel();
    final at = _heldAt;
    final duration = limit();
    if (at == null || duration == null || !enabled()) return;
    final elapsed = controller.nowMs - at;
    final left = duration - Duration(milliseconds: elapsed < 0 ? 0 : elapsed);
    if (left <= Duration.zero) return _drop();
    _expiry = timer(left, _drop);
  }

  void appShown(bool shown) {
    if (_disposed) return;
    _log.warning('V0 shown=$shown t=${DateTime.now().millisecondsSinceEpoch}');
    if (shown && _hidden && _waiting) {
      _returned = true;
      // Only a reading that arrives with the return counts as "raised while
      // hidden". The system repeats no equal state, so with nothing changed
      // no reading comes, and a later raise on screen must still resume.
      _returnWindow?.cancel();
      _returnWindow = timer(settle * 2, () => _returned = false);
    }
    _hidden = !shown;
  }

  void _stop() {
    unawaited(_system?.cancel());
    _system = null;
    _settling?.cancel();
    _expiry?.cancel();
    _returnWindow?.cancel();
    _last = null;
    _settledSystem = null;
    _sent = false;
    _returned = false;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_transport.cancel());
    _stop();
  }
}
