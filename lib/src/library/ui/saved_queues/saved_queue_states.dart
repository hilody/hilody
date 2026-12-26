import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../browse/library_load_failed.dart';
import '../history/history_page_frame.dart';

/// The page of a queue that is not (or no longer) there: a stale link, a
/// playlist id, a queue deleted or dropped while it was open.
class SavedQueueNotFound extends StatelessWidget {
  const SavedQueueNotFound({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return HistoryPageFrame(
      title: l10n.savedQueueNotFoundTitle,
      showBack: true,
      child: KEmpty(
        aboveDock: true,
        icon: KIcons.help,
        title: l10n.savedQueueNotFoundTitle,
        message: l10n.savedQueueNotFoundMessage,
      ),
    );
  }
}

/// The page waiting for its first answer, or one whose read failed.
class SavedQueuePending extends StatelessWidget {
  const SavedQueuePending({super.key, this.onRetry});

  /// Null while the first answer is awaited; else the read failed and this
  /// reads it again.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => HistoryPageFrame(
    title: '',
    titleInContent: true,
    showBack: true,
    child: onRetry == null
        ? const SizedBox.shrink()
        : LibraryLoadFailed(onRetry: onRetry!),
  );
}
