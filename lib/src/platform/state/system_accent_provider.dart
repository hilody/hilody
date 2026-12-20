import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/system_accent/android_system_accent.dart';
import '../data/system_accent/linux_system_accent.dart';
import '../data/system_accent/unsupported_system_accent.dart';
import '../domain/system_accent.dart';

/// Creates the platform [SystemAccentSource] for an operating system name
/// (`Platform.operatingSystem`).
SystemAccentSource systemAccentSourceFor(String operatingSystem) =>
    switch (operatingSystem) {
      'android' => AndroidSystemAccent(),
      'linux' => LinuxSystemAccent(),
      _ => const UnsupportedSystemAccent(),
    };

/// Active [SystemAccentSource].
///
/// Defaults to [UnsupportedSystemAccent] so widget and bootstrap tests never
/// open a real D-Bus session or platform channel; `_launchHilody` injects the
/// real source through `buildHilodyRoot(createSystemAccent: ...)`.
final systemAccentSourceProvider = Provider<SystemAccentSource>(
  (ref) => const UnsupportedSystemAccent(),
);

/// Current [SystemAccentState]: returns `source.current` synchronously on the
/// first read and updates whenever `source.changes` emits.
final systemAccentProvider =
    NotifierProvider<SystemAccentNotifier, SystemAccentState>(
      SystemAccentNotifier.new,
    );

class SystemAccentNotifier extends Notifier<SystemAccentState> {
  @override
  SystemAccentState build() {
    final source = ref.watch(systemAccentSourceProvider);
    final sub = source.changes.listen((next) {
      if (ref.mounted) state = next;
    });
    ref.onDispose(sub.cancel);
    return source.current;
  }
}
