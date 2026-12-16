import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';
import '../k_segmented.dart';
import 'k_locked_row.dart';

/// Max width of a segmented control in a [KCustomiseSheetFrame] on desktop.
const double _segmentedMaxWidth = 420;

/// Content of a customise sheet (bottom or side, see `showKAdaptiveSheet`): a
/// [title] with a close button, a [preview] slot on the `surface` colour, an
/// optional [caption] (and a smaller [subline], straight under it as the
/// mockup draws it) under it and the option [children] (usually
/// [KSegmentedRow]s), with an optional destructive remove button
/// ([onRemove]) alone at the end.
///
/// Changes apply as they are made, so there is no confirm button. Reset is one
/// icon in the header, left of ✕ ([resetTooltip], [onReset]): dimmed while
/// [onReset] is null (nothing differs from the origin); it does not ask
/// first. The body scrolls when the content (200 % text) is taller than the
/// sheet.
class KCustomiseSheetFrame extends StatelessWidget {
  const KCustomiseSheetFrame({
    super.key,
    required this.title,
    required this.closeTooltip,
    required this.onClose,
    required this.children,
    this.preview,
    this.resetTooltip,
    this.onReset,
    this.caption,
    this.subline,
    this.removeTooltip,
    this.onRemove,
  }) : assert(
         onReset == null || resetTooltip != null,
         'onReset needs a resetTooltip',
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

  /// Tooltip and spoken name of the ↺ header button; null leaves the button
  /// out.
  final String? resetTooltip;

  /// Resets the whole thing; null while it is at its origin (the icon dims).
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
              if (resetTooltip != null)
                KIconButton(
                  icon: KIcons.reset,
                  tooltip: resetTooltip!,
                  padding: const EdgeInsets.all(KSpace.x2),
                  onPressed: onReset,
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
                if (onRemove != null) ...[
                  const KGap(KSpace.x3),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: KIconButton(
                      icon: KIcons.delete,
                      tooltip: removeTooltip!,
                      color: scheme.error,
                      onPressed: onRemove,
                    ),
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
/// tick, no per-row reset (the sheet header has the one reset).
/// [description] is a visible line under the control.
class KSegmentedRow<T> extends StatelessWidget {
  const KSegmentedRow({
    super.key,
    required this.title,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.description,
    this.locked,
  });

  final String title;
  final List<KSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final String? description;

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
          Text(title, style: Theme.of(context).textTheme.bodyLarge),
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
