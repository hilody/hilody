import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../extension/state/extension_providers.dart';
import '../../domain/library_tabs.dart';
import '../../state/library_tabs_providers.dart';
import '../browse/library_list_scaffold.dart';

/// Library › Offline: the app's list frame around the page an extension draws.
class OfflinePage extends ConsumerWidget {
  const OfflinePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(offlineTabShownProvider)
        ? ref.watch(localCopiesUiProvider)?.libraryPage
        : null;
    return LibraryListScaffold(
      tab: LibraryTab.offline,
      child:
          (page == null
              ? null
              : drawLocalCopies('libraryPage', () => page(context))) ??
          const SizedBox.shrink(),
    );
  }
}
