import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../state/history/history_providers.dart';

/// Epoch-ms window `[start, end)` of the days the calendar shows.
typedef RangeWindow = ({int start, int end});

/// Where the range dialog gets what it shows: the first and last day that can
/// be picked ([bounds]; null = nothing to pick, the dialog stays closed), the
/// days to mark in a window ([days]), and the words a screen reader hears for
/// a marked day ([dotLabel]). The dialog is the same for every source; Most
/// played gives it plays, Home gives it the days songs were added.
class HistoryRangeSource {
  const HistoryRangeSource({
    required this.bounds,
    required this.days,
    required this.dotLabel,
  });

  /// First and last epoch ms that count, or null with none.
  final FutureProvider<({int first, int last})?> bounds;

  /// Local days of a window that carry a mark.
  final FutureProvider<Set<DateTime>> Function(RangeWindow window) days;

  /// Screen-reader text of a marked day.
  final String Function(AppLocalizations l10n) dotLabel;
}

/// Days with counted plays (the Most played page). The default of the dialog.
final playsRangeSource = HistoryRangeSource(
  bounds: historyBoundsProvider,
  days: (window) => playDaysProvider(window),
  dotLabel: (l10n) => l10n.historyRangeDayHasListens,
);
