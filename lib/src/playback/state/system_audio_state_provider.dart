import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/domain/system_audio.dart';
import '../../platform/state/system_audio_provider.dart';

/// The device's media volume and output, live. The native side listens only
/// while something watches this provider (it disposes with its last
/// listener), so a screen that does not need it never costs a listener.
/// Needed in app mode too: the sound sheet shows the system level and the
/// output beside the app's own level.
final systemAudioStateProvider = StreamProvider.autoDispose<SystemAudioState>(
  (ref) => ref.watch(systemAudioProvider).watch(),
);
