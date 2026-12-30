import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/library_search_provider.dart';
import '../../../library/domain/browse/song_scope.dart';
import '../../../library/state/browse/song_list_providers.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart' show AlbumCard;
import '../../../library/ui/collections/artist_tile.dart' show ArtistCard;
import '../../../library/ui/selection/selection_inset.dart';
import '../../../library/ui/songs/song_tile.dart';
import '../../../library/ui/source_status_card.dart';
import '../../../online/domain/link/link_text.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/search_cloud_accounts.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/state/search/online_search_controller.dart';
import '../../../online/state/search/online_search_state.dart' as online;
import '../../../online/state/source/playing_sources_provider.dart';
import '../../../online/ui/online_root/recent_search_list.dart';
import '../../../online/ui/results/ask_row.dart';
import '../../../online/ui/results/result_chip.dart';
import '../../../online/ui/results/results_chips.dart';
import '../../../online/ui/results/search_place_button.dart';
import '../../../online/ui/results/search_place_sheet.dart';
import '../../../online/ui/rows/online_card_row.dart';
import '../../../online/ui/rows/online_card_tile.dart';
import '../../../online/ui/rows/online_top_result_card.dart';
import '../../../online/ui/rows/query_row.dart';
import '../../../online/ui/search/online_search_header.dart';
import '../../../online/ui/search/open_results.dart';
import '../../../online/ui/search/results_body.dart';
import '../state/search_focus.dart';
import 'everywhere_places.dart';
import 'everywhere_results.dart';
import 'search_history_record.dart';
import 'search_results_slivers.dart';

/// Wait after the last key before searching.
const _debounceDelay = Duration(milliseconds: 150);

/// The search screen: field, filter chips and results. Nothing typed shows the
/// recent searches; while a new query is read the old body stays.
///
/// With a source that can play or a cloud account to search, the field ends in
/// the button of the place searched: every place (the default), the library,
/// one source or one cloud account. The library is searched as the user types;
/// a source or an account only gets a text that was sent ([_sent]).
class LocalSearchView extends ConsumerStatefulWidget {
  const LocalSearchView({super.key});

  @override
  ConsumerState<LocalSearchView> createState() => _LocalSearchViewState();
}

class _LocalSearchViewState extends ConsumerState<LocalSearchView> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _field = FocusNode(debugLabel: 'library search field');

  /// Wraps the body: it only finds the rows for the arrow keys.
  final FocusNode _rows = FocusNode(
    debugLabel: 'library search rows',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Of the history list or the results, to reach the first row from the field.
  final ScrollController _scroll = ScrollController();

  Timer? _debounce;

  /// The query being read, and the one whose results are on screen.
  String _query = '';
  String _shown = '';
  SearchKind _kind = SearchKind.all;

  /// The place the fields above and below belong to.
  SearchPlace? _place;

  /// The text sent to the sources, empty once the field differs from it.
  String _sent = '';

  /// The chosen chip of the source's results; null = "Tất cả".
  ResultChip? _chip;

  /// Whether [place] is one source or account: nothing is shown as typed.
  static bool _isRemote(SearchPlace? place) =>
      place is PluginPlace || place is CloudPlace;

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _field.dispose();
    _rows.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Starts over in [place]: nothing of the old one stays on screen.
  void _enter(SearchPlace place) {
    if (place == _place) return;
    _place = place;
    _debounce?.cancel();
    _sent = '';
    _chip = null;
    _shown = '';
    _kind = SearchKind.all;
    _query = _isRemote(place) ? '' : _text.text.trim();
  }

  /// The field holds [text] now: an answer for another text gives way.
  void _leaveSent(String text) {
    if (text.trim() == _sent) return;
    _sent = '';
    _chip = null;
  }

  void _changed(String text) {
    _debounce?.cancel();
    if (_isRemote(ref.read(activeSearchPlaceProvider))) {
      setState(() => _leaveSent(text));
      return;
    }
    if (ref.read(activeSearchPlaceProvider) is AllPlaces) {
      setState(() => _leaveSent(text));
    }
    if (text.trim().isEmpty) {
      _apply('');
    } else {
      _debounce = Timer(_debounceDelay, () => _apply(text));
    }
  }

  void _apply(String text) {
    _debounce?.cancel();
    setState(() {
      _query = text.trim();
      if (_query.isEmpty) {
        _shown = '';
        _kind = SearchKind.all;
      }
    });
  }

  void _setText(String q) {
    _text.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
  }

  void _announceFill() {
    // Focus selects the text on desktop: put the caret back at the end.
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    showAppSnackBar(
      context,
      AppLocalizations.of(context).onlineEnterToSearch,
      duration: const Duration(seconds: 2),
    );
  }

  void _fill(String q) {
    // Drops the query still being read: its results are not for this text.
    _apply('');
    _setText(q);
    _leaveSent(q);
    _field.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _announceFill();
    });
  }

  void _submit(String q) {
    final place = ref.read(activeSearchPlaceProvider);
    if (place is AllPlaces || place is CloudPlace) {
      _submitEverywhere(q);
      return;
    }
    if (place is! PluginPlace) {
      recordSearch(ref, q);
      _apply(q);
      return;
    }
    // A pasted link is not a search: its own page, and never kept.
    if (isPastedLinkText(q)) {
      unawaited(openResults(context, ref, place.installId, q));
      return;
    }
    final query = q.trim();
    if (query.isEmpty) return;
    recordSearch(ref, q);
    // Sent again: a failed search tries again (one that answered is kept).
    // While `_sent` holds, the page watches that search.
    if (query == _sent) {
      final key = (installId: place.installId, query: query);
      ref.read(onlineSourceSearchProvider(key).notifier).retry();
    }
    setState(() {
      if (query != _sent) _chip = null;
      _sent = query;
    });
  }

  void _submitEverywhere(String q) {
    final query = q.trim();
    // A link is never sent to every source: with one it has its page there.
    if (isPastedLinkText(q)) {
      final sources = ref.read(playingSourcesProvider).value ?? const [];
      if (sources.length == 1) {
        unawaited(openResults(context, ref, sources.single.installId, q));
      } else if (ref.read(activeSearchPlaceProvider) is AllPlaces) {
        _apply(q);
      }
      return;
    }
    if (query.isEmpty) return;
    recordSearch(ref, q);
    final search = ref.read(everywhereProvider(query).notifier);
    // A search starts on "Tất cả", also one whose results are still kept.
    query == _sent
        ? search.resubmit(atTop: !_scroll.hasClients || _scroll.offset <= 0)
        : search.select(null);
    // One account never shows the library.
    if (ref.read(activeSearchPlaceProvider) is AllPlaces) _apply(q);
    setState(() => _sent = query);
  }

  Future<void> _choosePlace() async {
    _field.unfocus();
    final place = await showSearchPlaceSheet(context);
    if (!mounted || place == null) return;
    chooseSearchPlace(ref, place);
    setState(() {
      _enter(place);
      _chip = null;
    });
    if (_text.text.trim().isEmpty) return;
    if (place is LibraryPlace) {
      _apply(_text.text);
    } else {
      _submit(_text.text);
    }
  }

  void _openRecent(String q) {
    _setText(q);
    _submit(q);
  }

  void _refocus() {
    // A page pushed over the search (an album) keeps its place and no keyboard.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _field.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  /// The system's own Back, so the mobile shell decides where it goes.
  void _back() {
    _field.unfocus();
    Router.of(context).backButtonDispatcher
        ?.invokeCallback(Future.value(false));
  }

  /// Esc in the empty field: the desktop shell steps back, else [_back].
  void _leave(KeyEvent event) {
    if (Actions.maybeFind<KBackIntent>(context) != null) {
      Actions.invoke(context, KBackIntent(event));
    } else {
      _back();
    }
  }

  /// The row or card [node] belongs to.
  static Widget? _rowOf(FocusNode node) {
    Widget? row;
    node.context?.visitAncestorElements((e) {
      final widget = e.widget;
      if (widget is QueryRow ||
          widget is SongTile ||
          widget is AlbumCard ||
          widget is ArtistCard ||
          widget is AskRow ||
          widget is SourceStatusLine ||
          widget is OnlineCardRow ||
          widget is OnlineCardTile ||
          widget is OnlineTopResultCard) {
        row = widget;
      }
      return row == null;
    });
    return row;
  }

  /// Top to bottom, and left to right along a line of cards.
  List<FocusNode> get _rowNodes => rowFocusNodes(_rows, _rowOf)
    ..sort((a, b) {
      final top = a.rect.top.compareTo(b.rect.top);
      return top != 0 ? top : a.rect.left.compareTo(b.rect.left);
    });

  void _focusRow(FocusNode node, {bool up = false}) {
    node.requestFocus();
    unawaited(
      Scrollable.ensureVisible(
        node.context!,
        alignmentPolicy: up
            ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ),
    );
  }

  bool _focusFirstRow() {
    // Scrolled away: the first row may not even be built.
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final first = _rowNodes.firstOrNull;
        if (first != null) _focusRow(first);
      });
      return true;
    }
    final first = _rowNodes.firstOrNull;
    if (first != null) _focusRow(first);
    return first != null;
  }

  /// ↑ ↓ on a result (a history row handles its own). Song rows are stepped
  /// one by one, past their buttons; from the top of the results ↑ goes back
  /// to the field.
  KeyEventResult _onRowKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!up && event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    // ↓ from the `›` of a shelf goes to its first card, not the one under it.
    final from = focus?.context;
    if (!up && from?.findAncestorWidgetOfExactType<KSeeAllTitle>() != null) {
      final shelf = from!.findAncestorWidgetOfExactType<KShelf>();
      final first = shelf == null
          ? null
          : _rowNodes
                .where(
                  (n) => identical(
                    n.context?.findAncestorWidgetOfExactType<KShelf>(),
                    shelf,
                  ),
                )
                .firstOrNull;
      if (first != null) {
        _focusRow(first);
        // A shelf scrolled sideways has cards built left of its edge.
        unawaited(
          Scrollable.ensureVisible(
            first.context!,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ),
        );
        return KeyEventResult.handled;
      }
    }
    final row = focus == null ? null : _rowOf(focus);
    if (row == null || row is QueryRow) return KeyEventResult.ignored;
    final rows = _rowNodes;
    final at = rows.indexWhere((n) => _rowOf(n) == row);
    if (at < 0) return KeyEventResult.ignored;
    bool isLine(Widget? w) =>
        w is SongTile ||
        w is OnlineCardRow ||
        w is AskRow ||
        w is SourceStatusLine;
    // A list builds rows above the focused one, so nothing built above means
    // the top. A song row of a library list also knows its place.
    final atTop =
        rows[at].rect.top <= rows.first.rect.top &&
        (row is! SongTile || row.index == 0);
    if (up && atTop) {
      _field.requestFocus();
      return KeyEventResult.handled;
    }
    if (!isLine(row)) return KeyEventResult.ignored;
    final next = at + (up ? -1 : 1);
    if (next >= 0 && next < rows.length && isLine(_rowOf(rows[next]))) {
      _focusRow(rows[next], up: up);
    } else {
      // Past the last song: the shelves.
      focus!.focusInDirection(
        up ? TraversalDirection.up : TraversalDirection.down,
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    ref.listen(searchFocusProvider, (_, _) {
      // After the frame: the branch may still be coming on screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refocus();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });

    final place = ref.watch(activeSearchPlaceProvider);
    _enter(place);
    final sources = ref.watch(playingSourcesProvider).value ?? const [];
    final clouds = ref.watch(searchCloudAccountsProvider) ?? const [];
    final source = place is PluginPlace
        ? sources.where((s) => s.installId == place.installId).firstOrNull
        : null;
    final text = _text.text.trim();
    final searchKey = source == null || text.isEmpty || text != _sent
        ? null
        : (installId: source.installId, query: text);
    final account = place is CloudPlace
        ? clouds.where((a) => a.uid == place.accountUid).firstOrNull
        : null;
    final everywhere =
        (place is AllPlaces || account != null) &&
        text.isNotEmpty &&
        text == _sent;
    // The one source or account searched.
    final remoteName = source?.name ?? account?.name;
    final unfiltered = searchKey == null
        ? null
        : ref.watch(onlineSourceSearchProvider(searchKey));

    final fresh = _query.isEmpty
        ? null
        : ref.watch(librarySearchSongsProvider(_query));
    // Songs (or their failure) of the new query replace the whole body.
    if (fresh != null &&
        _query != _shown &&
        (fresh.hasValue || (fresh.hasError && !fresh.isLoading))) {
      _shown = _query;
      _kind = SearchKind.all;
    }
    final results = remoteName != null || everywhere || _shown.isEmpty
        ? null
        : SearchResults.watch(ref, query: _shown, kind: _kind);
    if (results != null) _kind = results.kind;

    final gutter = libraryGutter(context);
    final edge = EdgeInsets.symmetric(horizontal: desktop ? gutter : 0);
    final emptyLibrary =
        ref.watch(songCountProvider(const SongScope.all())).value == 0;

    // Typed and not sent yet: the library answers, under the row that sends.
    // Not for a link that no single source would get; with one, it is named.
    final link = isPastedLinkText(text);
    final askAll =
        place is AllPlaces &&
            !everywhere &&
            text.isNotEmpty &&
            (!link || sources.length == 1)
        ? AskRow(
            query: text,
            sourceName: link ? sources.single.name : null,
            onTap: () => _submit(_text.text),
          )
        : null;
    final Widget body;
    if (everywhere) {
      body = EverywhereResults(
        key: ValueKey((place.encode(), text)),
        query: text,
        names: {for (final s in sources) s.installId: s.name},
        controller: _scroll,
        onChipTap: _field.unfocus,
      );
    } else if (askAll != null && results == null) {
      body = const SizedBox.shrink();
    } else if (source != null && searchKey != null) {
      body = ResultsBody(
        key: ValueKey(searchKey),
        searchKey: searchKey,
        sourceName: source.name,
        chip: _chip,
        onChip: _chooseChip,
        controller: _scroll,
        onSearchScreen: true,
        lead: _sourceLine(searchKey, source.name, unfiltered!),
        // Its line above says it already.
        failedBody: const SizedBox.shrink(),
      );
    } else if (remoteName != null &&
        text.isNotEmpty &&
        // A link has its page at a source: under an account, only the single
        // one can be named.
        (account == null || !link || sources.length == 1)) {
      body = Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.all(desktop ? gutter : KSpace.x4),
          child: AskRow(
            query: text,
            sourceName: account != null && link
                ? sources.single.name
                : remoteName,
            onTap: () => _submit(_text.text),
          ),
        ),
      );
    } else if (results == null) {
      body = emptyLibrary && remoteName == null && place is! AllPlaces
          ? KEmpty(
              aboveDock: true,
              icon: KIcons.search,
              message: l10n.emptySearch,
            )
          : CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    desktop ? gutter : 0,
                    KSpace.x2,
                    desktop ? gutter : 0,
                    KSpace.x4,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: RecentSearchList(
                      sourceName: remoteName ?? '',
                      emptyIcon: KIcons.search,
                      emptyMessage: remoteName == null
                          ? l10n.emptySearch
                          : null,
                      onOpen: _openRecent,
                      onFill: _fill,
                      onLeaveRows: _field.requestFocus,
                    ),
                  ),
                ),
                const SelectionInsetSliver(),
              ],
            );
    } else {
      body = results.body(
        context,
        ref,
        controller: _scroll,
        onKind: _choose,
        onUsed: () => recordSearch(ref, _shown),
        quiet: askAll != null,
      );
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: desktop ? KLayout.readable : double.infinity,
        ),
        child: Column(
          children: [
            Padding(
              padding: edge,
              child: OnlineSearchHeader(
                controller: _text,
                focusNode: _field,
                title: l10n.navSearch,
                placeholder: l10n.searchFieldHint,
                fieldLabel: remoteName == null
                    ? l10n.searchFieldLabel
                    : l10n.onlineSearchPlaceholder(remoteName),
                onBack: desktop ? null : _back,
                onChanged: _changed,
                onSubmitted: _submit,
                // Desktop keeps the focus in the field after Enter.
                onEditingComplete: desktop ? _text.clearComposing : null,
                onEscapeWhenEmpty: _leave,
                onArrowDown: _focusFirstRow,
                trailing: sources.isEmpty && clouds.isEmpty
                    ? null
                    : SearchPlaceButton(
                        place: place,
                        name:
                            remoteName ??
                            (place is AllPlaces
                                ? l10n.searchAll
                                : l10n.navLibrary),
                        onPressed: _choosePlace,
                      ),
              ),
            ),
            Expanded(
              // Before a page or a menu opens: the route gives the focus back
              // on return, and it must not be the field (no keyboard).
              child: Listener(
                onPointerDown: (_) => _field.unfocus(),
                child: Focus(
                  focusNode: _rows,
                  onKeyEvent: _onRowKey,
                  // The top scrolls when a low window with the keyboard up
                  // has no room for it.
                  child: CustomMultiChildLayout(
                    delegate: _TopThenRest(),
                    children: [
                      LayoutId(
                        id: _Part.top,
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              // Above the chips of the library, which come
                              // and go as the text changes: the row must not
                              // move under a finger.
                              if (askAll != null)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: desktop ? gutter : KSpace.x4,
                                    vertical: KSpace.x2,
                                  ),
                                  child: askAll,
                                ),
                              ?results?.chips(context, onKind: _choose),
                              // Also while the first answer is awaited, so
                              // the results do not drop when it arrives.
                              if (source != null &&
                                  (unfiltered is online.SearchResults ||
                                      unfiltered is online.SearchLoading))
                                Container(
                                  alignment: AlignmentDirectional.centerStart,
                                  padding: const EdgeInsets.only(
                                    top: KSpace.x2,
                                  ),
                                  child: ResultsChips(
                                    results: unfiltered is online.SearchResults
                                        ? unfiltered
                                        : null,
                                    chip: _chip,
                                    sourceName: source.name,
                                    onChip: _chooseChip,
                                    allKinds: true,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      LayoutId(
                        id: _Part.rest,
                        child: KScrollInkSurface(child: body),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The line of the source when it failed, as for every place.
  Widget _sourceLine(SearchKey key, String name, online.OnlineSearchView view) {
    final failed = view is online.SearchFailed ? view : null;
    return EverywherePlaces(
      places: [
        PlaceStatus(
          PluginPlace(key.installId),
          failed == null ? PlaceState.done : PlaceState.failed,
          failure: failed?.failure,
          retryAt: failed?.retryAt,
          span: failed?.span,
        ),
      ],
      names: {key.installId: name},
      clouds: const {},
      single: true,
      announceFailure: true,
      onRetry: (_) =>
          ref.read(onlineSourceSearchProvider(key).notifier).retry(),
    );
  }

  void _chooseChip(ResultChip? chip) {
    _field.unfocus();
    setState(() => _chip = chip);
  }

  void _choose(SearchKind kind) {
    _field.unfocus();
    setState(() => _kind = kind);
  }
}

enum _Part { top, rest }

/// The top takes its own height, up to all of it; the rest what is left.
class _TopThenRest extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final top = layoutChild(_Part.top, BoxConstraints.loose(size));
    positionChild(_Part.top, Offset((size.width - top.width) / 2, 0));
    final left = size.height - top.height;
    final rest = layoutChild(
      _Part.rest,
      BoxConstraints(maxWidth: size.width, minHeight: left, maxHeight: left),
    );
    positionChild(
      _Part.rest,
      Offset((size.width - rest.width) / 2, top.height),
    );
  }

  @override
  bool shouldRelayout(_TopThenRest oldDelegate) => false;
}
