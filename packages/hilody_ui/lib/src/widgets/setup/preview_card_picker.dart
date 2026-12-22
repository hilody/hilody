import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../anchored_panel_layout.dart';
import '../k_modal_title.dart';
import '../picker_frame.dart';
import 'preview_card.dart';

/// Width of the desktop panel of [showPreviewCardPicker].
const double kPreviewCardPickerWidth = 344;

/// Picks one value by how it looks: a titled grid of preview cards
/// ([KPreviewCardGroup], plain cards: one per row). Mobile: a bottom
/// sheet; desktop: a [kPreviewCardPickerWidth] wide panel under [anchor] (a
/// centred dialog when the anchor is not laid out).
///
/// A tap, Enter or Space on a card resolves to its value and closes, also on the
/// card already chosen. Esc, Back or a tap outside resolve to null. The arrow
/// keys only move focus. [caption] is a visible line under [title]. The options
/// are plain choices: every one is built with `customisable: false`.
Future<T?> showPreviewCardPicker<T>({
  required BuildContext context,
  required String title,
  required List<KPreviewOption<T>> options,
  required T selected,
  GlobalKey? anchor,
  String? caption,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
}) {
  assert(
    options.every((o) => !o.customisable),
    'picker cards are plain choices: pass customisable: false',
  );
  return showPickerFrame<T>(
    context,
    anchor: anchor,
    anchorAlign: anchorAlign,
    panelConstraints: BoxConstraints.tightFor(width: kPreviewCardPickerWidth),
    body: (context, {bool compact = false}) => _PreviewCardPickerBody<T>(
      compact: compact,
      title: title,
      caption: caption,
      options: options,
      selected: selected,
    ),
  );
}

class _PreviewCardPickerBody<T> extends StatelessWidget {
  const _PreviewCardPickerBody({
    required this.title,
    required this.caption,
    required this.options,
    required this.selected,
    required this.compact,
  });

  final bool compact;
  final String title;
  final String? caption;
  final List<KPreviewOption<T>> options;
  final T selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // Leave 8 dp above the caption on both surfaces.
            padding: compact
                ? EdgeInsets.fromLTRB(
                    KSpace.x4,
                    KSpace.x3,
                    KSpace.x4,
                    caption == null ? KSpace.x1 : KSpace.x2,
                  )
                : const EdgeInsets.fromLTRB(
                    KSpace.x6,
                    KSpace.x4,
                    KSpace.x6,
                    KSpace.x2,
                  ),
            child: kModalTitleRow(
              context,
              Text(
                title,
                style: pickerTitleStyle(theme.textTheme, compact: compact),
              ),
              compact: compact,
            ),
          ),
          if (caption != null)
            Padding(
              // The grid provides 8 dp on the sheet and 4 dp in a panel.
              padding: compact
                  ? const EdgeInsets.fromLTRB(
                      KSpace.x4,
                      0,
                      KSpace.x4,
                      KSpace.x1,
                    )
                  : const EdgeInsets.symmetric(horizontal: KSpace.x6),
              child: Text(caption!, style: pickerCaptionStyle(theme)),
            ),
          // Grid padding as drawn: 8 / 16 / 12 on the sheet, 4 / 12 / 12 in
          // the desktop panel.
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(
                    KSpace.x3,
                    KSpace.x1,
                    KSpace.x3,
                    KSpace.x3,
                  )
                : const EdgeInsets.fromLTRB(
                    KSpace.x4,
                    KSpace.x2,
                    KSpace.x4,
                    KSpace.x3,
                  ),
            child: KPreviewCardGroup<T>(
              options: options,
              selected: selected,
              chooseOnArrows: false,
              compact: compact,
              onChanged: (value) => Navigator.of(context).pop(value),
            ),
          ),
        ],
      ),
    );
  }
}
