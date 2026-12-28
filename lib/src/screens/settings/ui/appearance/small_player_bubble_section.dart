import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/small_player.dart';
import '../../../../playback/state/small_player_providers.dart';
import '../../../../playback/ui/bubble_preview.dart';

/// The delays from shortest to longest, with never (0) at the far end.
final _hideStops = [...bubbleHideAfterChoices.skip(1), 0];

const _fadeMax = 80.0;

/// The bubble's own settings. A slider only tries its value while it moves,
/// on the real pill when there is one, and writes it when let go.
class SmallPlayerBubbleSection extends ConsumerStatefulWidget {
  const SmallPlayerBubbleSection({super.key});

  @override
  ConsumerState<SmallPlayerBubbleSection> createState() =>
      _SmallPlayerBubbleSectionState();
}

class _SmallPlayerBubbleSectionState
    extends ConsumerState<SmallPlayerBubbleSection> {
  late final BubbleFadeTry _fadeTry;
  int? _hide;
  int? _fade;

  @override
  void initState() {
    super.initState();
    _fadeTry = ref.read(bubbleFadeTryProvider.notifier);
  }

  @override
  void dispose() {
    // Left mid-drag, no release comes. Not during the unmount itself.
    final fadeTry = _fadeTry;
    Future.microtask(() => fadeTry.show(null));
    super.dispose();
  }

  void _wake() => ref.read(bubblePillProvider).wake();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final buttons = ref.watch(bubbleButtonsProvider);
    final int hide = _hide ?? ref.watch(bubbleHideAfterProvider);
    final turn = ref.watch(bubbleTurnProvider);
    final int fade = _fade ?? ref.watch(bubbleFadeProvider);
    String delay(int seconds) => seconds == 0
        ? l10n.settingsSmallPlayerNever
        : l10n.settingsSmallPlayerSeconds(seconds);
    int stop(double index) => _hideStops[index.round()];
    return SetupSection(
      title: Text(l10n.settingsSmallPlayerBubble),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
          child: KSegmentedRow<BubbleButtons>(
            title: l10n.settingsSmallPlayerButtons,
            value: buttons,
            onChanged: (next) =>
                ref.read(bubbleButtonsProvider.notifier).set(next),
            segments: [
              KSegment(
                value: BubbleButtons.none,
                label: l10n.settingsSmallPlayerButtonsNone,
                icons: const [KIcons.pause, KIcons.close],
              ),
              KSegment(
                value: BubbleButtons.next,
                label: l10n.settingsSmallPlayerButtonsNext,
                icons: const [KIcons.pause, KIcons.skipNext, KIcons.close],
              ),
              KSegment(
                value: BubbleButtons.both,
                label: l10n.settingsSmallPlayerButtonsBoth,
                icons: const [
                  KIcons.skipPrevious,
                  KIcons.pause,
                  KIcons.skipNext,
                  KIcons.close,
                ],
              ),
            ],
          ),
        ),
        _SliderRow(
          title: l10n.settingsSmallPlayerHideAfter,
          value: delay(hide),
          low: delay(_hideStops.first),
          high: delay(_hideStops.last),
          slider: KSlider(
            value: _hideStops.indexOf(hide).toDouble(),
            max: _hideStops.length - 1,
            divisions: _hideStops.length - 1,
            semanticLabel: l10n.settingsSmallPlayerHideAfter,
            // The page scrolls under these: only a sideways drag may change.
            drag: KSliderDrag.relativeSideways,
            valueToText: (v) => delay(stop(v)),
            onChanged: (v) {
              setState(() => _hide = stop(v));
              _wake();
            },
            onCommitted: (v) {
              ref.read(bubbleHideAfterProvider.notifier).set(stop(v));
              setState(() => _hide = null);
              _wake();
            },
          ),
        ),
        _SliderRow(
          title: l10n.settingsSmallPlayerFade,
          value: l10n.settingsPercent(fade),
          low: l10n.settingsPercent(0),
          high: l10n.settingsPercent(_fadeMax.round()),
          slider: KSlider(
            value: fade.toDouble(),
            max: _fadeMax,
            divisions: 8,
            semanticLabel: l10n.settingsSmallPlayerFade,
            // The page scrolls under these: only a sideways drag may change.
            drag: KSliderDrag.relativeSideways,
            valueToText: (v) => l10n.settingsPercent(v.round()),
            onChanged: (v) {
              setState(() => _fade = v.round());
              _fadeTry.show(v.round());
              ref.read(bubblePillProvider).tuck();
            },
            onCommitted: (v) {
              // The stored value first: the pill never shows the old one.
              ref.read(bubbleFadeProvider.notifier).set(v.round());
              _fadeTry.show(null);
              setState(() => _fade = null);
            },
          ),
        ),
        KSwitchRow(
          title: Text(l10n.settingsSmallPlayerTurn),
          switchLabel: l10n.settingsSmallPlayerTurn,
          value: turn,
          onChanged: (v) => ref.read(bubbleTurnProvider.notifier).set(v),
        ),
        KDependentRows(
          visible: turn,
          child: KSwitchRow(
            title: Text(l10n.settingsSmallPlayerTurnTucked),
            subtitle: Text(l10n.settingsSmallPlayerTurnTuckedDesc),
            switchLabel: l10n.settingsSmallPlayerTurnTucked,
            value: ref.watch(bubbleTurnTuckedProvider),
            onChanged: (v) =>
                ref.read(bubbleTurnTuckedProvider.notifier).set(v),
          ),
        ),
      ],
    );
  }
}

/// A named slider with the chosen value beside the name and both ends under
/// it. The slider itself speaks name and value.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.title,
    required this.value,
    required this.low,
    required this.high,
    required this.slider,
  });

  final String title;
  final String value;
  final String low;
  final String high;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ends = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x4,
        vertical: KSpace.x3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: KSpace.x3,
              children: [
                Text(title, style: theme.textTheme.bodyLarge),
                Text(
                  value,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          slider,
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: Text(low, style: ends)),
                Flexible(child: Text(high, style: ends)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
