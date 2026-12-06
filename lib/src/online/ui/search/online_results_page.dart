import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/link/link_text.dart';
import '../../state/search/online_search_controller.dart';
import '../states/first_page_states.dart';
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
  });

  final String installId;
  final String query;

  @override
  State<OnlineResultsPage> createState() => _OnlineResultsPageState();
}

class _OnlineResultsPageState extends State<OnlineResultsPage> {
  /// The chosen filter input; null = "Tất cả". Kept here, not in the route,
  /// so Back from a pushed page finds the chip and its rows as they were.
  String? _chip;

  @override
  void didUpdateWidget(OnlineResultsPage old) {
    super.didUpdateWidget(old);
    // Another query or source starts on "Tất cả": a chip input of the old
    // answer means nothing to the new one.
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
      return OnlineLinkPage(installId: widget.installId, link: widget.query);
    }
    final searchKey = (installId: widget.installId, query: widget.query.trim());
    final title = AppLocalizations.of(context)
        .onlineResultsTitle(widget.query.trim());
    return OnlineSourceGate(
      installId: widget.installId,
      builder: (context, source) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            // Same readable width as the input page and KPage.
            maxWidth: FormFactor.of(context) == FormFactor.desktop
                ? KLayout.readable
                : double.infinity,
          ),
          child: KDetailTitleHost(
            child: Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: libraryGutter(context),
                  ),
                  // Watched here, below the gate, so no search starts while
                  // the gate shows nothing. No heading in the content (no
                  // results, offline): the header keeps the title instead
                  // of showing it only after a scroll.
                  child: Consumer(
                    builder: (context, ref, _) => PageHeader(
                      title: title,
                      titleInContent: ref.watch(
                        searchProviderFor(searchKey, _chip).select(
                          (v) =>
                              showsResultsHeading(v, chipChosen: _chip != null),
                        ),
                      ),
                      shellActions: false,
                      onBack: () => leaveOnlinePage(context),
                    ),
                  ),
                ),
                Expanded(
                  child: KScrollInkSurface(
                    child: ResultsBody(
                      searchKey: searchKey,
                      sourceName: source,
                      chip: _chip,
                      onChip: (c) => setState(() => _chip = c),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
