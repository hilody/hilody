import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_segmented.dart';
import 'k_locked_row.dart';

/// Max width of a segmented control under its title, on desktop.
const double _segmentedMaxWidth = 420;

/// Least width of the title and of the control when they share a line.
const double _titleMin = 76;
const double _inlineMin = 240;

/// Line height of the title and of the note of a compact row.
const double _titleHeight = 1.3;

/// A block of compact [KSegmentedRow]s: measures its room once and hands every
/// row the same `inline`.
class KSegmentedRows extends StatelessWidget {
  const KSegmentedRows({super.key, required this.builder});

  final List<Widget> Function(bool inline) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: builder(
        KSegmentedRow.fitsInline(context, constraints.maxWidth),
      ),
    ),
  );
}

/// One option of a style: its [title] over a [KSegmented] (48 dp on touch
/// shells, 40 on desktop, up to 420 wide), [description] as a visible line
/// under the control.
///
/// With [inline] not null the row is a compact one of a tuning block: true
/// puts the title and the control on one line, false puts the control under
/// the title. A block gives all its rows the same value ([KSegmentedRows]), so
/// it never mixes the two.
class KSegmentedRow<T> extends StatelessWidget {
  const KSegmentedRow({
    super.key,
    required this.title,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.description,
    this.locked,
    this.inline,
  });

  final String title;
  final List<KSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final String? description;

  /// The row cannot be changed: it shows [KLockedRow] instead of the control.
  /// [segments], [value] and [onChanged] are then unused.
  final KLockedValue? locked;

  final bool? inline;

  /// Whether a block [width] wide has room for name and control on one line at
  /// the text scale in use.
  static bool fitsInline(BuildContext context, double width) =>
      width >= MediaQuery.textScalerOf(context).scale(322);

  @override
  Widget build(BuildContext context) {
    final lock = locked;
    if (lock != null) return KLockedRow(title: title, locked: lock);
    return inline == null ? _stacked(context) : _compact(context, inline!);
  }

  Widget _control({required bool compact}) => KSegmented<T>(
    segments: segments,
    value: value,
    onChanged: onChanged,
    semanticLabel: title,
    comfortable: true,
    compact: compact,
  );

  TextStyle? _noteStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

  Widget _stacked(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: KSpace.x2 + 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.bodyLarge),
        const KGap(KSpace.x2),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _segmentedMaxWidth),
          child: _control(compact: false),
        ),
        if (description != null) ...[
          const KGap(KSpace.x2),
          Text(description!, style: _noteStyle(context)),
        ],
      ],
    ),
  );

  Widget _compact(BuildContext context, bool oneLine) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final name = Text(
      title,
      maxLines: oneLine ? 2 : null,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(height: _titleHeight),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x1 / 2),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          // Desktop: a steady column of controls, whatever their labels.
          final wanted = desktop
              ? math.min(400.0, width * 0.6)
              : math.max(
                  _inlineMin,
                  KSegmented.compactWidthOf(context, segments),
                );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (oneLine)
                Row(
                  children: [
                    Expanded(child: name),
                    const KGap(KSpace.x2),
                    SizedBox(
                      width: math.max(
                        0,
                        math.min(wanted, width - _titleMin - KSpace.x2),
                      ),
                      child: _control(compact: true),
                    ),
                  ],
                )
              else ...[
                name,
                const KGap(KSpace.x1 / 2),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: desktop ? _segmentedMaxWidth : width,
                    ),
                    child: _control(compact: true),
                  ),
                ),
              ],
              if (description != null)
                Text(description!, style: _noteStyle(context)),
            ],
          );
        },
      ),
    );
  }
}
