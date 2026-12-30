import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/lyrics_facts.dart';
import '../../domain/online/lyrics_match_keys.dart';
import '../../domain/online/online_search_state.dart';
import '../../domain/online/picker_order.dart';
import '../../state/online/online_search_provider.dart';
import '../../state/track_lyrics_providers.dart';

final _log = Logger('lyrics_picker');

/// How long a new search may still reorder the results, when the user does not
/// touch them before.
const pickerSettleAfter = Duration(seconds: 5);

/// The text the picker starts from: "title artist" of the song, cleaned of
/// video and channel noise like an automatic search, empty when it has
/// neither.
String defaultQueryText(LyricsFacts? facts) {
  final title = facts?.title;
  final artist = facts?.artist;
  var text = title == null || title.trim().isEmpty
      ? ''
      : searchTitle(title, artist: artist, artists: facts!.artists);
  var name = artist == null ? '' : searchArtist(artist);
  // A streamed video title `Artist - Song` names the artist the channel hides.
  final split = facts?.item != null && text.isNotEmpty
      ? splitVideoTitle(title!, artist: artist, artists: facts!.artists)
      : null;
  if (split != null) {
    text = split.title;
    name = split.artist;
  }
  return [text, name].where((p) => p.isNotEmpty).join(' ');
}

/// What the user chose in the picker. The results themselves are the
/// `onlineSearchProvider` state; a choice that no longer matches a result
/// (a newer search, a removed plugin) reads as none.
class PickerState {
  const PickerState({
    this.filter,
    this.selected,
    this.booted = false,
    this.text = '',
    this.defaultText = '',
    this.rows = const [],
  });

  /// Install id of the one source shown; null shows every source.
  final String? filter;

  /// The result chosen on the desktop list.
  final ResultRef? selected;

  /// The first search was started (before that the picker only waits).
  final bool booted;

  /// What the search field holds. Kept here so it survives a change of
  /// layout (the window crossing the desktop breakpoint rebuilds the picker).
  final String text;

  /// The query the picker opened with.
  final String defaultText;

  /// The results of every source in the order shown.
  final List<PickerRow> rows;

  PickerState copyWith({
    String? Function()? filter,
    ResultRef? Function()? selected,
    bool? booted,
    String? text,
    String? defaultText,
    List<PickerRow>? rows,
  }) => PickerState(
    filter: filter == null ? this.filter : filter(),
    selected: selected == null ? this.selected : selected(),
    booted: booted ?? this.booted,
    text: text ?? this.text,
    defaultText: defaultText ?? this.defaultText,
    rows: rows ?? this.rows,
  );
}

/// Filter, selection, order and the first search of one track's picker.
class PickerController extends Notifier<PickerState> {
  PickerController(this.trackId);

  final TrackId trackId;

  /// The sources whose results are in [PickerState.rows].
  final _seen = <String>{};

  /// New results may reorder the list until then; null once it was touched.
  DateTime? _movesUntil;

  @override
  PickerState build() {
    // Keeps the facts alive while [boot] waits for them.
    ref.listen(lyricsFactsProvider(trackId), (_, _) {});
    ref.listen(onlineSearchProvider(trackId), (_, search) => _take(search));
    return const PickerState();
  }

  /// A new search starts a new list.
  void _begin() {
    _seen.clear();
    _movesUntil = clock.now().add(pickerSettleAfter);
    state = state.copyWith(rows: const []);
  }

  /// What is on screen stops moving: later results go under it. With nothing
  /// listed there is nothing to keep still.
  void hold() {
    if (state.rows.isNotEmpty) _movesUntil = null;
  }

  /// Places the results of the sources that just answered. Each source is
  /// placed once, so lyrics fetched later move nothing.
  void _take(OnlineSearchState search) {
    final facts = ref.read(lyricsFactsProvider(trackId)).value;
    final fresh = <PickerRow>[];
    for (final (source, MapEntry(key: id, value: part))
        in search.bySource.entries.indexed) {
      if (part.phase != SourceSearchPhase.results || !_seen.add(id)) continue;
      for (final (position, m) in part.matches.indexed) {
        fresh.add(
          PickerRow(
            ref: m.candidate.ref,
            group: pickerGroupOf(
              search.text,
              m,
              artist: facts?.artist,
              artists: facts?.artists ?? const [],
            ),
            rejected: m.rejected,
            body: m.candidate.body,
            delta: m.delta,
            source: source,
            position: position,
          ),
        );
      }
    }
    if (fresh.isEmpty) return;
    state = state.copyWith(
      rows: mergePickerRows(
        state.rows,
        fresh,
        resort: _movesUntil?.isAfter(clock.now()) ?? false,
      ),
    );
  }

  OnlineSearchNotifier get _search =>
      ref.read(onlineSearchProvider(trackId).notifier);

  /// Starts the first search from the song's tags and returns the text the
  /// field holds. Does nothing twice, and never replaces a search the user
  /// already made (a `submit` while the song's facts were loading). A failed
  /// facts read searches with nothing: the picker leaves its loading state
  /// and the user types the query.
  Future<String> boot() async {
    if (state.booted) return state.text;
    LyricsFacts? facts;
    try {
      facts = await ref.read(lyricsFactsProvider(trackId).future);
    } on Object catch (e) {
      _log.warning('picker facts read failed: ${e.runtimeType}');
    }
    if (!ref.mounted || state.booted) return state.text;
    final text = defaultQueryText(facts);
    // A blank text searches nothing.
    if (text.trim().isNotEmpty) _begin();
    state = state.copyWith(
      booted: true,
      // The user may have typed while the facts were loading.
      text: state.text.isEmpty ? text : state.text,
      defaultText: text,
    );
    unawaited(_search.search(text));
    return text;
  }

  /// Remembers what the field holds.
  void setText(String text) {
    if (text != state.text) state = state.copyWith(text: text);
  }

  /// Searches [text] (a newer search replaces the older one). A blank text
  /// searches nothing and keeps what is listed.
  Future<void> submit(String text) {
    if (text.trim().isEmpty) {
      state = state.copyWith(booted: true, text: text);
      return Future.value();
    }
    _begin();
    state = state.copyWith(booted: true, text: text, selected: () => null);
    return _search.search(text);
  }

  void setFilter(String? sourceId) {
    hold();
    state = state.copyWith(filter: () => sourceId, selected: () => null);
  }

  void select(ResultRef? ref) {
    hold();
    state = state.copyWith(selected: () => ref);
  }
}

final pickerControllerProvider = NotifierProvider.autoDispose
    .family<PickerController, PickerState, TrackId>(PickerController.new);
