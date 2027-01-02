import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../online/state/match/list_feeder.dart';
import '../../online/ui/match/change_version.dart';

/// Says what a list of view-only songs left out, or why it ended, whatever
/// page is on screen.
class MatchNoticeListener extends ConsumerStatefulWidget {
  const MatchNoticeListener({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MatchNoticeListener> createState() =>
      _MatchNoticeListenerState();
}

class _MatchNoticeListenerState extends ConsumerState<MatchNoticeListener> {
  StreamSubscription<FeedNotice>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(listFeederProvider).notices.listen(_show);
  }

  void _show(FeedNotice notice) {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    switch (notice) {
      case FeedSkipped(unsure: (:final key, :final wanted)):
        final container = ProviderScope.containerOf(context, listen: false);
        showAppSnackBarOn(
          messenger,
          l10n.onlineMatchSkippedUnsure(wanted.title),
          actionLabel: l10n.onlineMatchChoose,
          onAction: () {
            if (mounted) {
              unawaited(changeVersion(container, context, key, wanted));
            }
          },
        );
      case FeedSkipped(:final count):
        showAppSnackBarOn(messenger, l10n.onlineMatchSkippedMany(count));
      case FeedStopped():
        showAppSnackBarOn(messenger, l10n.onlineMatchListStopped);
      case FeedOffline():
        showAppSnackBarOn(messenger, l10n.onlineOfflineTitle);
      case FeedNoPlayer():
        showAppSnackBarOn(messenger, l10n.onlineMatchNoPlayerTitle);
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
