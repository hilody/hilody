import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/results/result_kind.dart';
import '../../state/search/online_search_state.dart';
import 'result_chip.dart';

/// The app's name of a kind, on its chip and over its part of "Tất cả".
String resultKindTitle(AppLocalizations l10n, ResultKind kind) =>
    switch (kind) {
      ResultKind.songs => l10n.libraryTabSongs,
      ResultKind.albums => l10n.libraryTabAlbums,
      ResultKind.artists => l10n.libraryTabArtists,
      ResultKind.playlists => l10n.navPlaylists,
    };

/// The chips under the "Kết quả cho" heading: "Tất cả", the kinds under the
/// app's names, then the source's own filters under its names. [chip] is the
/// chosen one, null for "Tất cả". Choosing one calls [onChip].
///
/// One line that starts at the heading's left edge and scrolls sideways when
/// the chips do not fit (the gutter is its scroll padding, so on a phone the
/// chips bleed to the screen edges). The chosen chip is brought into view.
///
/// With no [results] yet the same line waits for them: "Tất cả" chosen, every
/// kind dimmed, none usable and none read out, so nothing under it moves when
/// the answer arrives.
class ResultsChips extends StatefulWidget {
  const ResultsChips({
    super.key,
    required this.results,
    required this.chip,
    required this.sourceName,
    required this.onChip,
    this.allKinds = false,
  });

  /// The unfiltered answer the chips are read from; null while it is awaited.
  final SearchResults? results;
  final ResultChip? chip;
  final String sourceName;
  final ValueChanged<ResultChip?> onChip;

  /// Every kind has its chip, dimmed when the source has nothing for it.
  final bool allKinds;

  @override
  State<ResultsChips> createState() => _ResultsChipsState();
}

class _ResultsChipsState extends State<ResultsChips> {
  final _chosen = GlobalKey();
  final _row = GlobalKey();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void didUpdateWidget(ResultsChips old) {
    super.didUpdateWidget(old);
    // Another search starts at the chosen chip, wherever the line was scrolled.
    if (old.chip != widget.chip ||
        (old.results != null && widget.results == null)) {
      _reveal();
    }
  }

  /// Centres the chosen chip by moving only this row, never an ancestor.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _chosen.currentContext?.findRenderObject();
    final row = _row.currentContext?.findRenderObject();
    if (!mounted || !_scroll.hasClients) return;
    if (chip is! RenderBox || row is! RenderBox) return;
    final left = chip.localToGlobal(Offset.zero, ancestor: row).dx;
    final position = _scroll.position;
    final target = left + chip.size.width / 2 - position.viewportDimension / 2;
    _scroll.jumpTo(target.clamp(0, position.maxScrollExtent));
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gap = FormFactor.of(context) == FormFactor.desktop
        ? KSpace.x1 + 2
        : KSpace.x2;
    Widget chip(ResultChip? value, String title, {bool enabled = true}) {
      final selected = widget.chip == value;
      return KChip(
        key: selected ? _chosen : null,
        selected: selected,
        enabled: enabled,
        label: Text(title),
        onTap: () => widget.onChip(value),
      );
    }

    final results = widget.results;
    final waiting = results == null;
    final found = waiting ? const <ResultChip>[] : resultChips(results);
    final chips = [
      chip(null, l10n.onlineFilterAll),
      if (widget.allKinds || waiting)
        for (final kind in ResultKind.values)
          chip(
            (kind: kind, input: null),
            resultKindTitle(l10n, kind),
            enabled: found.contains((kind: kind, input: null)),
          ),
      for (final c in found)
        if (c.kind == null)
          chip(c, results!.filters.firstWhere((f) => f.input == c.input).title)
        else if (!widget.allKinds)
          chip(c, resultKindTitle(l10n, c.kind!)),
    ];
    final line = Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: Semantics(
        container: true,
        label: l10n.onlineFiltersLabel(widget.sourceName),
        // A mouse drags the row too, as on the app's shelves.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: {
              ...ScrollConfiguration.of(context).dragDevices,
              PointerDeviceKind.mouse,
            },
          ),
          child: SingleChildScrollView(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
            child: Row(
              key: _row,
              children: [
                for (var i = 0; i < chips.length; i++) ...[
                  if (i > 0) SizedBox(width: gap),
                  chips[i],
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // Always wrapped, so the line keeps its state when the answer arrives.
    return ExcludeSemantics(
      excluding: waiting,
      child: ExcludeFocus(
        excluding: waiting,
        child: IgnorePointer(ignoring: waiting, child: line),
      ),
    );
  }
}
