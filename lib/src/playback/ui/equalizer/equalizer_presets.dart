import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import 'equalizer_curve.dart';
import 'equalizer_labels.dart';

/// The user's presets first, then the built-in ones, each a card with its own
/// small curve. [selected] is null after a band was edited by hand: the card
/// above the grid says so and offers to save.
class EqualizerPresetGrid extends StatelessWidget {
  const EqualizerPresetGrid({
    super.key,
    required this.selected,
    required this.gains,
    required this.own,
    required this.columns,
    required this.onPick,
    required this.onSave,
  });

  final String? selected;

  /// The levels in use, for the "edited" card.
  final List<double> gains;
  final List<EqualizerUserPreset> own;
  final int columns;
  final void Function(String id, List<double> gains) onPick;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cards = [
      for (final p in own) (p.id, p.name, p.gains),
      for (final p in EqualizerPreset.values)
        (p.name, equalizerPresetName(l10n, p), p.gains),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: KSpace.x2,
      children: [
        if (!cards.any((c) => c.$1 == selected))
          _EditedCard(gains: gains, onSave: onSave),
        for (var at = 0; at < cards.length; at += columns)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: KSpace.x2,
              children: [
                for (var i = at; i < at + columns; i++)
                  Expanded(
                    child: i < cards.length
                        // Its curve is solved again only when it changes.
                        ? RepaintBoundary(
                            child: _PresetCard(
                              name: cards[i].$2,
                              gains: cards[i].$3,
                              selected: cards[i].$1 == selected,
                              onTap: () => onPick(cards[i].$1, cards[i].$3),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.name,
    required this.gains,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final List<double> gains;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? scheme.secondaryContainer
            : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: KRadius.md,
          side: selected
              ? BorderSide(color: scheme.primary, width: 2)
              : BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: KFocusInkWell(
          borderRadius: KRadius.md,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x2,
              KSpace.x3,
              KSpace.x2,
              KSpace.x2,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: KSpace.x1,
              children: [
                _MiniCurve(
                  gains: gains,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: isLargeText(context) ? null : 1,
                  overflow: isLargeText(context) ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EditedCard extends StatelessWidget {
  const _EditedCard({required this.gains, required this.onSave});

  final List<double> gains;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x2,
        KSpace.x2,
      ),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: KRadius.md,
        border: Border.all(color: scheme.primary, width: 2),
      ),
      child: Row(
        spacing: KSpace.x3,
        children: [
          SizedBox(
            width: 72,
            child: _MiniCurve(gains: gains, color: scheme.primary),
          ),
          Expanded(
            child: Text(
              l10n.playbackEqEdited,
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(onPressed: onSave, child: Text(l10n.playbackEqSaveShort)),
        ],
      ),
    );
  }
}

class _MiniCurve extends StatelessWidget {
  const _MiniCurve({required this.gains, required this.color});

  final List<double> gains;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    width: double.infinity,
    child: CustomPaint(
      painter: _MiniPainter(
        gains: gains,
        color: color,
        zero: Theme.of(context).colorScheme.outlineVariant,
      ),
    ),
  );
}

/// The same response as the graph, ±8 dB over the height.
class _MiniPainter extends CustomPainter {
  _MiniPainter({required this.gains, required this.color, required this.zero});

  final List<double> gains;
  final Color color;
  final Color zero;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final grid = Paint()
      ..color = zero
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, mid), Offset(x + 3, mid), grid);
    }
    final filters = equalizerFilterGains(gains);
    canvas.drawPath(
      equalizerPath([
        for (var i = 0; i <= 25; i++)
          Offset(
            size.width * i / 25,
            mid -
                equalizerResponseDb(
                      filters,
                      equalizerFrequencies.first * math.pow(2, i / 25 * 9),
                    ).clamp(-8, 8) /
                    8 *
                    (mid - 2),
          ),
      ]),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_MiniPainter old) =>
      !listEquals(old.gains, gains) || old.color != color || old.zero != zero;
}
