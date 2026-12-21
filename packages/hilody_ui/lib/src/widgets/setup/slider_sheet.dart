import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
import '../../tokens/k_space.dart';
import '../anchored_panel_layout.dart';
import '../k_gap.dart';
import '../k_modal_title.dart';
import '../k_slider.dart';
import '../picker_frame.dart';

/// One slider of [showSliderSheet], over a fixed list of [stops].
///
/// The thumb snaps to the stops by index, so the stops may be unevenly spaced
/// (1 MB, 1.5 MB, 2 MB, ...). [value] must be one of [stops]. [liveLabel]
/// names a stop ("45 s", "Off") and is shown bold above the slider while
/// dragging; [minLabel] and [maxLabel] sit under its two ends. [onCommitted]
/// runs once when the user lets go (or after a keyboard step), never while
/// dragging.
class KStopSliderSpec<T> implements KSliderSpec {
  KStopSliderSpec({
    required this.stops,
    required this.value,
    required this.liveLabel,
    required this.minLabel,
    required this.maxLabel,
    required this.onCommitted,
  }) : assert(stops.length >= 2, 'a slider needs at least two stops'),
       assert(stops.contains(value), 'value must be one of the stops');

  final List<T> stops;
  final T value;
  final String Function(T stop) liveLabel;
  final String minLabel;
  final String maxLabel;
  final ValueChanged<T> onCommitted;

  @override
  Widget build({bool autofocus = false}) =>
      _StopSlider<T>(spec: this, autofocus: autofocus);
}

/// Type-erased view of a [KStopSliderSpec], so one sheet can hold sliders of
/// different value types (seconds and percent).
abstract interface class KSliderSpec {
  /// [autofocus] puts keyboard focus on the slider as soon as it shows.
  Widget build({bool autofocus = false});
}

/// Sheet (mobile) or anchored panel (desktop, under [anchor]; a centred
/// dialog without one) with a [title], an optional [caption] and one or two
/// stop sliders. There is no button: letting go of a slider saves.
/// Completes when the sheet closes.
Future<void> showSliderSheet(
  BuildContext context, {
  required Widget title,
  Widget? caption,
  required List<KSliderSpec> sliders,
  GlobalKey? anchor,
  KAnchorAlign anchorAlign = KAnchorAlign.start,
}) {
  assert(
    sliders.isNotEmpty && sliders.length <= 2,
    'a slider sheet holds one or two sliders',
  );
  return showPickerFrame<void>(
    context,
    anchor: anchor,
    anchorAlign: anchorAlign,
    insetRows: false,
    dialogMaxWidth: KLayout.dialog,
    panelConstraints: const BoxConstraints(maxWidth: KLayout.dialog),
    body: (_, {bool compact = false}) => _SliderSheetBody(
      compact: compact,
      title: title,
      caption: caption,
      sliders: sliders,
    ),
  );
}

class _SliderSheetBody extends StatelessWidget {
  final bool compact;
  const _SliderSheetBody({
    required this.compact,
    required this.title,
    required this.caption,
    required this.sliders,
  });

  final Widget title;
  final Widget? caption;
  final List<KSliderSpec> sliders;

  // The modal host handles Esc. Both keys keep the last saved stop.
  KeyEventResult _onKey(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (_, event) => _onKey(context, event),
    child: _content(context),
  );

  Widget _content(BuildContext context) {
    final caption = this.caption;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x6,
        KSpace.x4,
        KSpace.x6,
        KSpace.x4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          kModalTitleRow(
            context,
            DefaultTextStyle.merge(
              style: pickerTitleStyle(textTheme, compact: compact),
              child: title,
            ),
            compact: compact,
          ),
          if (caption != null) ...[
            const KGap(KSpace.x2),
            DefaultTextStyle.merge(
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              child: caption,
            ),
          ],
          for (var i = 0; i < sliders.length; i++) ...[
            KGap(i == 0 && caption != null ? KSpace.x2 : KSpace.x4),
            sliders[i].build(autofocus: i == 0),
          ],
        ],
      ),
    );
  }
}

class _StopSlider<T> extends StatefulWidget {
  const _StopSlider({required this.spec, required this.autofocus});

  final KStopSliderSpec<T> spec;
  final bool autofocus;

  @override
  State<_StopSlider<T>> createState() => _StopSliderState<T>();
}

class _StopSliderState<T> extends State<_StopSlider<T>> {
  late int _index = widget.spec.stops.indexOf(widget.spec.value);

  int get _last => widget.spec.stops.length - 1;

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final small = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    String label(double v) => spec.liveLabel(spec.stops[v.round()]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          spec.liveLabel(spec.stops[_index]),
          style: textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        KSlider(
          autofocus: widget.autofocus,
          value: _index.toDouble(),
          max: _last.toDouble(),
          divisions: _last,
          keyStep: 1,
          drag: KSliderDrag.exclusive,
          valueToText: label,
          onChanged: (v) => setState(() => _index = v.round()),
          onCommitted: (v) => spec.onCommitted(spec.stops[v.round()]),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(spec.minLabel, style: small)),
            const KGap(KSpace.x2),
            Flexible(
              child: Text(
                spec.maxLabel,
                style: small,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
