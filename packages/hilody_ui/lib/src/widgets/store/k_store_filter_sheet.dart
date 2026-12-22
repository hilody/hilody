import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import '../anchored_panel_layout.dart' show KAnchorAlign;
import '../k_anchored_panel.dart' show kAnchorRectOf, showKAnchoredPanel;
import '../k_chip.dart';
import '../k_gap.dart';
import '../k_modal_title.dart';
import '../k_sheet.dart';
import '../picker_footer.dart';
import '../picker_frame.dart';

const double _panelWidth = 360;

/// One selectable chip in a [KStoreFilterGroup].
class KStoreFilterChip {
  const KStoreFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.tooltip,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? tooltip;
}

/// A named group of multi-select filter chips inside [KStoreFilterBody].
/// Groups with no chips are omitted.
class KStoreFilterGroup {
  const KStoreFilterGroup({required this.title, required this.chips});

  final String title;
  final List<KStoreFilterChip> chips;
}

/// Opens the store filter modal: a bottom sheet on mobile, a 360 dp anchored
/// panel under [anchor] on desktop (right edges aligned, flipped above when
/// there is no room). Esc and a tap outside close it, the same as Done.
Future<void> showKStoreFilter(
  BuildContext context,
  GlobalKey anchor, {
  required Widget Function(BuildContext context, bool raised) builder,
}) {
  final rect = kAnchorRectOf(anchor);
  if (FormFactor.of(context) == FormFactor.mobile || rect == null) {
    return showKSheet<void>(context, builder: (ctx) => builder(ctx, false));
  }
  return showKAnchoredPanel<void>(
    context,
    anchor: rect,
    align: KAnchorAlign.end,
    builder: (ctx) => SizedBox(width: _panelWidth, child: builder(ctx, true)),
  );
}

/// Body of the store filter sheet / desktop panel: title, scrollable chip
/// groups, and footer ("Hiện N …" · Đặt lại · Xong).
class KStoreFilterBody extends StatelessWidget {
  const KStoreFilterBody({
    super.key,
    required this.raised,
    required this.title,
    required this.groups,
    required this.showingLabel,
    required this.resetLabel,
    required this.doneLabel,
    required this.onReset,
  });

  /// True on the raised desktop panel so unselected chips stand out from it.
  final bool raised;
  final String title;
  final List<KStoreFilterGroup> groups;
  final String showingLabel;
  final String resetLabel;
  final String doneLabel;

  /// Null disables the Reset button (when the filter is already at its default).
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x6,
            KSpace.x4,
            KSpace.x6,
            KSpace.x2,
          ),
          child: kModalTitleRow(
            context,
            Text(title, style: pickerTitleStyle(text, compact: raised)),
            compact: raised,
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x6,
              vertical: KSpace.x2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final group in groups)
                  if (group.chips.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: KSpace.x2),
                      child: Semantics(
                        header: true,
                        child: Text(group.title, style: text.titleSmall),
                      ),
                    ),
                    Wrap(
                      spacing: KSpace.x2,
                      runSpacing: KSpace.x2,
                      children: [
                        for (final chip in group.chips) _buildChip(chip),
                      ],
                    ),
                    const KGap(KSpace.x4),
                  ],
              ],
            ),
          ),
        ),
        PickerFooter(
          note: Text(showingLabel),
          buttons: [
            TextButton(onPressed: onReset, child: Text(resetLabel)),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(doneLabel),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildChip(KStoreFilterChip chip) {
    final widget = KChip(
      label: Text(chip.label),
      selected: chip.selected,
      onRaised: raised,
      onTap: chip.onTap,
    );
    return chip.tooltip == null
        ? widget
        : Tooltip(message: chip.tooltip!, child: widget);
  }
}
