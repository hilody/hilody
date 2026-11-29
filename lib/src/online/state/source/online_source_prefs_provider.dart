import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/source/source_prefs.dart';

final _log = Logger('online_sources');

/// Settings key `online.sources`: current source, last use, pins.
final Setting<OnlineSourcePrefs> onlineSourcePrefsSetting = Setting(
  'online.sources',
  const OnlineSourcePrefs(),
  decode: OnlineSourcePrefs.decode,
  encode: (p) => p.encode(),
);

class OnlineSourcePrefsNotifier extends SettingNotifier<OnlineSourcePrefs> {
  OnlineSourcePrefsNotifier() : super(onlineSourcePrefsSetting);

  /// [from] is the source shown as current; [now] comes from the UI's clock.
  void pick({String? from, required String to, required DateTime now}) =>
      _write(state.pick(from: from, to: to, now: now));

  void togglePin(String id) => _write(state.togglePin(id));

  void _write(OnlineSourcePrefs next) {
    // Prune only when the installed list is known: an unknown list must not
    // wipe the history of sources that are merely not loaded yet.
    final installed = ref.read(installedPluginsProvider).value;
    final value = installed == null
        ? next
        : next.prunedTo({for (final r in installed) r.installId});
    unawaited(
      set(value).catchError((Object e) {
        _log.warning(
          'Saving the online source choice failed: ${e.runtimeType}',
        );
      }),
    );
  }
}

final onlineSourcePrefsProvider =
    NotifierProvider<OnlineSourcePrefsNotifier, OnlineSourcePrefs>(
      OnlineSourcePrefsNotifier.new,
    );
