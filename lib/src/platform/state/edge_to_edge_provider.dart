import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../data/edge_to_edge.dart' show resendOverlayStyle;

/// Asks the platform to draw under the system navigation bar and answers
/// whether it does (see `resolveEdgeToEdge`). Tests and non-Android builds
/// keep the default, which never does.
final edgeToEdgeResolverProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () async => false,
);

/// Whether the app draws under the Android navigation bar.
///
/// The window mode lives in the Activity, not in Dart: a new Activity (the app
/// opened again while the engine kept running for the audio service) starts
/// without it, and an engine started with no Activity cannot answer at all.
/// So [reapply] runs each time the app is resumed. False everywhere else and
/// in tests.
final edgeToEdgeProvider = NotifierProvider<EdgeToEdgeNotifier, bool>(
  EdgeToEdgeNotifier.new,
);

class EdgeToEdgeNotifier extends Notifier<bool> {
  EdgeToEdgeNotifier({this.initial = false});

  /// The answer found at startup.
  final bool initial;

  static final _log = Logger('EdgeToEdge');

  @override
  bool build() => initial;

  /// Applies the mode again, then sends the system bar style again (a new
  /// window has neither; see `resendOverlayStyle`). When the answer was not
  /// available before, turns this on. An answer of false never turns it off:
  /// the platform level does not change while the app runs, so false means the
  /// call failed.
  Future<void> reapply() async {
    try {
      final result = await ref.read(edgeToEdgeResolverProvider)();
      if (!ref.mounted) return;
      if (result && !state) state = true;
    } on Object catch (e, st) {
      _log.warning('edge-to-edge reapply failed', e, st);
    }
    if (ref.mounted) resendOverlayStyle();
  }
}
