import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/song_lookup/song_rows.dart';
import '../../state/song_lookup/song_lookup_providers.dart';
import '../../state/song_lookup/song_sources_providers.dart';

/// The first results show when every source has answered, or after this long
/// once there is a row.
const songLookupShowAfter = Duration(seconds: 5);

/// What one open lookup sheet knows: the round, its merged rows and the source
/// listed alone.
class SongLookupModel extends ChangeNotifier {
  SongLookupModel({
    required this.round,
    required this.results,
    required List<SongSource> sources,
  }) {
    keep(sources);
    round.states.addListener(_answered);
    _timer = Timer(songLookupShowAfter, () {
      _late = true;
      _answered();
    });
    _answered();
  }

  final SongLookupRound round;
  final SongResults results;

  /// Every source seen while the sheet was open, so a removed one keeps its
  /// name.
  final sources = <String, SongSource>{};

  final _added = <String>{};
  final _retrying = <String>{};
  Timer? _timer;
  var _late = false;
  String? _filter;

  /// The count when the list first showed, which is what gets read out.
  int? firstCount;

  /// The source listed alone; null for all of them.
  String? get filter => _filter;

  set filter(String? id) {
    _filter = id;
    notifyListeners();
  }

  void keep(List<SongSource> list) {
    for (final s in list) {
      sources[s.id] = s;
    }
  }

  String name(String id) => sources[id]?.name ?? id;

  Map<String, SongSourceState> get states => round.states.value;

  bool pending(String id) =>
      states[id] is SongSourceWaiting || states[id] is SongSourceAsking;

  bool get anyPending => states.keys.any(pending);

  /// Whether [id] is being asked again after it gave no answer.
  bool retrying(String id) => _retrying.contains(id);

  /// Asks [id] again; its line stays where it is until it answers.
  void retry(String id) {
    _retrying.add(id);
    round.ask(id);
  }

  List<SongRow> get rows =>
      _filter == null ? results.rows : results.of(_filter!);

  void _answered() {
    _retrying.removeWhere((id) => !pending(id));
    final fresh = {
      for (final MapEntry(key: id, value: state) in states.entries)
        if (state case SongSourceDone(
          result: SongLookupFound(:final candidates),
        ))
          if (!_added.contains(id)) id: candidates,
    };
    // One call for the first show, so the answers are sorted together.
    if (fresh.isNotEmpty && (firstCount != null || _late || !anyPending)) {
      _added.addAll(fresh.keys);
      results.add(fresh);
      firstCount ??= results.rows.length;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    round.states.removeListener(_answered);
    round.cancel();
    super.dispose();
  }
}
