import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The body of a genre, Xem tất cả or more page: the readable width on
/// desktop, the full width on mobile.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: FormFactor.of(context) == FormFactor.desktop
            ? KLayout.readable
            : double.infinity,
      ),
      child: child,
    ),
  );
}
