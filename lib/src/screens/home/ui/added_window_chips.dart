import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/history/history_span.dart';
import '../../../library/domain/home/home_windows.dart';
import '../../../library/state/home/home_added_range_providers.dart';
import '../../../library/state/home/home_shelf_providers.dart';
import '../../../library/ui/most_played/range_dialog/history_range_dialog.dart';
import '../../../library/ui/most_played/range_dialog/history_range_source.dart';

/// The range dialog of Phát nhiều nhất, fed with the days songs were added to
/// the library: its first and last day, a dot per day with an addition.
final homeAddedRangeSource = HistoryRangeSource(
  bounds: homeAddedBoundsProvider,
  days: (window) => homeAddedDaysProvider(window),
  dotLabel: (l10n) => l10n.homeAddedDayMark,
);

/// The chips of Mới thêm: 1, 3, 7 and 30 days, all, and "Tuỳ chọn…" (the
/// range dialog; while a range is chosen the chip shows its dates). One
/// dense row at the start edge that scrolls sideways when it does not fit.
///
/// The widget only says what was picked ([onPicked]); the caller keeps it
/// (the session choice) and reads the songs. A cancelled dialog picks
/// nothing. The chosen chip is brought into view when the choice changes.
class AddedWindowChips extends ConsumerStatefulWidget {
  const AddedWindowChips({
    super.key,
    required this.selected,
    required this.onPicked,
  });

  final HomeAddedChoice selected;
  final ValueChanged<HomeAddedChoice> onPicked;

  @override
  ConsumerState<AddedWindowChips> createState() => _AddedWindowChipsState();
}

class _AddedWindowChipsState extends ConsumerState<AddedWindowChips> {
  final _selectedKey = GlobalKey();
  HomeAddedChoice? _shown;

  Future<void> _pickCustom() async {
    final current = widget.selected;
    final range = current is HomeAddedRange
        ? current
        : ref.read(addedWindowChoiceProvider).lastRange;
    final picked = await showHistoryRangeDialog(
      context,
      initial: range == null
          ? null
          : (start: range.start, end: range.endInclusive),
      source: homeAddedRangeSource,
    );
    if (picked == null || !mounted) return;
    widget.onPicked(HomeAddedRange(picked.start, picked.end));
  }

  /// Brings the chosen chip on screen when the choice changed (also on the
  /// first frame: the row may open on a range chip, off to the right).
  void _revealSelected(HomeAddedChoice choice) {
    if (_shown == choice) return;
    _shown = choice;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedKey.currentContext;
      if (!mounted || chip == null) return;
      // Only the chip row scrolls: `Scrollable.ensureVisible` would also
      // scroll every page the row sits in.
      final row = Scrollable.maybeOf(chip)?.position;
      final box = chip.findRenderObject();
      if (row == null || box == null) return;
      final instant = MediaQuery.disableAnimationsOf(context);
      unawaited(
        row.ensureVisible(
          box,
          alignment: 0.5,
          duration: instant ? Duration.zero : KMotion.normal,
          curve: KMotion.emphasized,
        ),
      );
    });
  }

  String _label(AppLocalizations l10n, HomeAddedWindow w) =>
      w.days == null ? l10n.homeWindowAll : l10n.homeWindowDays(w.days!);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final choice = widget.selected;
    // No song in the library (only online listening): no day to pick. Unknown
    // yet counts as some.
    final noLibrary = ref.watch(
      homeAddedBoundsProvider.select((b) => b.hasValue && b.value == null),
    );
    _revealSelected(choice);
    final custom = choice is HomeAddedRange;
    return Semantics(
      container: true,
      label: l10n.homeWindowGroup,
      child: KChipLine(
        alignStart: true,
        children: [
          for (final w in HomeAddedWindow.values)
            KChip(
              key: choice == HomeAddedPreset(w) ? _selectedKey : null,
              dense: true,
              label: Text(_label(l10n, w)),
              selected: choice == HomeAddedPreset(w),
              onTap: () => widget.onPicked(HomeAddedPreset(w)),
            ),
          KChip(
            key: custom ? _selectedKey : null,
            dense: true,
            label: Text(
              choice is HomeAddedRange
                  ? historySpanText(choice.start, choice.endInclusive)
                  : l10n.homeWindowCustom,
            ),
            selected: custom,
            enabled: !noLibrary,
            onTap: () => unawaited(_pickCustom()),
          ),
        ],
      ),
    );
  }
}
