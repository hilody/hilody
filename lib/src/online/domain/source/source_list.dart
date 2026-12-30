import '../../../plugins/domain/install/free_rule.dart';
import '../contract/online_capabilities.dart';
import 'source_prefs.dart';

/// One installed streaming plugin as the list sees it.
class SourceEntry {
  const SourceEntry({
    required this.installId,
    required this.name,
    this.capabilities,
    this.broken = false,
    this.playsMusic = true,
    this.webPage,
  });

  final String installId;
  final String name;

  /// The manifest's `metadata.webPage`.
  final Uri? webPage;

  /// False for a view-only source, which takes no Free slot.
  final bool playsMusic;

  /// Null when the manifest does not parse.
  final OnlineCapabilities? capabilities;

  /// The manifest does not parse.
  final bool broken;
}

class SourceRowData {
  const SourceRowData({
    required this.installId,
    required this.name,
    required this.capabilities,
    required this.locked,
    required this.pinned,
    required this.usedAt,
    required this.isCurrent,
    required this.broken,
    this.playsMusic = true,
    this.webPage,
  });

  final String installId;
  final String name;

  /// The manifest's `metadata.webPage`.
  final Uri? webPage;
  final OnlineCapabilities? capabilities;
  final bool locked;
  final bool pinned;
  final DateTime? usedAt;
  final bool isCurrent;

  /// False for a view-only source.
  final bool playsMusic;

  /// The manifest does not parse or the package folder is missing.
  final bool broken;
}

class OnlineSourcesView {
  const OnlineSourcesView({
    required this.rows,
    required this.currentId,
    required this.unlocked,
  });

  /// Current first, then pinned, then the rest.
  final List<SourceRowData> rows;
  final String? currentId;
  final bool unlocked;

  Set<String> get lockedIds => {
    for (final r in rows)
      if (r.locked) r.installId,
  };
}

/// Builds the ordered list. [entries] are oldest install first; locking is the
/// app-wide Free rule over the same ids, so the sheet agrees with the store.
/// [recent] are the sources used last, newest first (the plugins setting): the
/// first ones listed with their folder hold the Free slots, and the first one
/// that is listed and not locked is current.
OnlineSourcesView buildSourceList({
  required List<SourceEntry> entries,
  required Set<String> missing,
  required bool unlocked,
  required OnlineSourcePrefs prefs,
  List<String> recent = const [],
}) {
  final ids = [for (final e in entries) e.installId];
  final locked = lockedStreamingIds(
    unlocked: unlocked,
    liveStreamingIds: [
      for (final e in entries)
        if (e.playsMusic) e.installId,
    ],
    missingIds: missing,
    recent: recent,
  );
  final index = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  // Pins count only with Pro.
  bool pinned(String id) => unlocked && prefs.pins.contains(id);
  int used(String id) => prefs.usedAtMs[id] ?? -1;

  // Pinned first, most recently used first, never used by install order.
  int compare(String a, String b) {
    final pin = (pinned(b) ? 1 : 0) - (pinned(a) ? 1 : 0);
    if (pin != 0) return pin;
    final byUse = used(b).compareTo(used(a));
    return byUse != 0 ? byUse : index[a]!.compareTo(index[b]!);
  }

  String? currentId;
  final recentOpen = recent.where(
    (id) => index.containsKey(id) && !locked.contains(id),
  );
  if (recentOpen.isNotEmpty) {
    currentId = recentOpen.first;
  } else {
    final candidates = [
      for (final id in ids)
        if (!locked.contains(id)) id,
    ]..sort(compare);
    currentId = candidates.firstOrNull;
  }

  final entryOf = {for (final e in entries) e.installId: e};
  final order = [...ids]
    ..sort((a, b) {
      if (a == currentId) return b == currentId ? 0 : -1;
      if (b == currentId) return 1;
      return compare(a, b);
    });
  return OnlineSourcesView(
    unlocked: unlocked,
    currentId: currentId,
    rows: [
      for (final id in order)
        SourceRowData(
          installId: id,
          name: entryOf[id]!.name,
          capabilities: entryOf[id]!.capabilities,
          locked: locked.contains(id),
          pinned: pinned(id),
          usedAt: prefs.usedAtMs[id] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(prefs.usedAtMs[id]!),
          isCurrent: id == currentId,
          broken: entryOf[id]!.broken || missing.contains(id),
          playsMusic: entryOf[id]!.playsMusic,
          webPage: entryOf[id]!.webPage,
        ),
    ],
  );
}

/// The rows that can play a song now (not view only, locked or broken), in the
/// order to try them: the [recent] ones first (newest first), then by last
/// use, then by [installOrder] (oldest first). Pins do not change it.
List<SourceRowData> playingSourceRows(
  Iterable<SourceRowData> rows, {
  required List<String> installOrder,
  List<String> recent = const [],
}) {
  int rank(String id) {
    final i = recent.indexOf(id);
    return i < 0 ? recent.length : i;
  }

  int used(SourceRowData r) => r.usedAt?.millisecondsSinceEpoch ?? -1;
  return [
    for (final r in rows)
      if (r.playsMusic && !r.locked && !r.broken) r,
  ]..sort((a, b) {
    var by = rank(a.installId).compareTo(rank(b.installId));
    if (by == 0) by = used(b).compareTo(used(a));
    if (by != 0) return by;
    return installOrder
        .indexOf(a.installId)
        .compareTo(installOrder.indexOf(b.installId));
  });
}
