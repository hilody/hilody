import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/link_opener_channel.dart';
import '../data/link_opener_linux.dart';
import '../data/link_opener_unsupported.dart';
import '../domain/link_opener.dart';

/// The link opener for an operating system name (`Platform.operatingSystem`):
/// Linux, Android and iOS open links; every other system opens nothing.
@visibleForTesting
LinkOpener linkOpenerFor(String operatingSystem) => switch (operatingSystem) {
  'linux' => LinuxLinkOpener(),
  'android' || 'ios' => ChannelLinkOpener(),
  _ => const UnsupportedLinkOpener(),
};

/// Link opener of the running platform. Tests override it.
final linkOpenerProvider = Provider<LinkOpener>(
  (ref) => linkOpenerFor(Platform.operatingSystem),
);

/// Like [linkOpenerFor], for [ExternalLinkOpener].
@visibleForTesting
ExternalLinkOpener externalLinkOpenerFor(String operatingSystem) =>
    switch (operatingSystem) {
      'linux' => LinuxLinkOpener(),
      'android' || 'ios' => ChannelLinkOpener(),
      _ => const UnsupportedLinkOpener(),
    };

/// External link opener of the running platform. Tests override it.
final externalLinkOpenerProvider = Provider<ExternalLinkOpener>(
  (ref) => externalLinkOpenerFor(Platform.operatingSystem),
);
