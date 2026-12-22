import 'package:material_ui/material_ui.dart';

import '../../layout/large_text.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import 'k_color_field.dart';

/// Two [KColorField]s side by side, equally tall, with an optional [icon]
/// between them (an arrow, a link; decoration only). From 200 % text they
/// stack, without the icon.
class KColorFieldPair extends StatelessWidget {
  const KColorFieldPair({
    super.key,
    required this.first,
    required this.second,
    this.icon,
  });

  final KColorField first;
  final KColorField second;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    if (isLargeText(context)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x2,
        children: [first, second],
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: first),
          // Without an icon the slot stays, so the boxes do not move.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
            child: SizedBox(
              width: KIconSize.sm,
              child: icon == null
                  ? null
                  : Center(
                      child: ExcludeSemantics(
                        child: Icon(
                          icon,
                          size: KIconSize.sm,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
          ),
          Expanded(child: second),
        ],
      ),
    );
  }
}
