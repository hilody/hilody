import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/lyrics_facts.dart';
import '../../domain/online/lyrics_match_keys.dart';
import '../../domain/online/online_search_state.dart';
import '../../state/online/online_search_provider.dart';
import '../../state/track_lyrics_providers.dart';

final _log = Logger('lyrics_picker');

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

  PickerState copyWith({
    String? Function()? filter,
    ResultRef? Function()? selected,
    bool? booted,
    String? text,
    String? defaultText,
  }) => PickerState(
    filter: filter == null ? this.filter : filter(),
    selected: selected == null ? this.selected : selected(),
    booted: booted ?? this.booted,
    text: text ?? this.text,
    defaultText: defaultText ?? this.defaultText,
  );
}

/// Filter, selection and the first search of one track's picker.
class PickerController extends Notifier<PickerState> {
  PickerController(this.trackId);

  final TrackId trackId;

  @override
  PickerState build() {
    // Keeps the facts alive while [boot] waits for them.
    ref.listen(lyricsFactsProvider(trackId), (_, _) {});
    return const PickerState();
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

  /// Searches [text] (a newer search replaces the older one).
  Future<void> submit(String text) {
    state = state.copyWith(booted: true, text: text, selected: () => null);
    return _search.search(text);
  }

  void setFilter(String? sourceId) =>
      state = state.copyWith(filter: () => sourceId, selected: () => null);

  void select(ResultRef? ref) => state = state.copyWith(selected: () => ref);

  /// Asks the disabled sources [ids] (all of them when null), only now.
  Future<void> searchDisabled({Set<String>? ids}) =>
      _search.searchDisabled(ids: ids);
}

final pickerControllerProvider = NotifierProvider.autoDispose
    .family<PickerController, PickerState, TrackId>(PickerController.new);
