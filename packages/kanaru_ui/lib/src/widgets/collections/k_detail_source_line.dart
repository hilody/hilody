import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';

/// Where a detail page's description comes from, under the description: a
/// globe, then [text] (for example "Từ Audius · plugin Audius"). The caller
/// formats the sentence; the line wraps under large text and never clips.
class KDetailSourceLine extends StatelessWidget {
  const KDetailSourceLine({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Nudged down so the glyph centres on the first text line.
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: ExcludeSemantics(
            child: Icon(KIcons.online, size: KIconSize.xs, color: color),
          ),
        ),
        const SizedBox(width: KSpace.x2),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
