import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import '../k_row_edges.dart';
import '../picker_frame.dart';
import 'k_breadcrumb.dart';
import 'k_folder_header.dart';
import 'k_folder_picker_source.dart';

/// Title and the visible caption under it (a picker has no info icon).
class KFolderPickerTitle extends StatelessWidget {
  const KFolderPickerTitle({super.key, required this.texts});

  final KFolderPickerTexts texts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sheet = kHostIsSheet(context);
    final title = texts.title;
    final caption = texts.caption;
    if (title == null && caption == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x2,
        KSpace.x6,
        KSpace.x2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Semantics(
              header: true,
              child: Text(
                title,
                style: sheet
                    ? pickerTitleStyle(theme.textTheme, compact: false)
                    : theme.textTheme.titleLarge!.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
              ),
            ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.only(top: KSpace.x1),
              child: Text(caption, style: pickerCaptionStyle(theme)),
            ),
        ],
      ),
    );
  }
}

/// The header of the open level: the two-line [KFolderHeader] on narrow
/// windows, a [KBreadcrumb] of the trail from the desktop width up. Both
/// announce the new title when the level changes and take [focusNode].
class KFolderPickerHead extends StatelessWidget {
  const KFolderPickerHead({
    super.key,
    required this.level,
    required this.texts,
    required this.focusNode,
    required this.onOpen,
  });

  final KFolderLevel level;
  final KFolderPickerTexts texts;
  final FocusNode focusNode;

  /// Opens the level with this id (null = top).
  final ValueChanged<String?> onOpen;

  String get _label =>
      texts.levelLabel?.call(level) ??
      [level.title, ...level.trail.map((c) => c.label)].join(', ');

  @override
  Widget build(BuildContext context) {
    final parent = level.parentId;
    final wide = FormFactor.of(context) == FormFactor.desktop;
    if (!wide) {
      return KFolderHeader(
        title: level.title,
        parentPath: level.parentPath,
        kind: level.kind,
        place: KFolderHeaderPlace.picker,
        onUp: parent == null ? null : () => onOpen(parent),
        semanticLabel: _label,
        upHint: texts.upHint,
        focusNode: focusNode,
      );
    }
    final segments = [
      for (final crumb in level.trail)
        KBreadcrumbSegment(label: crumb.label, onTap: () => onOpen(crumb.id)),
      KBreadcrumbSegment(label: level.title),
    ];
    return Semantics(
      container: true,
      liveRegion: true,
      label: _label,
      child: Focus(
        focusNode: focusNode,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: KBreadcrumb(
              segments: segments,
              // "…" goes to the nearest hidden ancestor; the rest is one
              // click on the visible crumbs.
              onShowHidden: (hidden) => hidden.last.onTap?.call(),
              hiddenTooltip: texts.upHint,
            ),
          ),
        ),
      ),
    );
  }
}
