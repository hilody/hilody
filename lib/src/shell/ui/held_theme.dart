import 'package:material_ui/material_ui.dart';

/// Keeps a covered screen on its old theme in the frame a theme change lands
/// (a cover change re-themes the whole app), and gives it the new one [after]
/// frames later, so that the screens rebuild one frame each. A screen that is
/// not [covered] follows at once.
///
/// Every `InheritedTheme` from above is held, `CupertinoTheme` among them
/// (`Theme.of` depends on it too). Holding or not, the tree has the same shape.
class HeldTheme extends StatefulWidget {
  const HeldTheme({
    super.key,
    required this.covered,
    required this.after,
    required this.child,
  });

  /// Asked at each build: whether nothing of [child] can be seen now.
  final ValueGetter<bool> covered;
  final int after;
  final Widget child;

  @override
  State<HeldTheme> createState() => _HeldThemeState();
}

class _HeldThemeState extends State<HeldTheme> {
  CapturedThemes? _themes;

  /// The theme of [_themes].
  ThemeData? _held;

  /// The newest theme above, and the frames left until it is handed down.
  ThemeData? _seen;
  int _wait = 0;

  void _countDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _wait == 0) return;
      if (--_wait == 0) {
        setState(() => _themes = null);
      } else {
        _countDown();
        WidgetsBinding.instance.scheduleFrame();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // A capture registers no dependency: these rebuild it when one changes.
    final theme = Theme.of(context);
    DefaultTextStyle.of(context);
    DefaultSelectionStyle.of(context);
    IconTheme.of(context);

    final counted = _themes == null;
    if (counted || !widget.covered() || theme == _held) {
      _themes = InheritedTheme.capture(from: context, to: null);
      _held = _seen = theme;
      _wait = 0;
    } else if (theme != _seen) {
      // Another change while waiting starts the wait again.
      if (_wait == 0) _countDown();
      _seen = theme;
      _wait = widget.after;
    }
    return _themes!.wrap(widget.child);
  }
}
