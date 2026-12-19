import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'seek_style_resolver.dart';
import 'skin_seek_style.dart';

/// Minimum number of eligible styles (or installed readable skins when built-ins
/// are excluded) required for random-per-song selection so a new track never
/// has to repeat the style just shown.
const int minReadableSkinsForRandom = 2;

/// Built-in seek bar styles eligible for random-per-song selection when
/// `playback.seek_skin_random_builtins` is on: every built-in shown in the
/// Seek bar style grid.
const List<SeekBarStyle> randomBuiltinSeekBarStyles = SeekBarStyle.values;

/// Random index generator returning an integer in `0 ..< max`.
typedef SeekRandomPickFn = int Function(int max);

/// Whether random-per-song can be enabled or remain active given
/// [readableSkinCount] and [includeBuiltins].
bool canEnableRandomSeekStyle({
  required int readableSkinCount,
  required bool includeBuiltins,
}) =>
    includeBuiltins &&
        randomBuiltinSeekBarStyles.length >= minReadableSkinsForRandom ||
    readableSkinCount >= minReadableSkinsForRandom;

/// Installed skins eligible for random-per-song selection: installed, readable
/// at the package level, and not in the runtime decode-failure set.
List<InstalledSkinSeekStyle> readableRandomSkins(
  InstalledSkinSeekStyles installed,
  SkinDecodeFailures failures,
) => [
  for (final skin in installed.list)
    if (skin.applyingFailures(failures).isReadable) skin,
];

/// Full candidate pool for random-per-song selection: every readable installed
/// skin, plus [randomBuiltinSeekBarStyles] when [includeBuiltins] is true.
List<SeekStyleChoice> randomSeekStylePool(
  List<InstalledSkinSeekStyle> readable, {
  required bool includeBuiltins,
}) => [
  for (final skin in readable) SkinSeekStyle(skin.installId),
  if (includeBuiltins)
    for (final style in randomBuiltinSeekBarStyles) BuiltinSeekStyle(style),
];

/// Picks one style from [readable] (and [randomBuiltinSeekBarStyles] when
/// [includeBuiltins] is true) without repeating [exclude].
///
/// Returns null when the pool has fewer than [minReadableSkinsForRandom]
/// entries.
SeekStyleChoice? pickRandomSeekStyle(
  List<InstalledSkinSeekStyle> readable, {
  required bool includeBuiltins,
  SeekStyleChoice? exclude,
  required SeekRandomPickFn nextInt,
}) {
  final pool = randomSeekStylePool(readable, includeBuiltins: includeBuiltins);
  if (pool.length < minReadableSkinsForRandom) return null;
  final candidates = [
    for (final choice in pool)
      if (choice != exclude) choice,
  ];
  if (candidates.isEmpty) return null;
  final index = nextInt(candidates.length) % candidates.length;
  return candidates[index < 0 ? index + candidates.length : index];
}

/// Picks one skin from [readable] without repeating [excludeInstallId].
///
/// Returns null when fewer than [minReadableSkinsForRandom] skins are
/// readable.
InstalledSkinSeekStyle? pickRandomSkin(
  List<InstalledSkinSeekStyle> readable, {
  String? excludeInstallId,
  required SeekRandomPickFn nextInt,
}) {
  final picked = pickRandomSeekStyle(
    readable,
    includeBuiltins: false,
    exclude: excludeInstallId == null ? null : SkinSeekStyle(excludeInstallId),
    nextInt: nextInt,
  );
  if (picked case SkinSeekStyle(:final installId)) {
    for (final skin in readable) {
      if (skin.installId == installId) return skin;
    }
  }
  return null;
}

/// The [SeekStyleChoice] represented by a drawn style.
SeekStyleChoice choiceOfDrawnStyle(DrawnSeekStyle drawn) => switch (drawn) {
  DrawnBuiltin(:final style) => BuiltinSeekStyle(style),
  DrawnSkin(:final skin) => SkinSeekStyle(skin.installId),
};

/// Resolves [choice] to a [DrawnSeekStyle] if it is currently eligible in the
/// random pool defined by [readableById] and [includeBuiltins]; otherwise null.
DrawnSeekStyle? resolveRandomChoice(
  SeekStyleChoice choice,
  Map<String, InstalledSkinSeekStyle> readableById, {
  required bool includeBuiltins,
}) => switch (choice) {
  BuiltinSeekStyle(:final style) =>
    includeBuiltins && randomBuiltinSeekBarStyles.contains(style)
        ? DrawnBuiltin(style)
        : null,
  SkinSeekStyle(:final installId) => switch (readableById[installId]) {
    final skin? => DrawnSkin(skin),
    null => null,
  },
};

/// Resolves the style to restore (or fall back to while random behaves as off):
/// prefers [beforeRandom] when present, else [storedChoice]. When that choice
/// names an installed skin that has been removed (absent from
/// [installedSkins]), returns the default [BuiltinSeekStyle(SeekBarStyle.bars)].
SeekStyleChoice resolveStyleBeforeRandom(
  SeekStyleChoice? beforeRandom,
  SeekStyleChoice storedChoice,
  Map<String, InstalledSkinSeekStyle>? installedSkins,
) {
  final choice = beforeRandom ?? storedChoice;
  if (choice case SkinSeekStyle(:final installId)) {
    if (installedSkins != null && !installedSkins.containsKey(installId)) {
      return const BuiltinSeekStyle(SeekBarStyle.bars);
    }
  }
  return choice;
}

/// The current and next queue entry pair observed by random-per-song selection
/// and preloading.
class SeekRandomQueuePair {
  const SeekRandomQueuePair({
    this.currentEntry,
    this.nextEntry,
    this.hasUnknownNext = false,
  });

  static const none = SeekRandomQueuePair();

  final int? currentEntry;
  final int? nextEntry;

  /// True at the end of a reshuffled-repeat pass (≥ 2 entries) where a new
  /// track is coming next in a fresh order whose entry id is not yet known.
  final bool hasUnknownNext;

  /// Whether another queue entry can follow the current one automatically.
  bool get wantsNext => nextEntry != null || hasUnknownNext;

  @override
  bool operator ==(Object other) =>
      other is SeekRandomQueuePair &&
      other.currentEntry == currentEntry &&
      other.nextEntry == nextEntry &&
      other.hasUnknownNext == hasUnknownNext;

  @override
  int get hashCode => Object.hash(currentEntry, nextEntry, hasUnknownNext);
}

/// In-memory random-per-song state: the style picked for the current entry and
/// the style pre-picked for the next entry. Never written to
/// `playback.seek_bar_style`.
class SeekRandomState {
  const SeekRandomState({
    this.current,
    this.next,
    this.pendingPreload,
    this.currentEntryId,
    this.nextEntryId,
  });

  static const off = SeekRandomState();

  /// Style shown for the current queue entry (built-in or readable skin); null
  /// when random is off or the eligible pool has fewer than
  /// [minReadableSkinsForRandom] entries.
  final DrawnSeekStyle? current;

  /// Style pre-picked (and pre-decoded while watched if it is a skin) for the
  /// next entry; null when random is off or no next entry is pending (e.g.
  /// repeat-one).
  final DrawnSeekStyle? next;

  /// Pre-picked next skin kept alive in the preloader while the installed skin
  /// list is reloading without a value and playback just switched to its
  /// target entry. Never exposed as [current] or counted as [active].
  final InstalledSkinSeekStyle? pendingPreload;

  /// Queue entry id [current] is bound to; null while idle or off.
  final int? currentEntryId;

  /// Queue entry id [next] is bound to; null when [next] is a standby pick for
  /// an unknown next entry (`RepeatMode.allShuffled` end of pass) or off.
  final int? nextEntryId;

  /// Whether random-per-song is actively supplying a style.
  bool get active => current != null;

  /// The [SeekStyleChoice] of [current], or null when inactive.
  SeekStyleChoice? get currentChoice =>
      current == null ? null : choiceOfDrawnStyle(current!);

  @override
  bool operator ==(Object other) =>
      other is SeekRandomState &&
      other.current == current &&
      other.next == next &&
      other.pendingPreload == pendingPreload &&
      other.currentEntryId == currentEntryId &&
      other.nextEntryId == nextEntryId;

  @override
  int get hashCode =>
      Object.hash(current, next, pendingPreload, currentEntryId, nextEntryId);
}

/// Result of toggling `playback.seek_skin_random_builtins`.
class SeekRandomBuiltinsResult {
  const SeekRandomBuiltinsResult({
    required this.turnedOffRandom,
    required this.persisted,
  });

  /// True when disabling built-in styles also turned random-per-song off
  /// because fewer than [minReadableSkinsForRandom] readable skins remained.
  final bool turnedOffRandom;

  /// Completes when the settings store writes finish.
  final Future<void> persisted;
}

/// Result of a manual style choice (tapping a card or pressing "Use" in
/// preview / store), so callers know whether random-per-song was turned off
/// and can undo both the style change and the random switch.
class SeekStyleSelectionResult {
  const SeekStyleSelectionResult({
    required this.changed,
    required this.turnedOffRandom,
    required this.previousRandomStored,
    required this.previousChoice,
    required this.previousBeforeRandom,
    required this.changeVersion,
    required this.persisted,
  });

  /// True when either the chosen style changed or random was turned off.
  final bool changed;

  /// True when random-per-song was active and this choice turned it off.
  final bool turnedOffRandom;

  /// True when `playback.seek_skin_random` was stored as true before this
  /// selection (including when it was acting as off with fewer than two
  /// readable skins).
  final bool previousRandomStored;

  /// The stored `playback.seek_bar_style` value before this selection.
  final SeekStyleChoice previousChoice;

  /// The stored `playback.seek_skin_before_random` value before this selection.
  final SeekStyleChoice? previousBeforeRandom;

  /// Change version stamped when this selection was applied; any later style
  /// or random mutation invalidates Undo for this result.
  final int changeVersion;

  /// Completes when the settings store writes finish.
  final Future<void> persisted;
}
