import 'dart:async';

import 'package:logging/logging.dart';

import '../../platform/domain/setting.dart';
import '../../platform/domain/settings_store.dart';
import '../domain/audio_engine.dart';
import '../domain/equalizer.dart';
import '../domain/playback_settings.dart';

final _log = Logger('EqualizerSync');

/// Keeps the equalizer of the engine right: the stored setting, or a preview
/// while the user drags. Each new engine is given to [attach]. Repeated values
/// are dropped by the engine.
class EqualizerSync {
  EqualizerSync({required SettingsStore settings})
    : _settings = settings,
      _saved = readSetting(settings, equalizerSetting) {
    _sub = settings.changes.listen((key) {
      if (key != equalizerSetting.key) return;
      // What was saved replaces what was being previewed.
      _preview = null;
      _saved = readSetting(_settings, equalizerSetting);
      _send();
    });
  }

  final SettingsStore _settings;
  late final StreamSubscription<String> _sub;
  EqualizerState _saved;
  EqualizerState? _preview;
  AudioEngine? _engine;
  bool _disposed = false;

  /// A new engine: it gets the wanted state at once.
  void attach(AudioEngine engine) {
    if (_disposed) return;
    _engine = engine;
    _send();
  }

  /// The player is gone; nothing is sent until the next [attach].
  void detach() => _engine = null;

  /// Heard but not saved; null goes back to the stored setting.
  void preview(EqualizerState? state) {
    if (_disposed) return;
    _preview = state;
    _send();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _engine = null;
    await _sub.cancel();
  }

  void _send() {
    final engine = _engine;
    if (engine == null) return;
    final state = _preview ?? _saved;
    unawaited(
      Future.sync(() => engine.setEqualizer(state)).catchError(
        (Object e, StackTrace st) =>
            _log.warning('equalizer not sent: $e', e, st),
      ),
    );
  }
}
