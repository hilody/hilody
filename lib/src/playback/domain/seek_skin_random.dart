import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'skin_seek_style.dart';

/// Minimum number of installed readable skins required for random-per-song
/// selection (so a new track never has to repeat the skin just shown).
const int minReadableSkinsForRandom = 2;

/// Random index generator returning an integer in `0 ..< max`.
typedef SeekRandomPickFn = int Function(int max);

/// Installed skins eligible for random-per-song selection: installed, readable
/// at the package level, and not in the runtime decode-failure set.
/// Built-in styles never take part.
List<InstalledSkinSeekStyle> readableRandomSkins(
  InstalledSkinSeekStyles installed,
  SkinDecodeFailures failures,
) => [
  for (final skin in installed.list)
    if (skin.applyingFailures(failures).isReadable) skin,
];

/// Picks one skin from [readable] without repeating [excludeInstallId].
///
/// Returns null when fewer than [minReadableSkinsForRandom] skins are
/// readable.
InstalledSkinSeekStyle? pickRandomSkin(
  List<InstalledSkinSeekStyle> readable, {
  String? excludeInstallId,
  required SeekRandomPickFn nextInt,
}) {
  if (readable.length < minReadableSkinsForRandom) return null;
  final candidates = [
    for (final skin in readable)
      if (skin.installId != excludeInstallId) skin,
  ];
  if (candidates.isEmpty) return null;
  final index = nextInt(candidates.length) % candidates.length;
  return candidates[index < 0 ? index + candidates.length : index];
}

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

/// In-memory random-per-song state: the skin picked for the current entry and
/// the skin pre-picked for the next entry. Never written to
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

  /// Skin shown for the current queue entry; null when random is off or fewer
  /// than [minReadableSkinsForRandom] skins are readable.
  final InstalledSkinSeekStyle? current;

  /// Skin pre-picked (and pre-decoded while watched) for the next entry; null
  /// when random is off or no next entry is pending (e.g. repeat-one).
  final InstalledSkinSeekStyle? next;

  /// Pre-picked next skin kept alive in the preloader while the installed skin
  /// list is reloading without a value and playback just switched to its
  /// target entry. Never exposed as [current] or counted as [active].
  final InstalledSkinSeekStyle? pendingPreload;

  /// Queue entry id [current] is bound to; null while idle or off.
  final int? currentEntryId;

  /// Queue entry id [next] is bound to; null when [next] is a standby pick for
  /// an unknown next entry (`RepeatMode.allShuffled` end of pass) or off.
  final int? nextEntryId;

  /// Whether random-per-song is actively supplying a skin.
  bool get active => current != null;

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
