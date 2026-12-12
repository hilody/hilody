import '../../domain/system_audio.dart';

/// Linux, iOS and tests: no system volume. Makes no channel call.
class NoSystemAudio implements SystemAudio {
  const NoSystemAudio();

  @override
  bool get available => false;

  @override
  Stream<SystemAudioState> watch() => const Stream.empty();

  @override
  Future<SystemAudioState?> setVolume(int index) async => null;

  @override
  Future<SystemAudioState?> step(int delta) async => null;

  @override
  Future<SystemAudioState?> setMuted(bool muted) async => null;

  @override
  Future<void> showVolumePanel() async {}

  @override
  Future<bool> openOutputSwitcher() async => false;
}
