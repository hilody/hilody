import 'package:material_ui/material_ui.dart';

import '../picker_footer.dart';
import 'k_folder_picker_toast_host.dart';
import 'k_folder_picker_loader.dart';
import 'k_folder_picker_reveal.dart';
import 'k_folder_picker_rows.dart';
import 'k_folder_picker_states.dart';
import 'k_folder_picker_source.dart';

/// The slivers of the list area: the caller's [notice] in place of the rows,
/// the failed state, or the rows of [level] followed by [listEnd] (dimmed and
/// inert while the next level loads).
List<Widget> kFolderPickerSlivers({
  required KFolderPickerTexts texts,
  required KFolderPickerLoader loader,
  required KFolderPickerReveal reveal,
  required KFolderLevel? level,
  required Widget? notice,
  required Widget? listEnd,
  required ValueChanged<String?> onOpen,
}) {
  if (notice != null) {
    return [SliverFillRemaining(hasScrollBody: false, child: notice)];
  }
  if (loader.failed) {
    return [
      SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: KFolderPickerFailed(
            texts: texts,
            onRetry: () => loader.load(loader.target),
          ),
        ),
      ),
    ];
  }
  if (level == null) return const [];
  final entries = level.entries;
  final rows = entries.isEmpty
      ? SliverToBoxAdapter(child: KFolderPickerEmpty(message: texts.empty))
      : SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, i) {
            final entry = entries[i];
            final flashKey = reveal.keyFor(entry.id);
            return KFolderPickerRow(
              key: flashKey ?? ValueKey(entry.id),
              entry: entry,
              flash: flashKey == null ? null : reveal.strength,
              onTap: () => onOpen(entry.id),
            );
          },
        );
  final slivers = [
    rows,
    if (listEnd != null) SliverToBoxAdapter(child: listEnd),
  ];
  if (!loader.loading) return slivers;
  return [
    for (final sliver in slivers)
      SliverOpacity(opacity: 0.5, sliver: SliverIgnorePointer(sliver: sliver)),
  ];
}

/// Footer of the picker: [dismiss] and the primary button ([onPrimary] null =
/// off), [note] beside them.
class KFolderPickerFooter extends StatelessWidget {
  const KFolderPickerFooter({
    super.key,
    required this.dismiss,
    required this.primaryLabel,
    required this.onPrimary,
    required this.onDismiss,
    this.note,
  });

  final String dismiss;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final VoidCallback onDismiss;
  final Widget? note;

  @override
  Widget build(BuildContext context) => KFolderPickerFooterReport(
    child: PickerFooter(
      primaryFirstWhenStacked: true,
      note: note,
      buttons: [
        TextButton(onPressed: onDismiss, child: Text(dismiss)),
        FilledButton(onPressed: onPrimary, child: Text(primaryLabel)),
      ],
    ),
  );
}
