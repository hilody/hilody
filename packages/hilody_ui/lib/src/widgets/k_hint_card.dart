import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';

/// A quiet card that tells the user what will fill the page and how (Home
/// before anything was played): a large [icon] in the primary colour, a
/// [title] and a [body] line. Not tappable. Read as one text by screen readers.
class KHintCard extends StatelessWidget {
  const KHintCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      child: Material(
        color: scheme.surfaceContainerLow,
        shape: KShape.of(KRadius.lg),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(icon, size: KIconSize.lg, color: scheme.primary),
              ),
              const SizedBox(width: KSpace.x4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      body,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
