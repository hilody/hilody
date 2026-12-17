import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import '../k_row_edges.dart';
import 'k_folder_picker_source.dart';

/// Spinner with an optional sentence, announced as a live-region status.
///
/// Use [KFolderPickerLoading.spinner] when the loading view draws only the
/// 24 dp spinner without visible caption text.
class KFolderPickerLoading extends StatelessWidget {
  const KFolderPickerLoading({super.key, required String this.message})
    : semanticLabel = message;

  const KFolderPickerLoading.spinner({super.key, required this.semanticLabel})
    : message = null;

  final String? message;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final caption = message;
    return Semantics(
      liveRegion: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: KSpace.x3,
            children: [
              SizedBox(
                width: KSpace.x6,
                height: KSpace.x6,
                // Reduced motion: a still arc instead of a spinning one.
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  value: MediaQuery.disableAnimationsOf(context) ? 0.25 : null,
                ),
              ),
              if (caption != null)
                Text(
                  caption,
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

/// Sentence in place of the rows of a level without sub-folders, left-aligned
/// with the text column of the rows.
class KFolderPickerEmpty extends StatelessWidget {
  const KFolderPickerEmpty({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final edges = KRowEdgesScope.maybeOf(context);
    // Same offset as a row's text: side gap, row padding, icon box and gap.
    final start = edges.sideGap + edges.axisInset + KSpace.x8 + KSpace.x3;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        start,
        KSpace.x4,
        edges.sideGap + edges.axisInset,
        KSpace.x4,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          message,
          style: Theme.of(context).textTheme.bodyMedium!
              .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
