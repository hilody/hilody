import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/system_audio/android_system_audio.dart';
import '../data/system_audio/no_system_audio.dart';
import '../domain/system_audio.dart';

/// The system audio source for an operating system name
/// (`Platform.operatingSystem`). Only Android has one.
@visibleForTesting
SystemAudio systemAudioFor(String operatingSystem) => switch (operatingSystem) {
  'android' => AndroidSystemAudio(),
  _ => const NoSystemAudio(),
};

/// System volume and output of the running platform. Tests override it with a
/// fake.
final systemAudioProvider = Provider<SystemAudio>(
  (ref) => systemAudioFor(Platform.operatingSystem),
);
