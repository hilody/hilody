import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/link/link_text.dart';
import '../../state/search/online_search_controller.dart';
import '../results/result_chip.dart';
import 'online_leave.dart';
import 'online_link_page.dart';
import 'online_source_gate.dart';
import 'results_body.dart';

/// Results of one search: no input, `[←]` and a header title that shows
/// once "Kết quả cho “…”" has scrolled out of sight. [query] is the text as
/// typed.
class OnlineResultsPage extends StatefulWidget {
  const OnlineResultsPage({
    super.key,
    required this.installId,
    required this.query,
    this.open = false,
  });

  final String installId;
  final String query;

  /// See [OnlineLinkPage.open].
  final bool open;

  @override
  State<OnlineResultsPage> createState() => _OnlineResultsPageState();
}

class _OnlineResultsPageState extends State<OnlineResultsPage> {
  /// The chosen chip; null = "Tất cả". Kept here, not in the route, so Back
  /// from a pushed page finds the chip and its rows as they were.
  ResultChip? _chip;

  @override
  void didUpdateWidget(OnlineResultsPage old) {
    super.didUpdateWidget(old);
    // Another query or source starts on "Tất cả": a chip of the old answer
    // means nothing to the new one.
    if (old.query.trim() != widget.query.trim() ||
        old.installId != widget.installId) {
      _chip = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // A pasted link is decided first: this branch watches no search provider
    // (no search and no autocomplete run for it).
    if (isPastedLinkText(widget.query)) {
      return OnlineLinkPage(
        installId: widget.installId,
        link: widget.query,
        open: widget.open,
      );
    }
    final searchKey = (installId: widget.installId, query: widget.query.trim());
    final title = AppLocalizations.of(context)
        .onlineResultsTitle(widget.query.trim());
    return OnlineSourceGate(
      installId: widget.installId,
      builder: (context, source) => KDetailTitleHost(
        child: KPageFrame(
          // Watched here, below the gate, so no search starts while
          // the gate shows nothing. No heading in the content (no
          // results, offline): the header keeps the title instead
          // of showing it only after a scroll.
          header: Consumer(
            builder: (context, ref, _) {
              final unfiltered = ref.watch(
                onlineSourceSearchProvider(searchKey),
              );
              final view = ref.watch(
                searchProviderFor(searchKey, chipFilter(_chip, unfiltered)),
              );
              return PageHeader(
                title: title,
                titleInContent: showsChipHeading(_chip, unfiltered, view),
                shellActions: false,
                onBack: () => leaveOnlinePage(context),
              );
            },
          ),
          child: ResultsBody(
            searchKey: searchKey,
            sourceName: source,
            chip: _chip,
            onChip: (c) => setState(() => _chip = c),
          ),
        ),
      ),
    );
  }
}
