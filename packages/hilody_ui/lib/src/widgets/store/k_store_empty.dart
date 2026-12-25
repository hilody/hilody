import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import '../k_error_action.dart';

/// Empty-match notice ("Không có … khớp.") with an optional [Xoá bộ lọc]
/// action while a search or filter is active.
class KStoreNoMatch extends StatelessWidget {
  const KStoreNoMatch({
    super.key,
    required this.message,
    required this.clearLabel,
    this.onClear,
  });

  final String message;
  final String clearLabel;

  /// Null when nothing is filtered: there is nothing to clear.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x7),
      child: Column(
        spacing: KSpace.x3,
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (onClear != null)
            KErrorAction(label: clearLabel, onPressed: onClear),
        ],
      ),
    );
  }
}
