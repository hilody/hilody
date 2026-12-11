import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';
import '../k_row_edges.dart';
import 'k_folder_header.dart';
import 'k_folder_picker_source.dart';

IconData _iconOf(KFolderKind kind) => switch (kind) {
  KFolderKind.folder => KIcons.folders,
  KFolderKind.internal => KIcons.phone,
  KFolderKind.sdCard || KFolderKind.usb => KIcons.sdCard,
  KFolderKind.cloud => KIcons.cloud,
};

/// A navigation row of the folder picker: icon, name, detail, chevron. Not a
/// choice: no selected tint, no tick, no bold. A blocked entry is dimmed and
/// neither focusable nor tappable. [flash] (1 = full) tints the row the user
/// just came up from.
class KFolderPickerRow extends StatefulWidget {
  const KFolderPickerRow({
    super.key,
    required this.entry,
    required this.onTap,
    this.flash,
  });

  final KFolderEntry entry;
  final VoidCallback onTap;
  final Animation<double>? flash;

  @override
  State<KFolderPickerRow> createState() => _KFolderPickerRowState();
}

class _KFolderPickerRowState extends State<KFolderPickerRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final blocked = entry.blocked;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final edges = KRowEdgesScope.maybeOf(context);
    final radius = edges.corners(KRadius.sm);
    // Mobile sheet rows are 56 dp, dialog rows 48.
    final minHeight = kHostIsSheet(context) ? 56.0 : KLayout.minTarget;
    final second = blocked ?? entry.detail;

    final content = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        edges.axisInset,
        KSpace.x2,
        edges.axisInset,
        KSpace.x2,
      ),
      child: Row(
        children: [
          SizedBox(
            width: KSpace.x8,
            child: Center(
              child: Icon(
                blocked != null ? KIcons.folderOff : _iconOf(entry.kind),
                size: KIconSize.md,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: KSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyLarge!.copyWith(color: scheme.onSurface),
                ),
                if (second != null)
                  Text(
                    second,
                    style: text.bodySmall!.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (blocked == null) ...[
            const SizedBox(width: KSpace.x2),
            Icon(
              KIcons.chevronRight,
              size: KIconSize.sm,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    final sized = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Align(alignment: AlignmentDirectional.centerStart, child: content),
    );
    final flash = widget.flash;
    Widget tinted(double strength) => Material(
      color: scheme.secondaryContainer.withValues(alpha: strength),
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: blocked == null ? widget.onTap : null,
        canRequestFocus: blocked == null,
        onFocusChange: (v) => setState(() => _focused = v),
        hoverColor: scheme.onSurface.withValues(alpha: 0.08),
        highlightColor: scheme.onSurface.withValues(alpha: 0.10),
        splashColor: scheme.onSurface.withValues(alpha: 0.10),
        focusColor: const Color(0x00000000),
        child: sized,
      ),
    );
    Widget row = flash == null
        ? tinted(0)
        : AnimatedBuilder(
            animation: flash,
            builder: (_, _) => tinted(flash.value),
          );
    row = KFocusRing(focused: _focused, radius: radius, child: row);
    row = Padding(
      padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
      child: row,
    );
    if (blocked != null) row = Opacity(opacity: 0.38, child: row);
    return Semantics(
      button: true,
      enabled: blocked == null,
      label: second == null ? entry.name : '${entry.name}, $second',
      onTap: blocked == null ? widget.onTap : null,
      child: ExcludeSemantics(child: row),
    );
  }
}

/// Spinner with a sentence, announced as a status.
class KFolderPickerLoading extends StatelessWidget {
  const KFolderPickerLoading({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      label: message,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.x3,
            children: [
              const SizedBox(
                width: KSpace.x6,
                height: KSpace.x6,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Failed load: error icon, title, sentence and a retry button (an alert).
class KFolderPickerFailed extends StatelessWidget {
  const KFolderPickerFailed({
    super.key,
    required this.texts,
    required this.onRetry,
  });

  final KFolderPickerTexts texts;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final detail = texts.failedDetail;
    return Padding(
      padding: const EdgeInsets.all(KSpace.x6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: KSpace.x3,
        children: [
          Semantics(
            liveRegion: true,
            container: true,
            label: detail == null ? texts.failed : '${texts.failed}. $detail',
            child: ExcludeSemantics(
              child: Column(
                spacing: KSpace.x3,
                children: [
                  Icon(
                    KIcons.errorCircle,
                    size: KIconSize.hero,
                    color: scheme.error,
                  ),
                  Text(
                    texts.failed,
                    textAlign: TextAlign.center,
                    style: text.titleMedium,
                  ),
                  if (detail != null)
                    Text(
                      detail,
                      textAlign: TextAlign.center,
                      style: text.bodyMedium!.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          FilledButton.tonal(onPressed: onRetry, child: Text(texts.retry)),
        ],
      ),
    );
  }
}

/// Sentence in place of the rows of a level without sub-folders.
class KFolderPickerEmpty extends StatelessWidget {
  const KFolderPickerEmpty({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(KSpace.x6),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium!
          .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
