import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'strings.dart';

/// [current] is open; [done] and [open] open with a tap; [later] does not.
enum LineState { current, done, open, later }

typedef StepEntry = ({
  LineState state,
  String title,
  String caption,
  VoidCallback? onOpen,
  Widget? body,
});

/// Every step on one card, joined by a line, one of them open.
class StepLine extends StatelessWidget {
  const StepLine(this.steps, {super.key});

  final List<StepEntry> steps;

  static const _circle = 32.0;

  @override
  Widget build(BuildContext context) => SetupCard(
    children: [for (final (i, step) in steps.indexed) _row(context, i, step)],
  );

  Widget _row(BuildContext context, int i, StepEntry step) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = BotStrings.of(context);
    final big = isBigText(MediaQuery.textScalerOf(context));
    final current = step.state == LineState.current;
    final done = step.state == LineState.done;
    final later = step.state == LineState.later;
    final tap = current || later ? null : step.onOpen;
    final faded = later ? scheme.onSurfaceVariant : null;
    final head = Padding(
      padding: const EdgeInsets.all(KSpace.x2),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: KLayout.minTarget),
        child: Row(
          spacing: KSpace.x3,
          children: [
            Container(
              width: _circle,
              height: _circle,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? scheme.primary : null,
                border: done
                    ? null
                    : Border.all(
                        width: current ? 2 : 1,
                        color: current ? scheme.primary : scheme.outline,
                      ),
              ),
              child: done
                  ? Icon(
                      KIcons.check,
                      size: KIconSize.sm,
                      color: scheme.onPrimary,
                    )
                  : Text(
                      '${i + 1}',
                      textScaler: TextScaler.noScaling,
                      style: theme.textTheme.labelLarge?.copyWith(color: faded),
                    ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: faded,
                      fontWeight: later ? null : FontWeight.w700,
                    ),
                  ),
                  if (!current && step.caption.isNotEmpty)
                    Text(
                      step.caption,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (tap != null) const Icon(KIcons.collapse, size: KIconSize.sm),
          ],
        ),
      ),
    );
    return Stack(
      children: [
        if (!big && i < steps.length - 1)
          PositionedDirectional(
            start: KSpace.x4 + _circle / 2 - 1,
            top: KSpace.x2 + _circle + KSpace.x2,
            bottom: 0,
            width: 2,
            child: ColoredBox(
              color: done ? scheme.primary : scheme.outlineVariant,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                container: true,
                button: tap != null,
                selected: current,
                label: done
                    ? s.stepDone(step.title)
                    : s.stepLabel(i + 1, steps.length, step.title),
                excludeSemantics: true,
                onTap: tap,
                child: InkWell(
                  onTap: tap,
                  borderRadius: KRadius.md,
                  child: head,
                ),
              ),
              if (current && step.body != null)
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    big ? KSpace.x2 : KSpace.x2 + _circle + KSpace.x3,
                    0,
                    KSpace.x2,
                    KSpace.x4,
                  ),
                  child: step.body,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
