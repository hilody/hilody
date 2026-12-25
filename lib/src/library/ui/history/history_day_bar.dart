import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/history/history_models.dart';
import '../browse/day_header_bar.dart';
import 'history_day_menu.dart';
import 'history_labels.dart';

/// The bar that starts a day: its name (Today, Yesterday, a weekday or
/// `dd/MM`) over `dd/MM/yyyy · plays · songs · time listened`, and the day's
/// ⋮ at the end. The pinned bar and the header line of every later day are
/// this widget at the same [height] (`HistoryLineMetrics.dayBar`), so the
/// swap between them is invisible.
///
/// Drawn by [DayHeaderBar]; its ⋮ opens the day's menu.
class HistoryDayBar extends StatelessWidget {
  const HistoryDayBar({
    super.key,
    required this.day,
    required this.today,
    required this.height,
  });

  final HistoryDay day;

  /// The local day the screen is on, for the name of the day.
  final DateTime today;
  final double height;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = historyDayLabel(l10n, day.start, today);
    return DayHeaderBar(
      label: label,
      stats: historyDayStats(l10n, day),
      height: height,
      menuTooltip: l10n.historyDayMenuLabel(label),
      onMenu: ({required viaKeyboard}) => unawaited(
        openHistoryDayMenu(context, day, today, viaKeyboard: viaKeyboard),
      ),
    );
  }
}
