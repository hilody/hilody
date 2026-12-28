import 'package:material_ui/material_ui.dart';

/// [head] above [child] in a bounded height: [child] takes what it needs, up
/// to all of it, and [head] (which should scroll) gets the rest. Two
/// `Flexible`s cannot do this: neither gets the room the other leaves unused.
class KYieldingHead extends StatelessWidget {
  const KYieldingHead({super.key, this.head, required this.child});

  final Widget? head;

  /// Keeps its state when [head] comes or goes.
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (head case final head?) Flexible(child: head),
        ConstrainedBox(
          key: const ValueKey('child'),
          constraints: BoxConstraints(maxHeight: constraints.maxHeight),
          child: child,
        ),
      ],
    ),
  );
}
