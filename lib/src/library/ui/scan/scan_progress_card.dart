import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/scan_status.dart';
import '../../state/scan/scan_capabilities.dart';
import '../../state/scan_providers.dart';
import '../library_settings_links.dart';
import 'scan_card_state.dart';

final _log = Logger('library.scan_card');

/// Longest wait for the first scan status after "Try again".
const scanRetryWait = Duration(seconds: 10);

/// The library scan card at the top of Home: progress while tags and covers
/// are read, then a short summary that hides itself. Shows nothing while the
/// status is loading, failed to load, idle, listing or stale. A failed scan
/// shows its own card with "Try again" and stays until a scan succeeds.
class ScanProgressCard extends ConsumerStatefulWidget {
  const ScanProgressCard({super.key, this.now = DateTime.now});

  /// The clock for the freshness check; tests pass their own.
  final DateTime Function() now;

  @override
  ConsumerState<ScanProgressCard> createState() => _ScanProgressCardState();
}

class _ScanProgressCardState extends ConsumerState<ScanProgressCard> {
  Timer? _hideTimer;

  /// The announcement the timer was started for, and the one already hidden.
  ScanFinished? _timed, _hidden;

  /// The user pressed Try again and the status has not caught up: the card
  /// shows the scanning state meanwhile, until the next status that is not a
  /// running scan without a total.
  bool _retrying = false;

  /// Ends the retry wait when no status at all follows the tap.
  Timer? _retryTimer;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      scanStatusProvider,
      (_, next) => _track(next.value),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  /// Whether the scan that just finished was asked for by a caller.
  bool _announceEmpty() {
    final Object commands = ref.read(libraryScanCommandsProvider);
    return commands is ScanOrigin && commands.lastFinishWasRequested;
  }

  /// Starts the hide timer once per announcement.
  void _track(ScanStatus? status) {
    if (_retrying) {
      _retryTimer?.cancel();
      // Every status after the tap ends the wait, except a running scan that
      // has no total yet (listing).
      final waiting = status is ScanRunning && status.total == 0;
      if (!waiting) {
        _retrying = false;
        if (mounted) setState(() {});
      }
    }
    final now = widget.now();
    final finished = finishedOf(
      scanCardStateOf(status, now, announceEmpty: _announceEmpty()),
    );
    if (finished == null || identical(finished, _timed)) return;
    _hideTimer?.cancel();
    _timed = finished;
    final left = scanSummaryFreshness - now.difference(finished.at);
    final wait = left < scanSummaryVisible ? left : scanSummaryVisible;
    _hideTimer = Timer(wait, () {
      if (!mounted) return;
      setState(() => _hidden = finished);
    });
  }

  void _retry() {
    setState(() => _retrying = true);
    // A request the scanner drops publishes nothing: offer the retry again.
    _retryTimer?.cancel();
    _retryTimer = Timer(scanRetryWait, _endRetry);
    unawaited(
      ref.read(libraryScanCommandsProvider).rescan().catchError((Object e) {
        _log.warning('rescan failed: ${e.runtimeType}');
        _endRetry();
      }),
    );
  }

  void _endRetry() {
    _retryTimer?.cancel();
    if (mounted && _retrying) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(scanStatusProvider).value;
    var state = scanCardStateOf(
      status,
      widget.now(),
      announceEmpty: _announceEmpty(),
    );
    if (_retrying && (state is ScanCardHidden || state is ScanCardFailed)) {
      state = const ScanCardStarting();
    }
    final l10n = AppLocalizations.of(context);
    final Widget card;
    switch (state) {
      case ScanCardHidden():
        return const SizedBox.shrink();
      case ScanCardStarting():
        card = ProgressNoticeCard(
          icon: KIcons.rescan,
          title: Text(l10n.scanHomeScanning),
        );
      case ScanCardProgress(:final done, :final total, :final progress):
        card = ProgressNoticeCard(
          icon: KIcons.rescan,
          title: Text(l10n.scanHomeScanning),
          subtitle: Text(l10n.scanHomeProgress(done, total)),
          progress: progress,
        );
      case ScanCardAdded(
        :final finished,
        :final added,
        :final albums,
        :final artists,
      ):
        if (identical(finished, _hidden)) return const SizedBox.shrink();
        card = ProgressNoticeCard(
          icon: KIcons.select,
          title: Text(l10n.scanHomeAdded(added)),
          subtitle: Text(l10n.scanHomeAddedDetail(albums, artists)),
          showBar: false,
        );
      case ScanCardNoTracks(:final finished):
        if (identical(finished, _hidden)) return const SizedBox.shrink();
        card = ProgressNoticeCard(
          icon: KIcons.folderOff,
          title: Text(l10n.scanHomeNoTracks),
          subtitle: Text(l10n.scanHomeNoTracksDetail),
          showBar: false,
          actions: [
            TextButton(
              onPressed: () => openLibrarySettings(context, folders: true),
              child: Text(l10n.scanHomeChangeFolders),
            ),
          ],
        );
      case ScanCardFailed():
        card = ProgressNoticeCard(
          icon: KIcons.errorCircle,
          tone: ProgressNoticeTone.error,
          title: Text(l10n.scanHomeFailed),
          subtitle: Text(l10n.scanHomeFailedDetail),
          showBar: false,
          actions: [KErrorAction(label: l10n.scanHomeRetry, onPressed: _retry)],
        );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x3),
      child: card,
    );
  }
}
