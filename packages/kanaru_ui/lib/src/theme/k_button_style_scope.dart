import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../layout/k_button_metrics.dart';

/// Gives the Filled, Text, Outlined and Elevated buttons below it the corners
/// and height of the shell the window is wide enough for (`KButtonMetrics`).
/// Placed once above the router; no screen and no platform check decides it.
/// The themed copy is rebuilt only when the base theme or the shell changes,
/// not on every resize.
class KButtonStyleScope extends StatefulWidget {
  const KButtonStyleScope({super.key, required this.child});

  final Widget child;

  @override
  State<KButtonStyleScope> createState() => _KButtonStyleScopeState();
}

class _KButtonStyleScopeState extends State<KButtonStyleScope> {
  ThemeData? _base;
  FormFactor? _shell;
  ThemeData? _themed;

  ThemeData _themeFor(ThemeData base, FormFactor shell) {
    if (_themed != null && identical(_base, base) && _shell == shell) {
      return _themed!;
    }
    final style = ButtonStyle(
      animationDuration: Duration.zero,
      visualDensity: VisualDensity.standard,
      minimumSize: WidgetStatePropertyAll(
        Size(64, KButtonMetrics.height(shell)),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: KButtonMetrics.radius(shell)),
      ),
    );
    _base = base;
    _shell = shell;
    return _themed = base.copyWith(
      filledButtonTheme: FilledButtonThemeData(style: style),
      // A text button's own padding has 8 dp above and below: the label would
      // be 36 tall, more than the 32 of the desktop shell.
      textButtonTheme: TextButtonThemeData(
        style: style.copyWith(
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(style: style),
      elevatedButtonTheme: ElevatedButtonThemeData(style: style),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: _themeFor(Theme.of(context), FormFactor.of(context)),
    child: widget.child,
  );
}
