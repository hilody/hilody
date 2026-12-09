import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';

/// The button at an error: "Thử lại" on a row, a band, an error page or a
/// form. Tonal (`secondaryContainer`), 40 dp tall on touch shells and 32 on
/// desktop, corners from the theme, 16 dp side padding.
///
/// [onPressed] null = locked (a countdown, or the work is not allowed yet).
/// [busy] puts a spinner in place of the label and locks the button too.
/// [foreground] is the text colour of a tinted band (`errorFilled`): the fill
/// is then that colour at 12 % instead of `secondaryContainer`.
class KErrorAction extends StatelessWidget {
  const KErrorAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.foreground,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final Color? foreground;

  /// Fill of a button on a tinted band, as a share of its text colour.
  static const double _bandFill = 0.12;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final band = foreground;
    final fg = band ?? scheme.onSecondaryContainer;
    final fill = band == null
        ? scheme.secondaryContainer
        : band.withValues(alpha: _bandFill);
    final child = busy
        ? SizedBox.square(
            dimension: KIconSize.xs,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        : Text(label);
    return FilledButton.tonal(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        // The height is set here; a platform's compact density would shave
        // it again.
        visualDensity: VisualDensity.standard,
        minimumSize: Size(0, desktop ? 32 : 40),
        padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
        backgroundColor: fill,
        foregroundColor: fg,
        // A locked button keeps the fill; only the label dims.
        disabledBackgroundColor: band == null
            ? scheme.onSurface.withValues(alpha: 0.12)
            : fill,
        disabledForegroundColor: band == null
            ? scheme.onSurface.withValues(alpha: 0.38)
            : fg.withValues(alpha: 0.5),
      ),
      child: child,
    );
  }
}
