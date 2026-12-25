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
import '../../../library/ui/selection/selection_inset.dart';
import '../../../library/ui/songs/song_tile.dart';
import '../../../online/ui/online_root/recent_search_list.dart';
import '../../../online/ui/rows/query_row.dart';
import '../../../online/ui/search/online_search_header.dart';
import '../state/search_focus.dart';
import 'search_history_record.dart';
import 'search_results_slivers.dart';

/// Wait after the last key before searching.
const _debounceDelay = Duration(milliseconds: 150);

/// The search screen: field, filter chips and results. Nothing typed shows the
/// recent searches; while a new query is read the old body stays.
class LocalSearchView extends ConsumerStatefulWidget {
  const LocalSearchView({
    super.key,
    this.initialQuery = '',
    this.fillOnly = false,
    this.pushed = false,
  });

  final String initialQuery;

  /// Only put [initialQuery] in the field (↖).
  final bool fillOnly;

  /// Pushed over the mobile root: the header has a Back.
  final bool pushed;

  @override
  ConsumerState<LocalSearchView> createState() => _LocalSearchViewState();
}

class _LocalSearchViewState extends ConsumerState<LocalSearchView> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialQuery,
  );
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

  @override
  void initState() {
    super.initState();
    if (!widget.fillOnly) _query = widget.initialQuery.trim();
    if (widget.fillOnly) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _announceFill();
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _field.dispose();
    _rows.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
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
    _field.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _announceFill();
    });
  }

  void _submit(String q) {
    recordSearch(ref, q);
    _apply(q);
  }

  void _openRecent(String q) {
    _setText(q);
    _submit(q);
  }

  void _refocus() {
    _field.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  /// Esc in the empty field: the shell steps back, else this page pops.
  void _leave(KeyEvent event) {
    if (Actions.maybeFind<KBackIntent>(context) != null) {
      Actions.invoke(context, KBackIntent(event));
    } else {
      unawaited(Navigator.maybePop(context));
    }
  }

  static Widget? _rowOf(FocusNode node) =>
      node.context?.findAncestorWidgetOfExactType<QueryRow>() ??
      node.context?.findAncestorWidgetOfExactType<SongTile>();

  List<FocusNode> get _rowNodes => rowFocusNodes(_rows, _rowOf);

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
    if (!_scroll.hasClients) return false;
    // Scrolled away: the first row may not even be built.
    if (_scroll.offset > 0) {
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

  /// ↑ ↓ on a song row (a history row handles its own).
  KeyEventResult _onRowKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final up = event.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!up && event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    final row = focus == null ? null : _rowOf(focus);
    if (row is! SongTile) return KeyEventResult.ignored;
    if (up && row.index == 0) {
      _field.requestFocus();
      return KeyEventResult.handled;
    }
    final rows = _rowNodes;
    final next = rows.indexWhere((n) => _rowOf(n) == row) + (up ? -1 : 1);
    if (next >= 0 && next < rows.length) {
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
    final results = _shown.isEmpty
        ? null
        : SearchResults.watch(ref, query: _shown, kind: _kind);
    if (results != null) _kind = results.kind;

    final gutter = libraryGutter(context);
    final edge = EdgeInsets.symmetric(horizontal: desktop ? gutter : 0);
    final emptyLibrary =
        ref.watch(songCountProvider(const SongScope.all())).value == 0;

    final Widget body;
    if (results == null) {
      body = emptyLibrary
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
                      sourceName: '',
                      emptyIcon: KIcons.search,
                      emptyMessage: l10n.emptySearch,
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
                fieldLabel: l10n.searchFieldLabel,
                autofocus: widget.initialQuery.isEmpty || widget.fillOnly,
                onBack: widget.pushed && !desktop
                    ? () => unawaited(Navigator.maybePop(context))
                    : null,
                onChanged: _changed,
                onSubmitted: _submit,
                // Desktop keeps the focus in the field after Enter.
                onEditingComplete: desktop ? _text.clearComposing : null,
                onEscapeWhenEmpty: _leave,
                onArrowDown: _focusFirstRow,
              ),
            ),
            ?results?.chips(context, onKind: _choose),
            Expanded(
              // Before a page or a menu opens: the route gives the focus back
              // on return, and it must not be the field (no keyboard).
              child: Listener(
                onPointerDown: (_) => _field.unfocus(),
                child: Focus(
                  focusNode: _rows,
                  onKeyEvent: _onRowKey,
                  child: body,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _choose(SearchKind kind) {
    _field.unfocus();
    setState(() => _kind = kind);
  }
}
