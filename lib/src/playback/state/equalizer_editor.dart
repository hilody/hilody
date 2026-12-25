import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/state/settings_providers.dart';
import '../domain/equalizer.dart';
import '../domain/playback_settings.dart';
import 'equalizer_sync.dart';
import 'playback_providers.dart';

/// The stored equalizer. Writing it is what the engine follows.
final equalizerProvider = settingNotifierProvider(equalizerSetting);

/// The presets the user saved.
final equalizerPresetsProvider = settingNotifierProvider(
  equalizerPresetsSetting,
);

/// [state] with some fields replaced; [preset] is always given, since null
/// means "edited by hand".
EqualizerState equalizerWith(
  EqualizerState state, {
  required String? preset,
  bool? enabled,
  List<double>? gains,
  bool? autoVolume,
}) => EqualizerState(
  enabled: enabled ?? state.enabled,
  gains: gains ?? state.gains,
  preset: preset,
  autoVolume: autoVolume ?? state.autoVolume,
);

/// What the equalizer page shows while a finger is on it.
@immutable
class EqualizerLive {
  const EqualizerLive({this.draft, this.comparing = false});

  /// Levels of a drag not yet saved; null shows the stored ones.
  final List<double>? draft;

  /// The original sound is being heard.
  final bool comparing;

  @override
  bool operator ==(Object other) =>
      other is EqualizerLive &&
      other.comparing == comparing &&
      listEquals(other.draft, draft);

  @override
  int get hashCode =>
      Object.hash(comparing, draft == null ? null : Object.hashAll(draft!));
}

/// Drags and the hold-to-compare button: heard through
/// [EqualizerSync.preview], saved only on release. Disposed with the page, so
/// whatever was only previewed is gone when the page closes.
class EqualizerEditor extends Notifier<EqualizerLive> {
  /// A drag is heard once the finger rests this long, or is lifted: every
  /// change of the filter makes a small tick, so not each step is sent.
  static const restTime = Duration(milliseconds: 300);

  late EqualizerSync _sync;
  Timer? _rest;

  @override
  EqualizerLive build() {
    final sync = _sync = ref.watch(equalizerSyncProvider);
    ref.onDispose(() {
      _rest?.cancel();
      sync.preview(null);
    });
    return const EqualizerLive();
  }

  EqualizerState get _saved => ref.read(equalizerProvider);

  /// Levels on the way to being saved, heard after [restTime] without a new one.
  void drag(List<double> gains) {
    state = EqualizerLive(draft: List.unmodifiable(gains));
    _rest?.cancel();
    _rest = Timer(
      restTime,
      () => _sync.preview(equalizerWith(_saved, preset: null, gains: gains)),
    );
  }

  /// Saves the dragged levels. The preset is dropped even when they are back
  /// where they started: they were edited by hand.
  void commit() {
    final draft = state.draft;
    if (draft == null) return;
    write(equalizerWith(_saved, preset: null, gains: draft));
  }

  /// Saves [next]; the engine follows the store. No draft survives it.
  void write(EqualizerState next) {
    _rest?.cancel();
    state = const EqualizerLive();
    if (next == _saved) {
      _sync.preview(null);
      return;
    }
    // The stored change replaces the preview.
    unawaited(ref.read(equalizerProvider.notifier).set(next));
  }

  /// Hears the sound without the equalizer while [on].
  void compare(bool on) {
    if (state.comparing == on) return;
    _rest?.cancel();
    state = EqualizerLive(comparing: on);
    _sync.preview(
      on ? equalizerWith(_saved, preset: _saved.preset, enabled: false) : null,
    );
  }

  /// Drops everything not saved (the app left the foreground, the system took
  /// the pointer).
  void cancel() {
    _rest?.cancel();
    state = const EqualizerLive();
    _sync.preview(null);
  }
}

final equalizerEditorProvider =
    NotifierProvider.autoDispose<EqualizerEditor, EqualizerLive>(
      EqualizerEditor.new,
    );
