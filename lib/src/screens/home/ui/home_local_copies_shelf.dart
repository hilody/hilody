import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../extension/state/extension_providers.dart';

/// The shelf an extension adds for its local copies, after Recently played;
/// zero size while there is none.
class HomeLocalCopiesShelf extends ConsumerWidget {
  const HomeLocalCopiesShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelf = ref.watch(localCopiesAvailableProvider)
        ? ref.watch(localCopiesUiProvider)?.homeShelf
        : null;
    return (shelf == null
            ? null
            : drawLocalCopies('homeShelf', () => shelf(context))) ??
        const SizedBox.shrink();
  }
}
