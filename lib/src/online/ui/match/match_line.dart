import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/match/match_states.dart';

/// The third line of a view-only source's song; null keeps the card's own.
String? matchLine(AppLocalizations l10n, RowMatch? match) {
  if (match == null) return null;
  return switch (match.phase) {
    MatchPhase.finding => l10n.onlineMatchFinding,
    MatchPhase.unsure => l10n.onlineMatchUnsure,
    MatchPhase.none => l10n.onlineMatchNone,
    MatchPhase.ok when match.fromLibrary => l10n.onlineMatchFromLibrary,
    MatchPhase.ok => switch (match.sourceName) {
      final name? => l10n.onlineMatchFrom(name),
      null => null,
    },
  };
}

/// [cover] with the ring of a running lookup over it (still with reduced
/// motion).
class MatchCover extends StatelessWidget {
  const MatchCover({
    super.key,
    required this.match,
    required this.radius,
    required this.cover,
  });

  final RowMatch? match;
  final BorderRadius radius;
  final Widget cover;

  @override
  Widget build(BuildContext context) {
    // A source that plays keeps the cover as it is.
    if (match == null) return cover;
    return Stack(
      children: [
        cover,
        if (match!.phase == MatchPhase.finding)
          Positioned.fill(
            child: Semantics(
              liveRegion: true,
              label: AppLocalizations.of(context).onlineMatchFinding,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black45,
                  borderRadius: radius,
                ),
                child: const Center(
                  child: KSpinner(size: KIconSize.md, color: Colors.white),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
