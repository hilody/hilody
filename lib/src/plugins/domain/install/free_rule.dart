import '../package/plugin_kind.dart';

/// How many streaming plugins may work without Pro. The only place that holds
/// the number; texts take it as a parameter.
const freeStreamingLimit = 2;

/// The Free music-source rule: without Pro only [freeStreamingLimit]
/// streaming plugins may work. One function decides who holds those slots, for
/// the install gate, the alerts, the store list and the sources list alike.
///
/// Slots go, in this order, to
///  1. [recent]: the sources the user used last, newest first, when live and
///     their package folder is there;
///  2. the other live plugins whose folder is there, oldest first
///     ([liveStreamingIds] are oldest first);
///  3. the live plugins whose folder is gone ([missingIds]), oldest first.
/// A plugin whose folder is gone still takes a slot, so removing and
/// restoring files cannot get round the limit. Ids repeated in either input
/// count once; ids in [recent] that are not live are ignored.
Set<String> streamingSlotHolders(
  Iterable<String> liveStreamingIds,
  Set<String> missingIds, {
  List<String> recent = const [],
}) {
  final live = liveStreamingIds.toSet();
  final holders = <String>{};
  bool take(String id) {
    if (holders.length < freeStreamingLimit) holders.add(id);
    return holders.length < freeStreamingLimit;
  }

  for (final id in recent) {
    if (live.contains(id) && !missingIds.contains(id) && !take(id)) {
      return holders;
    }
  }
  for (final id in live) {
    if (!missingIds.contains(id) && !take(id)) return holders;
  }
  for (final id in live) {
    if (!take(id)) return holders;
  }
  return holders;
}

/// The streaming plugins in [liveStreamingIds] that may not work now: all but
/// the slot holders, none with Pro.
Set<String> lockedStreamingIds({
  required bool unlocked,
  required Iterable<String> liveStreamingIds,
  Set<String> missingIds = const {},
  List<String> recent = const [],
}) {
  if (unlocked) return const {};
  final holders = streamingSlotHolders(
    liveStreamingIds,
    missingIds,
    recent: recent,
  );
  return {
    for (final id in liveStreamingIds)
      if (!holders.contains(id)) id,
  };
}

/// Whether the streaming plugin [installId] may be written (installed,
/// updated, repaired, restored): always with Pro, else only when it holds a
/// slot or a slot is free. A holder's own update or repair is never blocked.
bool streamingInstallAllowed({
  required bool unlocked,
  required String installId,
  required Iterable<String> liveStreamingIds,
  Set<String> missingIds = const {},
  List<String> recent = const [],
}) {
  if (unlocked) return true;
  final holders = streamingSlotHolders(
    liveStreamingIds,
    missingIds,
    recent: recent,
  );
  return holders.contains(installId) || holders.length < freeStreamingLimit;
}

/// The Free limits count plugins by slot; both translation kinds share one.
enum FreeSlot { music, lyrics, translation, metadata, aiChat }

/// Plugins of a kind Free may install; a kind without a number has no limit.
const freePluginLimits = <FreeSlot, int>{FreeSlot.music: freeStreamingLimit};

/// The slot a plugin of [kind] takes; null when it takes none (an unknown
/// kind, or a view-only source).
FreeSlot? freeSlotOf(PluginKind? kind, {required bool playsMusic}) =>
    switch (kind) {
      null => null,
      PluginKind.lyrics => FreeSlot.lyrics,
      PluginKind.translate || PluginKind.aiTranslate => FreeSlot.translation,
      PluginKind.streaming => playsMusic ? FreeSlot.music : null,
      PluginKind.metadata => FreeSlot.metadata,
      PluginKind.aiChat => FreeSlot.aiChat,
      // Web search plugins are not counted in any plan.
      PluginKind.web => FreeSlot.aiChat,
    };

/// The rule of every slot but [FreeSlot.music]: nobody holds a slot and
/// nothing is locked. A plugin that is [installed] may always be written
/// (update, repair, restore), however many there are.
bool kindInstallAllowed({
  required bool unlocked,
  required bool installed,
  required int installedCount,
  required int? limit,
}) => unlocked || installed || limit == null || installedCount < limit;
