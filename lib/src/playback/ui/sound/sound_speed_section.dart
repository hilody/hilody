import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/playback_speed.dart';
import 'sound_density.dart';
import 'sound_format.dart';
import 'sound_heading.dart';
import 'sound_speed_field.dart';
import 'sound_speed_steps.dart';

/// Present only for a current song with editable speed.
typedef SongSpeedControl = ({
  bool own,
  double general,
  ValueChanged<bool> onChanged,
});

/// Playback speed: the value (tap to type), − and + around a slider, the two
/// ends, and quick-pick chips.
///
/// It shows [value] and reports a change through [onChanged], and reads
/// nothing else, so the owner decides where the speed lives. A slider drag or
/// a held − / + moves the shown number with the finger and reports once, on
/// release; a tap, key, wheel step, typed number or chip reports at once.
/// [value] must come back as the reported speed in the next frame. With
/// [lockedReason] the controls are off, the value reads 1,00× and the reason is
/// written under them.
class SoundSpeedSection extends StatefulWidget {
  const SoundSpeedSection({
    super.key,
    required this.value,
    required this.onChanged,
    this.lockedReason,
    this.songSpeed,
  });

  final double value;
  final ValueChanged<double> onChanged;
  final String? lockedReason;
  final SongSpeedControl? songSpeed;

  @override
  State<SoundSpeedSection> createState() => _SoundSpeedSectionState();
}

class _SoundSpeedSectionState extends State<SoundSpeedSection> {
  final _minusFocus = FocusNode(debugLabel: 'SoundSpeed minus');
  final _plusFocus = FocusNode(debugLabel: 'SoundSpeed plus');

  /// The speed under the finger (drag, held button), until it is reported.
  double? _live;
  bool _editing = false;
  final _fieldKey = GlobalKey<SoundSpeedFieldState>();

  bool get _locked => widget.lockedReason != null;
  double get _shown => _locked
      ? PlaybackSpeed.normal
      : PlaybackSpeed.snap(_live ?? widget.value);

  @override
  void dispose() {
    _minusFocus.dispose();
    _plusFocus.dispose();
    super.dispose();
  }

  /// Anything but the field acting while a number is typed: the number is
  /// set first, so the action that follows wins over it.
  void _settleTyping() {
    _fieldKey.currentState?.commit();
    if (_editing && mounted) setState(() => _editing = false);
  }

  /// Reports [speed] once. The shown value stays [speed] until the owner's
  /// rebuild has brought it back (the next frame), so nothing flickers and a
  /// step taken in the same frame counts from it.
  void _commit(double speed) {
    final next = PlaybackSpeed.snap(speed);
    if (mounted) setState(() => _live = next);
    if (next != PlaybackSpeed.snap(widget.value)) widget.onChanged(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _live == next && !_fingerDown) {
        setState(() => _live = null);
      }
    });
  }

  /// A drag or a held button is under way: the shown value is the finger's.
  bool _fingerDown = false;

  /// One step of a held button: only the number and the slider move.
  void _hold(int direction) {
    _settleTyping();
    _fingerDown = true;
    final next = PlaybackSpeed.stepped(_shown, direction);
    _keepFocusAtBound(direction, next);
    setState(() => _live = next);
  }

  void _holdEnd() {
    _fingerDown = false;
    final live = _live;
    if (live != null) _commit(live);
  }

  void _keyboardStep(int direction) {
    _settleTyping();
    final next = PlaybackSpeed.stepped(_shown, direction);
    _keepFocusAtBound(direction, next);
    _commit(next);
  }

  /// A button that reaches its bound is about to be dimmed: the focus moves
  /// to the other one so it does not fall to nowhere.
  void _keepFocusAtBound(int direction, double next) {
    final atBound = direction < 0
        ? next <= PlaybackSpeed.min
        : next >= PlaybackSpeed.max;
    final focused = direction < 0 ? _minusFocus : _plusFocus;
    if (atBound && focused.hasFocus) {
      (direction < 0 ? _plusFocus : _minusFocus).requestFocus();
    }
  }

  /// One end label under the slider. It shrinks only when large text leaves
  /// less room than the two numbers need.
  Widget _end(String text, TextStyle? style, AlignmentGeometry alignment) =>
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: Text(text, style: style),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final density = SoundDensityScope.of(context);
    final theme = Theme.of(context);
    final shown = _shown;
    final muted = theme.colorScheme.onSurfaceVariant;
    final endStyle = theme.textTheme.bodySmall?.copyWith(
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    return PopScope(
      // Back while typing ends the typing only; the next Back closes.
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        // Back keeps the old speed: the typing just ends.
        if (!didPop && mounted) setState(() => _editing = false);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SoundHeading(
            title: l10n.playbackSoundSpeed,
            top: density.speedHeadingTop,
            bottom: 0,
            trailing: SoundSpeedField(
              key: _fieldKey,
              speed: shown,
              locked: _locked,
              editing: _editing && !_locked,
              onEditingChanged: (v) {
                if (mounted && v != _editing) setState(() => _editing = v);
              },
              onSet: _commit,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: density.controlGutter),
            child: Row(
              children: [
                SoundSpeedStepButton(
                  icon: KIcons.remove,
                  tooltip: l10n.playbackSpeedSlower,
                  focusNode: _minusFocus,
                  enabled: !_locked && shown > PlaybackSpeed.min,
                  onStep: () => _hold(-1),
                  onEnd: _holdEnd,
                  onStepOnce: () => _keyboardStep(-1),
                ),
                const SizedBox(width: KSpace.x1),
                Expanded(
                  child: KSlider(
                    value: shown,
                    min: PlaybackSpeed.min,
                    max: PlaybackSpeed.max,
                    divisions: PlaybackSpeed.maxSteps - PlaybackSpeed.minSteps,
                    keyStep: PlaybackSpeed.step,
                    wheelStep: PlaybackSpeed.step,
                    drag: KSliderDrag.exclusive,
                    density: density.sliderDensity,
                    semanticLabel: l10n.playbackSpeedSlider,
                    valueToText: (v) => formatSpeed(context, v),
                    onChanged: _locked
                        ? null
                        : (v) {
                            _settleTyping();
                            _fingerDown = true;
                            setState(() => _live = v);
                          },
                    onCommitted: (v) {
                      _fingerDown = false;
                      _commit(v);
                    },
                  ),
                ),
                const SizedBox(width: KSpace.x1),
                SoundSpeedStepButton(
                  icon: KIcons.add,
                  tooltip: l10n.playbackSpeedFaster,
                  focusNode: _plusFocus,
                  enabled: !_locked && shown < PlaybackSpeed.max,
                  onStep: () => _hold(1),
                  onEnd: _holdEnd,
                  onStepOnce: () => _keyboardStep(1),
                ),
              ],
            ),
          ),
          // The ends sit under the two ends of the slider (gutter, button and
          // the gap after it on each side).
          Padding(
            padding: EdgeInsets.symmetric(horizontal: density.sliderInset),
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _end(
                    formatSpeed(context, PlaybackSpeed.min),
                    endStyle,
                    AlignmentDirectional.centerStart,
                  ),
                  _end(
                    formatSpeed(context, PlaybackSpeed.max),
                    endStyle,
                    AlignmentDirectional.centerEnd,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              density.gutter,
              density.chipsTop,
              density.gutter,
              0,
            ),
            child: Wrap(
              spacing: KSpace.x2,
              runSpacing: KSpace.x2,
              children: [
                for (final chip in PlaybackSpeed.chips)
                  KChip(
                    label: Text(
                      formatSpeedNumber(context, chip),
                      style: tabular,
                    ),
                    semanticLabel: formatSpeed(context, chip),
                    selected:
                        !_locked &&
                        PlaybackSpeed.stepsOf(chip) ==
                            PlaybackSpeed.stepsOf(shown),
                    enabled: !_locked,
                    dense: density.dense,
                    onTap: () {
                      _settleTyping();
                      _commit(chip);
                    },
                  ),
              ],
            ),
          ),
          if (widget.songSpeed case final song? when !_locked)
            KSwitchRow(
              inline: true,
              dense: density.dense,
              horizontalPadding: density.gutter,
              title: Text(l10n.playbackSongSpeed),
              subtitle: song.own
                  ? Text(
                      l10n.playbackOtherSongsSpeed(
                        formatSpeed(context, song.general),
                      ),
                    )
                  : null,
              value: song.own,
              onChanged: (on) {
                _settleTyping();
                song.onChanged(on);
              },
            ),
          if (widget.lockedReason != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                density.gutter,
                KSpace.x2,
                density.gutter,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(KIcons.info, size: KIconSize.xs, color: muted),
                  const SizedBox(width: KSpace.x2),
                  Expanded(
                    child: Text(
                      widget.lockedReason!,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
