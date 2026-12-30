import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_id.dart';
import '../../state/online/online_search_provider.dart';
import '../../domain/online/lyrics_match.dart';
import 'picker_actions.dart';
import 'picker_controller.dart';
import 'picker_view.dart';
import 'picker_header.dart';
import 'picker_preview_page.dart';
import 'picker_results.dart';
import 'picker_search_bar.dart';

/// The picker on the touch shells: the search bar and the results as rows
/// with a `›`. Nothing is chosen here and there is no footer: a tap opens the
/// preview page over the list, which holds [Dùng lời này].
class PickerMobile extends ConsumerWidget {
  const PickerMobile({super.key, required this.trackId, required this.actions});

  final TrackId trackId;
  final PickerActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(pickerViewProvider(trackId));
    final closePicker = actions.closeForNavigation ?? actions.close;
    final hold = ref.read(pickerControllerProvider(trackId).notifier).hold;

    void onRetry(String id) =>
        unawaited(ref.read(onlineSearchProvider(trackId).notifier).retry(id));

    Future<void> onResult(PickerGroup g, LyricsMatch m) async {
      final picked = await showPickerPreviewPage(
        context,
        trackId: trackId,
        ref: m.candidate.ref,
        fallback: m.candidate,
        sourceName: g.source.name,
        songDuration: view.songDuration,
      );
      if (picked != null) actions.pick(picked);
    }

    // A drag that starts beside the rows scrolls them too.
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        // Not the search field's own sideways scroll.
        if (n.metrics.axis == Axis.vertical) hold();
        return false;
      },
      child: KSheetPinnedLayout(
        dataVersion: view,
        header: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerHeader(
              title: l10n.lyricsPickerTitle,
              backTooltip: l10n.lyricsPickerBack,
              onBack: actions.showBack ? actions.back : null,
              onClose: () => actions.close(),
            ),
            PickerSearchBar(trackId: trackId),
            Divider(
              height: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ],
        ),
        pinnedBuilder: (_, scrollController) => PickerResults(
          view: view,
          selected: null,
          onResult: onResult,
          onRetry: onRetry,
          closePicker: closePicker,
          controller: scrollController,
          onHold: hold,
        ),
        unpinnedSliversBuilder: (context) => PickerResults.slivers(
          context,
          view: view,
          selected: null,
          onResult: onResult,
          onRetry: onRetry,
          closePicker: closePicker,
          onHold: hold,
        ),
      ),
    );
  }
}
