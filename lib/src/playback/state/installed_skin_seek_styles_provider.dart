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
  @override
  SkinDecodeFailures build() {
    ref.listen(installedSkinSeekStylesProvider, (_, next) {
      if (!next.hasValue) return;
      final pruned = state.reconciled(next.requireValue.byId);
      if (pruned != state) state = pruned;
    });
    return SkinDecodeFailures.empty;
  }

  /// Records a runtime decode failure for [skin]. Ignores stale failures when
  /// [installedSkinSeekStylesProvider] already holds a newer version, sha256 or
  /// revision for the same install id.
  void markFailed(InstalledSkinSeekStyle skin) {
    final current = ref
        .read(installedSkinSeekStylesProvider)
        .value
        ?.byId[skin.installId];
    if (current != null && current.decodeStamp != skin.decodeStamp) return;
    final next = state.withFailure(skin);
    if (next != state) state = next;
  }

  /// Clears any recorded runtime decode failure for [installId].
  void clear(String installId) {
    final next = state.withoutId(installId);
    if (next != state) state = next;
  }
}
