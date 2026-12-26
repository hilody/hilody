import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/background_task/background_task_channel.dart';
import '../data/background_task/background_task_unsupported.dart';
import '../domain/background_task.dart';

/// The background tasks for an operating system name
/// (`Platform.operatingSystem`).
@visibleForTesting
BackgroundTasks backgroundTasksFor(String operatingSystem) =>
    switch (operatingSystem) {
      'android' => ChannelBackgroundTasks(),
      _ => UnsupportedBackgroundTasks(),
    };

/// Background tasks of the running platform. Tests override it with a fake.
final backgroundTasksProvider = Provider<BackgroundTasks>(
  (ref) => backgroundTasksFor(Platform.operatingSystem),
);
