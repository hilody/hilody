import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/background_task/background_task_channel.dart';
import '../data/background_task/background_task_unsupported.dart';
import '../domain/background_task.dart';

/// The background task for an operating system name
/// (`Platform.operatingSystem`).
@visibleForTesting
BackgroundTask backgroundTaskFor(String operatingSystem) =>
    switch (operatingSystem) {
      'android' => ChannelBackgroundTask(),
      _ => const UnsupportedBackgroundTask(),
    };

/// Background task of the running platform. Tests override it with a fake.
final backgroundTaskProvider = Provider<BackgroundTask>(
  (ref) => backgroundTaskFor(Platform.operatingSystem),
);
