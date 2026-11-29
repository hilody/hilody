import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/streaming_slot_preference.dart';
import '../../domain/source/source_prefs.dart';
import 'online_sources_view.dart';

final _log = Logger('online_sources');

/// Settings key `online.sources`: last use and pins. The current source is the
/// plugins setting `plugins.streamingSlot`.
final Setting<OnlineSourcePrefs> onlineSourcePrefsSetting = Setting(
  'online.sources',
  const OnlineSourcePrefs(),
  decode: OnlineSourcePrefs.decode,
  encode: (p) => p.encode(),
);

class OnlineSourcePrefsNotifier extends SettingNotifier<OnlineSourcePrefs> {
  OnlineSourcePrefsNotifier() : super(onlineSourcePrefsSetting);

  /// [from] is the source shown as current; [now] comes from the UI's clock.
  ///
  /// Under Free only a listed, unlocked source may be picked: the pick moves
  /// the slot holder, so a locked one (or an unknown list) is refused with no
  /// write at all. Returns whether the pick was applied.
  bool pick({String? from, required String to, required DateTime now}) {
    if (!ref.read(pluginStreamingUnlockedProvider)) {
      final view = buildSourcesView(ref.read, state).value;
      final allowed =
          view != null &&
          view.rows.any((r) => r.installId == to) &&
          !view.lockedIds.contains(to);
      if (!allowed) {
        _log.info('Pick of a locked or unknown source refused');
        return false;
      }
    }
    _write(state.pick(from: from, to: to, now: now));
    unawaited(
      ref
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set(to)
          .catchError((Object e) {
            _log.warning('Saving the current source failed: ${e.runtimeType}');
          }),
    );
    return true;
  }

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
