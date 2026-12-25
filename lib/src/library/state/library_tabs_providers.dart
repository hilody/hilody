import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extension/state/extension_providers.dart';
import '../../platform/domain/setting.dart';
import '../../platform/state/settings_providers.dart';
import '../domain/library_tabs.dart';

/// Settings key `library.tabs`.
final Setting<LibraryTabsConfig> libraryTabsSetting = Setting(
  'library.tabs',
  LibraryTabsConfig.defaults,
  decode: LibraryTabsConfig.fromJson,
  encode: (c) => c.toJson(),
);

/// Order and visibility of the library tabs.
class LibraryTabsNotifier extends SettingNotifier<LibraryTabsConfig> {
  LibraryTabsNotifier() : super(libraryTabsSetting);

  /// See [LibraryTabsConfig.reorder] for the meaning of [to].
  Future<void> reorder(int from, int to) async => set(state.reorder(from, to));

  /// Throws [StateError] when disabling the last enabled tab.
  Future<void> setEnabled(LibraryTab tab, bool enabled) async =>
      set(state.withEnabled(tab, enabled));
}

final libraryTabsProvider =
    NotifierProvider<LibraryTabsNotifier, LibraryTabsConfig>(
      LibraryTabsNotifier.new,
    );

/// Whether the Offline tab exists now: an extension draws it and has something
/// to show.
final offlineTabShownProvider = Provider<bool>(
  (ref) =>
      ref.watch(localCopiesUiProvider)?.libraryPage != null &&
      ref.watch(localCopiesAvailableProvider),
);

/// Every tab that exists now, in the user's order, hidden ones included.
final existingLibraryTabsProvider = Provider<List<LibraryTab>>((ref) {
  final order = ref.watch(libraryTabsProvider.select((c) => c.order));
  final offline = ref.watch(offlineTabShownProvider);
  return [
    for (final t in order)
      if (t != LibraryTab.offline || offline) t,
  ];
});

/// The tabs on screen. Songs when the only enabled tab is one that does not
/// exist now.
final visibleLibraryTabsProvider = Provider<List<LibraryTab>>((ref) {
  final enabled = ref.watch(libraryTabsProvider.select((c) => c.enabled));
  final visible = [
    for (final t in ref.watch(existingLibraryTabsProvider))
      if (enabled.contains(t)) t,
  ];
  return visible.isEmpty ? const [LibraryTab.songs] : visible;
});
