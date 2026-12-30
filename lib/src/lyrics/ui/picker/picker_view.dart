import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/online/lyrics_match.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_search_state.dart';
import '../../domain/online/picker_order.dart';
import '../../state/online/lyrics_sources_provider.dart';
import '../../state/online/online_search_provider.dart';
import '../../state/track_lyrics_providers.dart';
import 'picker_controller.dart';

/// One source's part of the picker, with the source it came from.
class PickerGroup {
  const PickerGroup(this.source, this.part);

  final LyricsSource source;
  final SourceSearch part;
}

/// One result of the list, with where it stands and the source that gave it.
typedef PickerEntry = ({PickerRow row, PickerGroup group, LyricsMatch match});

/// Everything the picker draws, from the search, the sources and the song.
class PickerView {
  const PickerView({
    required this.waiting,
    required this.text,
    required this.groups,
    required this.rows,
    required this.sourceCount,
    required this.songDuration,
    required this.filter,
  });

  /// The sources or the first search are not there yet.
  final bool waiting;

  /// The text last searched.
  final String text;

  /// Every source that was asked, in the order asked.
  final List<PickerGroup> groups;

  /// The results the filter lets through, in the order shown.
  final List<PickerEntry> rows;

  /// Installed lyrics sources.
  final int sourceCount;
  final Duration? songDuration;

  /// The source shown alone, or null for all of them.
  final String? filter;

  /// The groups the filter lets through.
  List<PickerGroup> get visible => filter == null
      ? groups
      : [
          for (final g in groups)
            if (g.source.id == filter) g,
        ];

  /// The visible result [ref], or null.
  PickerEntry? find(ResultRef? ref) => ref == null
      ? null
      : rows.where((r) => r.match.candidate.ref == ref).firstOrNull;

  /// The first visible result: what the desktop list starts on.
  PickerEntry? get first => rows.firstOrNull;
}

final pickerViewProvider = Provider.autoDispose.family<PickerView, TrackId>((
  ref,
  id,
) {
  final loaded = ref.watch(lyricsSourcesLoadedProvider);
  final sources = ref.watch(lyricsSourcesProvider);
  final search = ref.watch(onlineSearchProvider(id));
  final picker = ref.watch(pickerControllerProvider(id));
  final duration = ref.watch(
    lyricsFactsProvider(id).select((f) => f.value?.duration),
  );
  final groups = [
    for (final s in sources)
      if (search.bySource[s.id] case final part?) PickerGroup(s, part),
  ];
  final filter = groups.any((g) => g.source.id == picker.filter)
      ? picker.filter
      : null;
  final results = {
    for (final g in groups)
      if (g.part.phase == SourceSearchPhase.results)
        for (final m in g.part.matches) m.candidate.ref: (group: g, match: m),
  };
  // One source alone is read in order, whenever its results came.
  final rows = filter == null
      ? picker.rows
      : mergePickerRows(const [], [
          for (final r in picker.rows)
            if (r.ref.providerId == filter) r,
        ], resort: true);
  return PickerView(
    waiting: !loaded || !picker.booted,
    text: search.text,
    groups: groups,
    rows: [
      for (final row in rows)
        if (results[row.ref] case final found?)
          (row: row, group: found.group, match: found.match),
    ],
    sourceCount: sources.length,
    songDuration: duration,
    filter: filter,
  );
});
