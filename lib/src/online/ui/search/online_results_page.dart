import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'online_leave.dart';

/// Results of one search. Only the frame so far: header with Back; the body
/// is built with the results phase.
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
    return Column(
      children: [
        PageHeader(
          title: query,
          onBack: () => leaveOnlinePage(context),
          shellActions: false,
        ),
      ],
    );
  }
}
