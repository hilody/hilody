import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/stream_proxy/playthrough.dart' as core;
import '../../../playback/domain/remote_origin.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/stream_answer.dart';
import 'answer_validity.dart' show expired, earlyDue;
import 'hls/hls_open.dart' show HlsFlat;
import 'hls/hls_segment_store.dart';
import 'stream_refresh.dart';

export '../../../playback/data/stream_proxy/playthrough.dart' hide Playthrough;

/// State owned only by a resolved plugin stream.
class Playthrough extends core.Playthrough {
  Playthrough({
    required super.url,
    required this.installId,
    required super.gen,
    required super.itemId,
    required super.limits,
    required super.clock,
    required void Function(Playthrough, int, RemoteFailure) onCut,
    required void Function(Playthrough) onEnded,
  }) : super(
         origin: PluginOrigin(installId),
         onCut: (p, offset, failure) =>
             onCut(p as Playthrough, offset, failure),
         onEnded: (p) => onEnded(p as Playthrough),
       );

  final String installId;

  /// Served from the complete stored copy of the song, with no answer of the
  /// plugin.
  bool fromStore = false;

  /// Opened again because the stored copy failed.
  bool reload = false;

  final run = RunCancel();
  StreamAnswer? answer;
  @override
  StreamRefresh? refresh;
  HlsFlat? hls;
  SegmentStore? segments;

  @override
  void cancelWork() {
    run.cancel();
    super.cancelWork();
  }

  @override
  void disposeSource() => segments?.dispose();

  @override
  void refreshEarly(DateTime now) {
    final renewal = refresh;
    final current = answer;
    if (renewal == null ||
        current == null ||
        expired(current, now) ||
        !earlyDue(validUntil, now)) {
      return;
    }
    unawaited(
      renewal
          .refresh(
            RefreshCause.early,
            deadline: now.add(limits.resolveDeadline + limits.refreshReserve),
          )
          .then(
            (r) =>
                Logger('online.proxy')
                    .fine('refresh early ${r.runtimeType} ($installId)'),
          ),
    );
  }
}

/// HLS bodies inherit the shared body lifecycle with a plugin playthrough.
extension HlsPlayback on core.Playthrough {
  HlsFlat? get hls => (this as Playthrough).hls;
  SegmentStore? get segments => (this as Playthrough).segments;
}
