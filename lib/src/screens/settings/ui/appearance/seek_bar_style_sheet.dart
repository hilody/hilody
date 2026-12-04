import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_choice.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import 'seek_bar_fallback_picker.dart' show seekFallbackOf;
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_style_labels.dart';
import 'seek_bar_style_rows.dart';

/// Opens the sheet of [style] (bottom sheet on the mobile shell, side sheet on
/// desktop), moved by the page's [clock]. Only the style in use opens one.
Future<void> showSeekBarStyleSheet(
  BuildContext context, {
  required SeekBarStyle style,
  required SeekPreviewClock clock,
  FocusNode? returnFocus,
}) => showKAdaptiveSheet<void>(
  context,
  returnFocus: returnFocus,
  builder: (_) => SeekBarStyleSheet(style: style, clock: clock),
);

/// "Tuỳ chỉnh · {kiểu}": the preview of that style, what it is, its own
/// parameters (each with a reset to its default when changed), the ★ switch of
/// the styles that can be the fallback, and "reset all". A change is written at
/// once; the preview follows the stored value.
class SeekBarStyleSheet extends ConsumerWidget {
  const SeekBarStyleSheet({
    super.key,
    required this.style,
    required this.clock,
  });

  final SeekBarStyle style;
  final SeekPreviewClock clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tuning = ref.watch(seekStyleTuningProvider);
    final name = seekBarStyleTitle(l10n, style);
    final notifier = ref.read(seekStyleTuningProvider.notifier);
    // `update` reads the state when the write happens, so two quick writes
    // both survive.
    final rows = SeekStyleRows(
      l10n: l10n,
      style: style,
      tuning: tuning,
      write: (key, value) =>
          notifier.update((t) => t.withValue(style.name, key, value.name)),
      reset: (key) => notifier.update((t) => t.withoutKey(style.name, key)),
    );
    // The frame builds under its own context so a toast goes to the nearest
    // messenger (the sheet's own on desktop).
    final frame = Builder(
      builder: (context) => KCustomiseSheetFrame(
        title: l10n.settingsSeekBarCustomiseTitle(name),
        closeTooltip: l10n.settingsSeekBarCustomiseClose,
        onClose: () => Navigator.of(context).maybePop(),
        preview: SeekDemoBar(clock: clock, style: style),
        caption: _description(l10n),
        subline: l10n.settingsSeekBarSheetSubline,
        resetLabel: l10n.settingsSeekBarResetAll,
        resetEnabled: rows.isChanged,
        onReset: () {
          notifier.update((t) => t.withoutStyle(style.name));
          showAppSnackBar(context, l10n.settingsSeekBarResetAllDone(name));
        },
        children: [...rows.build(), ?_fallbackSwitch(context, ref, l10n, name)],
      ),
    );
    // The side sheet is a route above the root scaffold, which would draw a
    // toast under it: it gets a messenger of its own. The bottom sheet sizes
    // to its content and needs none.
    if (FormFactor.of(context) != FormFactor.desktop) return frame;
    return ScaffoldMessenger(
      child: Scaffold(backgroundColor: Colors.transparent, body: frame),
    );
  }

  String _description(AppLocalizations l10n) => switch (style) {
    SeekBarStyle.bars => l10n.settingsSeekBarDescBars,
    SeekBarStyle.dots => l10n.settingsSeekBarDescDots,
    SeekBarStyle.line => l10n.settingsSeekBarDescLine,
    SeekBarStyle.mirror => l10n.settingsSeekBarDescMirror,
    SeekBarStyle.squiggle => l10n.settingsSeekBarDescSquiggle,
    SeekBarStyle.flat => l10n.settingsSeekBarDescFlat,
  };

  /// The ★ switch of a style that needs no waveform. It is on and locked for
  /// the style that holds ★ (there is always exactly one); turning it on in
  /// another moves ★ there and never changes the chosen style.
  Widget? _fallbackSwitch(
    BuildContext context,
    WidgetRef ref,
    AppLocalizations l10n,
    String name,
  ) {
    final target = seekFallbackOf(style);
    if (target == null) return null;
    // Held by this built-in style only while what is shown as ★ is it (a
    // plugin ★ does not mark its base).
    final holder = ref.watch(
      resolvedSeekStyleProvider.select(
        (r) => r.shownFallback == DrawnBuiltin(style),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: KSpace.x2),
      child: KSwitchRow(
        title: Text(l10n.settingsSeekBarFallbackSwitch),
        subtitle: Text(
          holder
              ? l10n.settingsSeekBarFallbackSwitchOn
              : l10n.settingsSeekBarFallbackSwitchOff,
        ),
        value: holder,
        onChanged: holder
            ? null
            : (_) {
                final notifier = ref.read(seekFallbackChoiceProvider.notifier);
                // Compared with the stored value, not the shown one.
                if (ref.read(seekFallbackChoiceProvider) !=
                    BuiltinFallback(target)) {
                  notifier.set(BuiltinFallback(target));
                }
                showAppSnackBar(
                  context,
                  l10n.settingsSeekBarFallbackMoved(name),
                );
              },
      ),
    );
  }
}
