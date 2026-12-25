import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import '../../state/equalizer_editor.dart';
import 'equalizer_compare_button.dart';
import 'equalizer_drags.dart';
import 'equalizer_graph.dart';
import 'equalizer_labels.dart';
import 'equalizer_now_row.dart';
import 'equalizer_preset_actions.dart';
import 'equalizer_presets.dart';
import 'headphone_page.dart';

/// Everything under the header: graph card, quick knobs, presets and the
/// automatic volume. Dimmed and out of reach while the equalizer is off.
class EqualizerBody extends ConsumerStatefulWidget {
  const EqualizerBody({super.key, required this.desktop});

  final bool desktop;

  @override
  ConsumerState<EqualizerBody> createState() => _EqualizerBodyState();
}

class _EqualizerBodyState extends ConsumerState<EqualizerBody> {
  int _selected = 5;

  /// Levels at the start of a knob drag: every step is counted from them, so
  /// the shape of the zone survives hitting the ceiling.
  List<double>? _knobFrom;

  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onStateChange: (state) {
      if (state == AppLifecycleState.resumed) return;
      _cancelGesture();
      _editor.cancel();
    },
  );

  EqualizerEditor get _editor => ref.read(equalizerEditorProvider.notifier);

  void _cancelGesture() => ref.read(equalizerDragsProvider).cancel();

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// The levels on screen.
  List<double> get _gains =>
      ref.read(equalizerEditorProvider).draft ??
      ref.read(equalizerProvider).gains;

  List<double> _withBand(int band, double db) => [
    for (var i = 0; i < equalizerFrequencies.length; i++)
      i == band ? db : _gains[i],
  ];

  void _dragBand(int band, double db) => _editor.drag(_withBand(band, db));

  void _nudge(double delta) {
    // First: the step counts from the saved level, not from a half drag.
    _cancelGesture();
    final db =
        ((_gains[_selected] + delta) / equalizerStepDb).round() *
        equalizerStepDb;
    final next = roundEqualizerDb(db);
    if (next == _gains[_selected]) return;
    _dragBand(_selected, next);
    _editor.commit();
  }

  void _knob(int zone, double level) {
    final from = _knobFrom ??= _gains;
    _editor.drag(
      equalizerShiftZone(from, zone, level - equalizerZoneLevel(from, zone)),
    );
  }

  /// A double tap on a knob: every band of its zone back to 0.
  void _zeroZone(int zone) {
    final (from, to) = equalizerZones[zone];
    final gains = _gains;
    if (gains.sublist(from, to + 1).every((g) => g == 0)) return;
    _editor.drag([
      for (var i = 0; i < gains.length; i++)
        i >= from && i <= to ? 0 : gains[i],
    ]);
    _editor.commit();
  }

  void _knobDone() {
    _knobFrom = null;
    _editor.commit();
  }

  void _knobCanceled() {
    _knobFrom = null;
    _editor.cancel();
  }

  /// The knob shows the average of its zone and moves every band by as much,
  /// until the last band reaches the end of the range.
  Widget _zoneKnob(
    BuildContext context,
    int zone,
    List<double> gains,
    bool enabled,
  ) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (first, last) = equalizerZones[zone];
    final from = _knobFrom ?? gains;
    final bands = from.sublist(first, last + 1);
    final level = equalizerZoneLevel(from, zone);
    return KKnob(
      value: equalizerZoneLevel(gains, zone),
      min: -equalizerMaxDb,
      max: equalizerMaxDb,
      reachMin: level - equalizerMaxDb - bands.reduce(math.max),
      reachMax: level + equalizerMaxDb - bands.reduce(math.min),
      step: equalizerStepDb,
      pageStep: 3,
      label: equalizerZoneName(l10n, zone),
      caption: equalizerZoneRanges[zone],
      color: enabled
          ? equalizerZoneColor(scheme, zone)
          : scheme.onSurfaceVariant,
      valueText: (v) => formatEqualizerDb(context, v),
      semanticText: (v) => equalizerDbText(context, v),
      onChanged: (v) => _knob(zone, v),
      onCommitted: _knobDone,
      onCanceled: _knobCanceled,
      onDoubleTap: () => _zeroZone(zone),
    );
  }

  void _reset() {
    _cancelGesture();
    final l10n = AppLocalizations.of(context);
    final before = ref.read(equalizerProvider);
    final editor = _editor;
    final container = ProviderScope.containerOf(context);
    editor.write(
      equalizerWith(
        before,
        preset: EqualizerPreset.flat.name,
        gains: EqualizerPreset.flat.gains,
      ),
    );
    showAppSnackBar(
      context,
      l10n.playbackEqResetDone,
      actionLabel: l10n.playbackEqUndo,
      onAction: () {
        container.read(equalizerDragsProvider).cancel();
        final now = container.read(equalizerProvider);
        unawaited(
          container
              .read(equalizerProvider.notifier)
              .set(
                equalizerWith(now, preset: before.preset, gains: before.gains),
              ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final drags = ref.watch(equalizerDragsProvider);
    final state = ref.watch(equalizerProvider);
    final live = ref.watch(equalizerEditorProvider);
    final presets = ref.watch(equalizerPresetsProvider);
    final trackId = ref.watch(equalizerTrackProvider);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final gains = live.draft ?? state.gains;
    final preset = live.draft == null ? state.preset : null;
    final flat = gains.every((g) => g == 0);
    final large = isLargeText(context);
    final gutter = widget.desktop ? KSpace.x6 : KSpace.x4;

    Widget heading(String text, {String? hint}) => Padding(
      padding: const EdgeInsets.only(top: KSpace.x5, bottom: KSpace.x2),
      child: Row(
        children: [
          Flexible(
            child: Semantics(
              header: true,
              hint: hint,
              child: Text(
                text,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (hint != null)
            KHelpIcon(
              message: hint,
              tooltip: l10n.settingsSectionHintTooltip(text),
            ),
        ],
      ),
    );

    final name = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          live.comparing ? l10n.playbackEqOriginal : l10n.playbackEqInUse,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          equalizerCurrentName(l10n, preset, presets),
          maxLines: large ? null : 1,
          overflow: large ? null : TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    final reset = FilledButton.tonalIcon(
      onPressed: flat ? null : _reset,
      icon: const Icon(KIcons.reset),
      label: Text(l10n.playbackEqReset),
    );

    final graphCard = Container(
      padding: EdgeInsets.fromLTRB(
        widget.desktop ? KSpace.x4 : KSpace.x3,
        KSpace.x3,
        widget.desktop ? KSpace.x4 : KSpace.x3,
        KSpace.x2,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: KRadius.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [name, reset],
            )
          else
            Row(
              spacing: KSpace.x2,
              children: [
                Expanded(child: name),
                reset,
              ],
            ),
          EqualizerGraph(
            gains: gains,
            selected: _selected,
            onSelected: (i) => setState(() => _selected = i),
            onChanged: _dragBand,
            onCommitted: () => _editor.commit(),
            onCanceled: () => _editor.cancel(),
            desktop: widget.desktop,
            ghost: live.comparing,
            off: !state.enabled,
          ),
          _stepRow(context, gains),
          if (trackId != null) EqualizerNowRow(trackId: trackId),
          const KGap(KSpace.x2),
          EqualizerCompareButton(
            holding: live.comparing,
            onHold: (on) => _editor.compare(on),
            enabled: !flat && trackId != null,
          ),
        ],
      ),
    );

    // Scrolling the page does not paint the graph again.
    final card = RepaintBoundary(child: graphCard);

    final knobs = [
      for (var zone = 0; zone < equalizerZones.length; zone++)
        _zoneKnob(context, zone, gains, state.enabled),
    ];

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clear of the rule under the dialog's header.
              if (widget.desktop) const KGap(KSpace.x4),
              card,
              heading(l10n.playbackEqQuick, hint: l10n.playbackEqQuickHint),
              Container(
                padding: const EdgeInsets.fromLTRB(
                  KSpace.x1,
                  KSpace.x4,
                  KSpace.x1,
                  KSpace.x3,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: KRadius.lg,
                ),
                child: large
                    ? Column(children: knobs)
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final knob in knobs) Expanded(child: knob),
                        ],
                      ),
              ),
              heading(l10n.playbackEqPresets),
              EqualizerPresetGrid(
                selected: preset,
                gains: gains,
                own: presets,
                columns: large
                    ? 2
                    : widget.desktop
                    ? 5
                    : 3,
                onPick: (id, picked) {
                  _cancelGesture();
                  _editor.write(
                    equalizerWith(state, preset: id, gains: picked),
                  );
                },
                onSave: () => unawaited(saveEqualizerPreset(context)),
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: KSpace.x5, bottom: KSpace.x1),
          child: Divider(height: 1),
        ),
        _headphones(context, presets, preset, gutter),
        _autoVolume(context, state, gains, gutter),
        const KGap(KSpace.x5),
      ],
    );

    // The same tree on and off, so switching rebuilds nothing below.
    final off = !state.enabled;
    return KDragGroupScope(
      group: drags,
      child: IgnorePointer(
        ignoring: off,
        child: ExcludeFocus(
          excluding: off,
          child: ExcludeSemantics(
            excluding: off,
            child: Opacity(opacity: off ? 0.38 : 1, child: content),
          ),
        ),
      ),
    );
  }

  Widget _stepRow(BuildContext context, List<double> gains) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final size = widget.desktop ? KIconSize.sm : KIconSize.md;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: equalizerNames[_selected],
      child: Padding(
        padding: const EdgeInsets.only(top: KSpace.x1),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KLayout.minTarget),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KSpace.x1,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: KSpace.x2),
                child: ExcludeSemantics(
                  child: Text(
                    equalizerNames[_selected],
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              KIconButton(
                icon: KIcons.remove,
                size: size,
                padding: const EdgeInsets.all(KSpace.x2),
                tooltip: l10n.playbackEqStepDown,
                onPressed: () => _nudge(-equalizerStepDb),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 72),
                child: Text(
                  equalizerDbText(context, gains[_selected]),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              KIconButton(
                icon: KIcons.add,
                size: size,
                padding: const EdgeInsets.all(KSpace.x2),
                tooltip: l10n.playbackEqStepUp,
                onPressed: () => _nudge(equalizerStepDb),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Opens the headphone page. Its second line names the headphone while its
  /// preset is in use.
  Widget _headphones(
    BuildContext context,
    List<EqualizerUserPreset> presets,
    String? selected,
    double gutter,
  ) {
    final l10n = AppLocalizations.of(context);
    final inUse = isHeadphonePreset(selected)
        ? presets.where((p) => p.id == selected).firstOrNull
        : null;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: SetupRowFrame(
          horizontalPadding: gutter,
          leading: const Icon(KIcons.outputDevice),
          title: Text(l10n.playbackEqHeadphones),
          subtitle: Text(inUse?.name ?? l10n.playbackEqHeadphonesDesc),
          trailing: Icon(
            KIcons.chevronRight,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onTap: () {
            _cancelGesture();
            unawaited(showHeadphones(context));
          },
        ),
      ),
    );
  }

  Widget _autoVolume(
    BuildContext context,
    EqualizerState state,
    List<double> gains,
    double gutter,
  ) {
    final l10n = AppLocalizations.of(context);
    final String now;
    if (!state.autoVolume) {
      now = l10n.playbackEqAutoOff;
    } else {
      // Solved and searched once per build, only here.
      final db =
          (equalizerWith(state, preset: null, gains: gains).reductionDb * 10)
              .round() /
          10;
      now = db > 0
          ? l10n.playbackEqReducing(
              formatEqualizerDb(context, db).replaceFirst('+', ''),
            )
          : l10n.playbackEqNoReduction;
    }
    return KSwitchRow(
      horizontalPadding: gutter,
      leading: const Icon(KIcons.headroom),
      title: Text(l10n.playbackEqAutoVolume),
      subtitle: Text(l10n.playbackEqAutoVolumeDesc(now)),
      switchLabel: l10n.playbackEqAutoVolume,
      value: state.autoVolume,
      onChanged: (on) {
        _cancelGesture();
        _editor.write(
          equalizerWith(state, preset: state.preset, autoVolume: on),
        );
      },
    );
  }
}
