import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';

/// Live-region status row shown at the top of a store list while repositories
/// are refreshing ("Đang làm mới N repository…").
class KStoreRefreshingRow extends StatelessWidget {
  const KStoreRefreshingRow({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.x1,
          vertical: KSpace.x2,
        ),
        child: Row(
          children: [
            const SizedBox.square(
              dimension: KIconSize.xs,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const KGap(KSpace.x3),
            Expanded(
              child: Text(
                message,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
