import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../platform/domain/setting.dart';
import '../../../platform/state/settings_providers.dart';
import '../../../plugins/domain/install/recent_sources.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/streaming_slot_preference.dart';
import '../../domain/source/source_list.dart';
import '../../domain/source/source_prefs.dart';
import '../match/info_note_setting.dart';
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
  /// The recent-sources list becomes [to], [from], the rest: the two most
  /// recently used sources are the ones Free keeps working. Under Free only a
  /// listed, unlocked source may be picked (a locked one, or an unknown list,
  /// is refused with no write at all), and [from] is recorded only when it is
  /// listed and unlocked too, so a pick never moves a source past the limit
  /// into the set. Returns whether the pick was applied.
  bool pick({String? from, required String to, required DateTime now}) {
    var recordedFrom = from;
    if (!ref.read(pluginStreamingUnlockedProvider)) {
      final view = buildSourcesView(ref.read, state).value;
      final locked = view?.lockedIds ?? const <String>{};
      final listed = {
        for (final r in view?.rows ?? const <SourceRowData>[]) r.installId,
      };
      if (view == null || !listed.contains(to) || locked.contains(to)) {
        _log.info('Pick of a locked or unknown source refused');
        return false;
      }
      if (from != null && (!listed.contains(from) || locked.contains(from))) {
        recordedFrom = null;
      }
    }
    _write(state.pick(from: from, to: to, now: now));
    final recent = recentAfterPick(
      ref.read(streamingSlotPreferenceProvider),
      from: recordedFrom,
      to: to,
    );
    unawaited(
      ref
          .read(streamingSlotPreferenceNotifierProvider.notifier)
          .set(recent)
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
    // A source that is gone takes its closed info note with it.
    if (installed != null && installed.length < 0) {
      ref.read(onlineInfoNoteClosedProvider.notifier).keepOnly({
        for (final r in installed) r.installId,
      });
    }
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
