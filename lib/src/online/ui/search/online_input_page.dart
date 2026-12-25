import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/suggest_controller.dart';
import '../online_root/recent_search_list.dart';
import '../rows/query_row.dart';
import 'online_leave.dart';
import 'online_search_header.dart';
import 'online_source_gate.dart';
import 'open_results.dart';
import 'suggestion_rows.dart';

/// Input page of one source's search: the field on top; nothing typed shows
/// the recent searches, text shows the plugin's suggestions. Enter, a
/// suggestion or a recent search opens the results page (a child route) and
/// records the query; Back from there keeps the text.
class OnlineInputPage extends ConsumerStatefulWidget {
  const OnlineInputPage({
    super.key,
    required this.installId,
    this.initialText = '',
  });

  final String installId;
  final String initialText;

  @override
  ConsumerState<OnlineInputPage> createState() => _OnlineInputPageState();
}

class _OnlineInputPageState extends ConsumerState<OnlineInputPage> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialText,
  );
  final FocusNode _focus = FocusNode(debugLabel: 'online search field');

  /// Wraps the rows under the field; `canRequestFocus: false`, it only lets
  /// ↓ in the field find the first row.
  final FocusNode _rows = FocusNode(
    debugLabel: 'online search rows',
    canRequestFocus: false,
    skipTraversal: true,
  );

  SuggestController get _suggest =>
      ref.read(suggestControllerProvider(widget.installId).notifier);

  @override
  void initState() {
    super.initState();
    if (widget.initialText.trim().isNotEmpty) {
      // Provider state is not written while the tree builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _suggest.typed(_text.text);
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _rows.dispose();
    super.dispose();
  }

  void _changed(String text) {
    setState(() {});
    _suggest.typed(text);
  }

  void _fill(String q) {
    _text.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    _changed(q);
    _focus.requestFocus();
    // Focus lands after this frame and, on desktop, selects the text: put
    // the caret back at the end.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
      }
    });
    showAppSnackBar(
      context,
      AppLocalizations.of(context).onlineEnterToSearch,
      duration: const Duration(seconds: 2),
    );
  }

  Future<void> _open(String q) async {
    if (q.trim().isEmpty) return;
    _suggest.submitted();
    await openResults(context, ref, widget.installId, q);
    // Back from the results: the text stays, so its suggestions return.
    if (mounted) _suggest.typed(_text.text);
  }

  /// ↓ in the field: focus on the first query row (a recent search or a
  /// suggestion), not on the buttons of the heading above them.
  /// False when there is no row to go to (the key stays the field's).
  bool _focusFirstRow() {
    for (final node in _rows.traversalDescendants) {
      if (node.canRequestFocus &&
          node.context?.findAncestorWidgetOfExactType<QueryRow>() != null) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The suggest controller learns what the plugin offers (and restarts)
    // after the plugin row loads or changes: ask again for the text typed.
    ref.listen(onlineCapabilitiesProvider(widget.installId), (_, _) {
      if (_text.text.trim().isNotEmpty) _suggest.typed(_text.text);
    });
    return OnlineSourceGate(
      installId: widget.installId,
      builder: (context, source) {
        final desktop = FormFactor.of(context) == FormFactor.desktop;
        final typed = _text.text.trim().isNotEmpty;
        final suggestions = ref.watch(
          suggestControllerProvider(widget.installId),
        );
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desktop ? KLayout.readable : double.infinity,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: desktop ? KLayout.gutterDesktop : 0,
              ),
              child: Column(
                children: [
                  OnlineSearchHeader(
                    controller: _text,
                    focusNode: _focus,
                    placeholder: l10n.onlineSearchPlaceholder(source),
                    onBack: () => leaveOnlinePage(context),
                    onChanged: _changed,
                    onSubmitted: _open,
                    onEscapeWhenEmpty: (_) => leaveOnlinePage(context),
                    onArrowDown: _focusFirstRow,
                  ),
                  Expanded(
                    child: CustomScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          // Mockup `.mpad`: rows start 8 px under the divider
                          // on mobile.
                          padding: EdgeInsets.only(
                            top: desktop ? 0 : KSpace.x2,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Focus(
                              focusNode: _rows,
                              child: typed
                                  ? SuggestionRows(
                                      query: _text.text,
                                      suggestions: suggestions,
                                      onOpen: _open,
                                      onFill: _fill,
                                    )
                                  : RecentSearchList(
                                      sourceName: source,
                                      onOpen: _open,
                                      onFill: _fill,
                                    ),
                            ),
                          ),
                        ),
                        const SelectionInsetSliver(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
