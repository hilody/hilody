import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/skin_seek_style.dart';

/// Every installed seek bar skin, readable or not.
///
/// Defaults to an empty list until installed-skin storage is connected; tests
/// override this provider.
final installedSkinSeekStylesProvider =
    NotifierProvider<
      InstalledSkinSeekStylesNotifier,
      AsyncValue<InstalledSkinSeekStyles>
    >(InstalledSkinSeekStylesNotifier.new);

class InstalledSkinSeekStylesNotifier
    extends Notifier<AsyncValue<InstalledSkinSeekStyles>> {
  @override
  AsyncValue<InstalledSkinSeekStyles> build() =>
      AsyncData(InstalledSkinSeekStyles.empty);
}

/// In-memory set of installed skins whose assets failed to decode at runtime.
///
/// Kept separate from [installedSkinSeekStylesProvider] so recording a decode
/// failure never rebuilds the installed-skins list or triggers a decode loop.
/// Entries clear automatically when a skin is updated, reinstalled (new
/// version, sha256 or revision), or removed.
final skinDecodeFailuresProvider =
    NotifierProvider<SkinDecodeFailuresNotifier, SkinDecodeFailures>(
      SkinDecodeFailuresNotifier.new,
    );

class SkinDecodeFailuresNotifier extends Notifier<SkinDecodeFailures> {
  InstalledSkinSeekStyles? _lastInstalled;

  @override
  SkinDecodeFailures build() {
    final initial = ref.read(installedSkinSeekStylesProvider);
    _lastInstalled = initial.hasValue ? initial.requireValue : null;
    ref.listen(installedSkinSeekStylesProvider, (_, next) {
      if (!next.hasValue) return;
      final installed = next.requireValue;
      _lastInstalled = installed;
      final pruned = state.reconciled(installed.byId);
      if (pruned != state) state = pruned;
    });
    return SkinDecodeFailures.empty;
  }

  /// Records a runtime decode failure for [skin]. Requires a matching
  /// installed row (retaining the last authoritative snapshot across
  /// loading/error refreshes), so late failures for removed skins or older
  /// version/sha256/revision stamps never enter or overwrite the set.
  void markFailed(InstalledSkinSeekStyle skin) {
    final live = ref.read(installedSkinSeekStylesProvider);
    if (live.hasValue) {
      _lastInstalled = live.requireValue;
    }
    final current = _lastInstalled?.byId[skin.installId];
    if (current == null || current.decodeStamp != skin.decodeStamp) return;
    final next = state.withFailure(skin);
    if (next != state) state = next;
  }

  /// Clears a session decode failure for [installId] so the skin can be
  /// re-read and re-decoded on retry.
  void clearFailure(String installId) {
    final next = state.without(installId);
    if (next != state) state = next;
  }
}
