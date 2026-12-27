import '../../../plugins/data/run/run_cancel.dart';
import '../../data/run/online_browse_client.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/failure/online_failure.dart';

/// Runs the plugin script that answers a detail page of [kind]: `album`,
/// `playlist` or `artist`. The one place that maps a kind to its script.
///
/// Throws [ArgumentError] at once (not through the future) for any other kind,
/// so a caller can refuse a bad kind before a run starts.
Future<OnlineResult<DetailRead>> detailRun(
  OnlineBrowseClient client,
  DeclaredScripts scripts,
  OnlineCardKind kind,
  String id, {
  String? next,
  String? albumTitle,
  required RunCancel cancel,
}) => switch (kind) {
  OnlineCardKind.album => client.album(
    scripts,
    id,
    next: next,
    albumTitle: albumTitle,
    cancel: cancel,
    aiOptions: null,
  ),
  OnlineCardKind.playlist => client.playlist(
    scripts,
    id,
    next: next,
    cancel: cancel,
    aiOptions: null,
  ),
  OnlineCardKind.artist => client.artist(
    scripts,
    id,
    next: next,
    cancel: cancel,
    aiOptions: null,
  ),
  _ => throw ArgumentError('no detail page for ${kind.name}'),
};
