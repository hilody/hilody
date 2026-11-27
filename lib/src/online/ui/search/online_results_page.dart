import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import 'online_leave.dart';
import 'online_source_gate.dart';
import 'results_body.dart';

/// Results of one search: no input, `[←]` and a header title that shows
/// once "Kết quả cho “…”" has scrolled out of sight. [query] is the text as
/// typed.
class OnlineResultsPage extends StatelessWidget {
  const OnlineResultsPage({
    super.key,
    required this.installId,
    required this.query,
  });

  final String installId;
  final String query;

  @override
  Widget build(BuildContext context) {
    final title = AppLocalizations.of(context).onlineResultsTitle(query.trim());
    return OnlineSourceGate(
      installId: installId,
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
                  child: PageHeader(
                    title: title,
                    titleInContent: true,
                    shellActions: false,
                    onBack: () => leaveOnlinePage(context),
                  ),
                ),
                Expanded(
                  child: KScrollInkSurface(
                    child: ResultsBody(
                      searchKey: (installId: installId, query: query.trim()),
                      sourceName: source,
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
