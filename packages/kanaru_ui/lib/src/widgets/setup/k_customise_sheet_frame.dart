import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';
import '../k_modal_button.dart';
import '../k_segmented.dart';
import 'k_locked_row.dart';

/// Max width of a segmented control in a [KCustomiseSheetFrame] on desktop.
const double _segmentedMaxWidth = 420;

/// Height of the per-row reset button.
const double _rowResetHeight = 32;

/// Content of a customise sheet (bottom or side, see `showKAdaptiveSheet`): a
/// [title] with a close button, a [preview] slot on the `surface` colour, an
/// optional [caption] (and a smaller [subline], straight under it as the
/// mockup draws it) under it, the option [children] (usually [KSegmentedRow]s)
/// and a "reset" button at the end, with an optional destructive remove
/// button ([onRemove]) at the far end of the same line.
///
/// Changes apply as they are made, so there is no confirm button. The reset
/// button is disabled while nothing differs from the default
/// ([resetEnabled] false) and does not ask first. The body scrolls when the
/// content (200 % text) is taller than the sheet.
class KCustomiseSheetFrame extends StatelessWidget {
  const KCustomiseSheetFrame({
    super.key,
    required this.title,
    required this.closeTooltip,
    required this.onClose,
    required this.children,
    this.preview,
    this.resetLabel,
    this.resetEnabled = false,
    this.onReset,
    this.caption,
    this.subline,
    this.removeTooltip,
    this.onRemove,
  }) : assert(
         (resetLabel == null) == (onReset == null),
         'resetLabel and onReset are set together',
       ),
       assert(
         (removeTooltip == null) == (onRemove == null),
         'removeTooltip and onRemove are set together',
       );

  final String title;

  /// Tooltip and spoken name of the ✕ button.
  final String closeTooltip;
  final VoidCallback onClose;

  /// Live preview of the option being changed; null leaves the box out (a
  /// plugin that cannot be read has nothing to show).
  final Widget? preview;

  /// Note under the preview (for example a behaviour of the chosen option).
  final String? caption;

  /// Small line under the [caption] (for example where the style comes from).
  final String? subline;
  final List<Widget> children;

  /// The "reset all" button at the end; null (with [onReset]) leaves it out.
  final String? resetLabel;
  final bool resetEnabled;
  final VoidCallback? onReset;

  /// A destructive icon button beside the reset button (remove the thing this
  /// sheet customises); [removeTooltip] is its tooltip and spoken name.
  final String? removeTooltip;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: KSpace.x6,
            end: KSpace.x2,
            top: desktop ? KSpace.x4 : KSpace.x1,
            bottom: KSpace.x1,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              KIconButton(
                icon: KIcons.close,
                tooltip: closeTooltip,
                padding: const EdgeInsets.all(KSpace.x2),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x6,
              KSpace.x1,
              KSpace.x6,
              KSpace.x6,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (preview != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: KRadius.lg,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KSpace.x3,
                        KSpace.x3,
                        KSpace.x3,
                        KSpace.x2,
                      ),
                      child: preview,
                    ),
                  ),
                if (caption != null) ...[
                  const KGap(KSpace.x2),
                  Text(
                    caption!,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (subline != null)
                  Text(
                    subline!,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ...children,
                if (resetLabel != null || onRemove != null) ...[
                  const KGap(KSpace.x3),
                  // Wraps at large text: the remove button drops under reset.
                  Wrap(
                    // A lone remove button sits at the far end, as with reset.
                    alignment: resetLabel == null
                        ? WrapAlignment.end
                        : WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: KSpace.x2,
                    children: [
                      if (resetLabel != null)
                        KModalButton(
                          label: resetLabel!,
                          emphasis: KModalEmphasis.secondary,
                          onPressed: resetEnabled ? onReset : null,
                        ),
                      if (onRemove != null)
                        KIconButton(
                          icon: KIcons.delete,
                          tooltip: removeTooltip!,
                          color: scheme.error,
                          onPressed: onRemove,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One option row of a customise sheet: its [title] over a [KSegmented] (48 dp
/// on touch shells, 40 on desktop, up to 420 wide). Tonal chosen segment, no
/// tick. A row that differs from its origin passes [resetLabel] and
/// [onReset]: a small text button at the end of the title line puts only this
/// row back. [description] is a visible line under the control.
class KSegmentedRow<T> extends StatelessWidget {
  const KSegmentedRow({
    super.key,
    required this.title,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.description,
    this.resetLabel,
    this.onReset,
    this.locked,
  }) : assert(
         (resetLabel == null) == (onReset == null),
         'resetLabel and onReset are set together',
       ),
       assert(
         locked == null || resetLabel == null,
         'a locked row cannot be reset',
       );

  final String title;
  final List<KSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final String? description;

  /// Text of the row's own reset button ("Back to default (Medium)"); null
  /// together with [onReset] hides it.
  final String? resetLabel;
  final VoidCallback? onReset;

  /// The row cannot be changed: it shows [KLockedValue] instead of the
  /// control (the title dimmed, a chip with a lock and the value, the reason
  /// as a visible line). [segments], [value] and [onChanged] are then unused.
  final KLockedValue? locked;

  @override
  Widget build(BuildContext context) {
    final lock = locked;
    if (lock != null) return KLockedRow(title: title, locked: lock);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x2 + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The button sits at the end of the title line; when title and
          // button do not fit side by side (narrow sheet, 200 % text) it
          // wraps under the title.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(title, style: Theme.of(context).textTheme.bodyLarge),
                if (onReset != null)
                  TextButton.icon(
                    onPressed: onReset,
                    icon: const Icon(KIcons.reset, size: KIconSize.xs),
                    label: Text(resetLabel!),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, _rowResetHeight),
                      padding: const EdgeInsets.symmetric(
                        horizontal: KSpace.x2,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
              ],
            ),
          ),
          const KGap(KSpace.x2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _segmentedMaxWidth),
            child: KSegmented<T>(
              segments: segments,
              value: value,
              onChanged: onChanged,
              semanticLabel: title,
              comfortable: true,
            ),
          ),
          if (description != null) ...[
            const KGap(KSpace.x2),
            Text(
              description!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
