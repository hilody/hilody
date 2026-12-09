import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';

/// Opacity of the body text on the `errorContainer` card (the mockup's 85 %).
const double _alertBodyAlpha = 0.85;

/// How serious a [ProgressNoticeCard] is.
enum ProgressNoticeTone {
  /// Background work or its summary.
  normal,

  /// Something failed: same card, the icon in the error colour.
  error,

  /// Something blocks the app until the user acts (a missing permission):
  /// `errorContainer` card, its [ProgressNoticeCard.actions] under the text.
  alert,
}

/// A card announcing background work (the library scan on Home): icon, title,
/// subtitle and a thin progress bar. Announced to screen readers as a live
/// region.
class ProgressNoticeCard extends StatelessWidget {
  const ProgressNoticeCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.progress,
    this.showBar = true,
    this.tone = ProgressNoticeTone.normal,
    this.actions = const [],
  });

  final IconData icon;
  final Widget title;
  final Widget? subtitle;

  /// 0..1; null is an indeterminate bar.
  final double? progress;

  /// False for a finished notice: no bar at all.
  final bool showBar;

  final ProgressNoticeTone tone;

  /// The card's buttons. The tone decides where they sit: at the end of the
  /// first row (normal, error: "Try again", "Change folders"), or on their own
  /// row under the text at the end edge ([ProgressNoticeTone.alert]: "Later"
  /// and "Allow"; there a text button takes the on-container colour and a
  /// filled one the error colours).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final alert = tone == ProgressNoticeTone.alert;
    final ink = alert ? scheme.onErrorContainer : null;
    final iconColor = switch (tone) {
      ProgressNoticeTone.normal => scheme.primary,
      ProgressNoticeTone.error => scheme.error,
      ProgressNoticeTone.alert => scheme.onErrorContainer,
    };
    Widget card = Material(
      color: alert ? scheme.errorContainer : scheme.surfaceContainerHigh,
      shape: KShape.of(KRadius.md),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KSpace.x4,
          alert ? KSpace.x4 : KSpace.x3,
          KSpace.x4,
          alert && actions.isNotEmpty ? KSpace.x2 : KSpace.x3,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: alert
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Icon(icon, color: iconColor),
                const KGap(KSpace.x3),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DefaultTextStyle.merge(
                        style: textTheme.titleSmall?.copyWith(color: ink),
                        child: title,
                      ),
                      if (subtitle != null)
                        DefaultTextStyle.merge(
                          style:
                              (alert
                                      ? textTheme.bodyMedium
                                      : textTheme.bodySmall)
                                  ?.copyWith(
                                    color: alert
                                        ? scheme.onErrorContainer.withValues(
                                            alpha: _alertBodyAlpha,
                                          )
                                        : scheme.onSurfaceVariant,
                                  ),
                          child: subtitle!,
                        ),
                      if (showBar) ...[
                        const KGap(KSpace.x2),
                        ClipRRect(
                          borderRadius: KRadius.full,
                          child: LinearProgressIndicator(
                            value: progress?.clamp(0.0, 1.0),
                            minHeight: KSpace.x1,
                            backgroundColor: scheme.secondaryContainer,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (actions.isNotEmpty && !alert) ...[
                  const KGap(KSpace.x2),
                  Wrap(spacing: KSpace.x2, children: actions),
                ],
              ],
            ),
            if (actions.isNotEmpty && alert)
              Padding(
                padding: const EdgeInsets.only(top: KSpace.x2),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(spacing: KSpace.x2, children: actions),
                ),
              ),
          ],
        ),
      ),
    );
    if (alert) {
      card = TextButtonTheme(
        data: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: scheme.onErrorContainer),
        ),
        child: FilledButtonTheme(
          data: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
          ),
          child: card,
        ),
      );
    }
    return Semantics(liveRegion: true, container: true, child: card);
  }
}
