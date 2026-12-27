import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/secure_screen_channel.dart';
import '../data/secure_screen_unsupported.dart';
import '../domain/secure_screen.dart';

/// The secure screen for an operating system name (`Platform.operatingSystem`).
@visibleForTesting
SecureScreen secureScreenFor(String operatingSystem) =>
    operatingSystem == 'android'
    ? ChannelSecureScreen()
    : const UnsupportedSecureScreen();

/// One instance for the app: it counts the holds. Tests override it.
final secureScreenProvider = Provider<SecureScreen>(
  (ref) => secureScreenFor(Platform.operatingSystem),
);
