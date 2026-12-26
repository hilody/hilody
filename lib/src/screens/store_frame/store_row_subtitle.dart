import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Under the name of a store row: the [tags], or [line] in their place. The
/// hidden tags keep the row at one height while that changes.
class StoreRowSubtitle extends StatelessWidget {
  const StoreRowSubtitle({super.key, required this.tags, this.line});

  final Widget tags;
  final Widget? line;

  @override
  Widget build(BuildContext context) {
    final line = this.line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const KGap(KSpace.x1),
        if (line == null)
          tags
        else
          Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              Visibility(
                visible: false,
                maintainState: true,
                maintainAnimation: true,
                maintainSize: true,
                child: tags,
              ),
              line,
            ],
          ),
      ],
    );
  }
}
