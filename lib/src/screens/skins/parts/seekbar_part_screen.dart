import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/domain/seek_skin_random.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../playback/state/seek_skin_random_provider.dart';
import '../../../plugins/domain/skins/catalog_skin_entry.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../settings/settings_routes.dart';
import '../../settings/ui/appearance/seek_bar_removal_reset.dart';
import 'skin_part_screen.dart';

/// The seek bar part: choosing a skin also turns random-per-song off.
class SeekbarPartScreen extends SkinPartScreen {
  const SeekbarPartScreen();

  @override
  String get name => 'seekbar';

  @override
  String get settingsPath => SettingsPaths.seekBar;

  @override
  String kindLabel(AppLocalizations l10n) => l10n.skinsFilterKindSeekbar;

  @override
  String onlyLabel(AppLocalizations l10n) => l10n.skinsPreviewOnlySeekbar;

  @override
  String inUseLine(AppLocalizations l10n) => l10n.skinsPreviewSeekbarInUse;

  @override
  String usedOfSet(
    AppLocalizations l10n,
    String name, {
    required bool randomOff,
  }) => randomOff
      ? l10n.skinsUsingSeekbarOfSetRandomOff(name)
      : l10n.skinsUsingSeekbarOfSet(name);

  @override
  CatalogSkinPreview? catalogPreview(SkinStoreItem item) => item.preview;

  @override
  bool watchInUse(Ref ref, String installId) => isManuallySelectedSeekSkin(
    ref.watch(manuallySelectedSeekSkinIdProvider),
    installId,
  );

  @override
  SkinUsed? use(ProviderContainer container, String installId) {
    final next = SkinSeekStyle(installId);
    final selection = container
        .read(seekRandomStateProvider.notifier)
        .chooseStyle(next);
    if (!selection.changed) return null;
    logSkinWrite('choosing seek bar skin', selection.persisted);
    return SkinUsed(
      turnedOffRandom: selection.turnedOffRandom,
      message: (l10n, name) => selection.turnedOffRandom
          ? l10n.skinsSeekBarUsingRandomOff(name)
          : l10n.skinsSeekBarUsing(name),
      undo: () => logSkinWrite(
        'undoing seek bar skin choice',
        container
            .read(seekRandomStateProvider.notifier)
            .undoChooseStyle(selection, applied: next),
      ),
    );
  }

  @override
  SkinUsed? Function(String installId) beforeInstall(
    ProviderContainer container,
  ) {
    final atStart = container.read(seekRandomStateProvider.notifier);
    final version = atStart.changeVersion;
    return (installId) {
      final now = container.read(seekRandomStateProvider.notifier);
      if (!identical(now, atStart) || now.changeVersion != version) return null;
      return use(container, installId);
    };
  }

  @override
  SkinRemovalPlan planRemoval(ProviderContainer container, String installId) {
    final chosen =
        container.read(seekStyleChoiceProvider) == SkinSeekStyle(installId);
    final fallback =
        container.read(seekFallbackChoiceProvider) == SkinFallback(installId);
    return SkinRemovalPlan(
      note: (l10n) => seekRemovalNote(l10n, chosen: chosen, fallback: fallback),
      turnsRandomOff: _turnsRandomOff(container, installId),
      apply: () async {
        final reset = await resetSeekBarAfterRemoval(
          container,
          installId: installId,
        );
        return (l10n) => seekRemovalNote(
          l10n,
          chosen: reset.chosen,
          fallback: reset.fallback,
        );
      },
    );
  }

  bool _turnsRandomOff(ProviderContainer container, String installId) {
    if (!container.read(seekSkinRandomProvider)) return false;
    if (container.read(seekSkinRandomBuiltinsProvider)) return false;
    final installedAsync = container.read(installedSkinSeekStylesProvider);
    if (!installedAsync.hasValue || installedAsync.hasError) return false;
    final installed = installedAsync.requireValue;
    final failures = container
        .read(skinDecodeFailuresProvider)
        .reconciled(installed.byId);
    final remaining = readableRandomSkins(
      installed,
      failures,
    ).where((s) => s.installId != installId).length;
    return !canEnableRandomSeekStyle(
      readableSkinCount: remaining,
      includeBuiltins: false,
    );
  }
}
