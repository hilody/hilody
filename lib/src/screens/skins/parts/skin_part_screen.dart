import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/skins/catalog_skin_entry.dart';
import '../../../plugins/domain/skins/skin_manifest.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/installed_skin_lyrics_source.dart';
import 'lyrics_part_screen.dart';
import 'seekbar_part_screen.dart';
import 'skin_part_preview.dart';

final _log = Logger('skin_part_screen');

/// A skin that has just been chosen: what to tell and how to take it back.
class SkinUsed {
  const SkinUsed({
    required this.message,
    required this.undo,
    this.turnedOffRandom = false,
  });

  final bool turnedOffRandom;

  final String Function(AppLocalizations l10n, String name) message;
  final void Function() undo;
}

/// What removing a skin changes in the settings of one part.
class SkinRemovalPlan {
  const SkinRemovalPlan({
    required this.note,
    required this.apply,
    this.turnsRandomOff = false,
  });

  /// What the dialog says will happen; null when the part is not in use.
  final String? Function(AppLocalizations l10n) note;

  /// Run after the skin is gone; returns what did happen.
  final Future<String? Function(AppLocalizations l10n)> Function() apply;

  final bool turnsRandomOff;
}

/// What the screens ask one part of a skin package: one class per part, so no
/// screen says "if lyrics, else seek bar".
abstract class SkinPartScreen {
  const SkinPartScreen();

  /// The part's name, as `SkinPart.name`.
  String get name;

  /// The settings page the store of this part goes back to.
  String get settingsPath;

  String kindLabel(AppLocalizations l10n);

  /// Of a package with several parts: the button that takes this one alone,
  /// the line that says it is in use, and what to tell after taking it.
  String onlyLabel(AppLocalizations l10n);
  String inUseLine(AppLocalizations l10n);
  String usedOfSet(
    AppLocalizations l10n,
    String name, {
    required bool randomOff,
  });

  /// The picture of this part a catalog item carries.
  CatalogSkinPreview? catalogPreview(SkinStoreItem item) =>
      item.catalogEntry?.preview[name];

  /// The preview of this part of [manifest]; null without one that is drawn
  /// from the manifest alone.
  SkinPartPreview? previewOf(SkinManifest manifest, LyricsSceneFiles? files) =>
      null;

  /// Whether the skin is the chosen one of this part.
  bool watchInUse(Ref ref, String installId);

  /// Chooses the skin; null when nothing changed.
  SkinUsed? use(ProviderContainer container, String installId);

  /// Taken before an install: the returned function chooses the installed skin
  /// unless the user chose something else meanwhile.
  SkinUsed? Function(String installId) beforeInstall(
    ProviderContainer container,
  );

  /// Read while the skin is still installed.
  SkinRemovalPlan planRemoval(ProviderContainer container, String installId);
}

/// Chooses every part of [choose] and words it as one; [set]: the package has
/// more parts than one; [fresh]: none of them was in use, so one that is left
/// alone is not worded as used. Null when nothing changed.
SkinUsed? useSkinParts(
  Map<SkinPartScreen, SkinUsed? Function()> choose, {
  required bool set,
  bool fresh = false,
}) {
  final done = {
    for (final MapEntry(key: part, value: use) in choose.entries) part: use(),
  };
  final used = done.values.nonNulls.toList();
  if (used.isEmpty) return null;
  if (!set) return used.first;
  final randomOff = used.any((u) => u.turnedOffRandom);
  final told = [
    for (final MapEntry(:key, :value) in done.entries)
      if (!fresh || value != null) key,
  ];
  return SkinUsed(
    turnedOffRandom: randomOff,
    message: (l10n, name) => told.length == 1
        ? told.single.usedOfSet(l10n, name, randomOff: randomOff)
        : randomOff
        ? l10n.skinsUsingSetRandomOff(name)
        : l10n.skinsUsingSet(name),
    undo: () {
      for (final one in used) {
        one.undo();
      }
    },
  );
}

/// In the order their notes are told.
const List<SkinPartScreen> skinPartScreens = [
  LyricsPartScreen(),
  SeekbarPartScreen(),
];

SkinPartScreen skinPartScreen(String name) =>
    skinPartScreens.firstWhere((part) => part.name == name);

/// The preview to show for [manifest] instead of the seek bar's: the part
/// [wanted], else the first one of a package without a seek bar.
SkinPartPreview? skinPartPreviewOf(
  SkinManifest? manifest,
  String? wanted, {
  LyricsSceneFiles? files,
}) {
  if (manifest == null) return null;
  final found = [
    for (final part in skinPartScreens) ?part.previewOf(manifest, files),
  ];
  return found.where((p) => p.part == wanted).firstOrNull ??
      (manifest.seekbar == null ? found.firstOrNull : null);
}

/// Whether the skin is the chosen one of a part.
final skinInUseProvider = Provider.autoDispose
    .family<bool, ({String part, String installId})>(
      (ref, key) => skinPartScreen(key.part).watchInUse(ref, key.installId),
    );

/// A setting write that fails is logged: the screen already shows the choice.
void logSkinWrite(String what, Future<Object?> write) {
  unawaited(() async {
    try {
      await write;
    } on Object catch (e, st) {
      _log.warning('$what failed: $e', e, st);
    }
  }());
}
