import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../extension/state/extension_providers.dart';
import '../../../../library/ui/library_settings_links.dart';
import '../settings_scaffold.dart';

/// The block an extension adds for its local copies, under the cloud block.
/// It brings its own gap, so the page is unchanged while there is none.
class LocalCopiesSettingsBlock extends ConsumerWidget {
  const LocalCopiesSettingsBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final block = ref.watch(localCopiesAvailableProvider)
        ? ref.watch(localCopiesUiProvider)?.settingsBlock
        : null;
    final child = block == null
        ? null
        : drawLocalCopies('settingsBlock', () => block(context));
    if (child == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: SettingsScaffold.blockGap),
      child: KRevealTarget(id: librarySettingsOfflineSection, child: child),
    );
  }
}
