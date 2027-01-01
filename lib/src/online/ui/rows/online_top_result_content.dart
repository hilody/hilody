import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../domain/contract/online_card.dart';
import '../../state/match/match_states.dart';
import '../match/match_line.dart';
import 'online_card_cover.dart';
import 'online_top_result_text.dart';

/// Cover, text and button group of the top result card. Mobile puts [buttons]
/// on their own row under the head (at least 48 dp tall); desktop at the end
/// of the head row. [labelled]: cover and text read as one node [label] (the
/// buttons keep their own semantics); otherwise the card's own wrapper
/// labels it.
class OnlineTopResultContent extends StatelessWidget {
  const OnlineTopResultContent({
    super.key,
    required this.installId,
    required this.card,
    required this.lines,
    required this.buttons,
    required this.mobile,
    required this.labelled,
    required this.label,
    this.match,
  });

  final String installId;
  final OnlineCard card;
  final List<String> lines;
  final Widget? buttons;
  final bool mobile;
  final bool labelled;
  final String label;
  final RowMatch? match;

  static const double _cover = 72;

  /// The button row on mobile never shrinks under a touch target.
  static const double _buttonRow = 48;

  @override
  Widget build(BuildContext context) {
    final info = Semantics(
      label: labelled ? label : null,
      excludeSemantics: labelled,
      child: Row(
        spacing: KSpace.x4,
        children: [
          MatchCover(
            match: match,
            radius: KMediaCard.coverRadius,
            cover: OnlineCardCover(
              installId: installId,
              card: card,
              dimension: _cover,
              radius: KMediaCard.coverRadius,
            ),
          ),
          Expanded(child: OnlineTopResultText(card.title, lines)),
        ],
      ),
    );
    final group = buttons;
    if (group == null) return info;
    if (!mobile) {
      return Row(
        spacing: KSpace.x4,
        children: [
          Expanded(child: info),
          group,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        info,
        const SizedBox(height: KSpace.x4),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _buttonRow),
          child: Align(alignment: AlignmentDirectional.centerEnd, child: group),
        ),
      ],
    );
  }
}
