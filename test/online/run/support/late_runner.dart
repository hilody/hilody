import 'dart:async';

import 'package:kanaru/src/plugins/data/run/plugin_runner.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:kanaru/src/plugins/domain/run/run_request.dart';

/// A `PluginRunner` whose runs the test ends by hand, and that ignores the
/// turn token: the real runner decides a run's outcome (and whether storage
/// is written) one step after the token fires, so a run can finish with its
/// own result on the very tick it is cut. Records every request, the token
/// each run got, and a storage write for each run that ended `RunOk`.
class LateRunner implements PluginRunner {
  @override
  Future<void> get lastRejectionLogged => Future.value();

  @override
  Duration get spacing => Duration.zero;

  @override
  Duration get grace => Duration.zero;

  final calls = <PluginRunRequest>[];
  final tokens = <RunCancel?>[];

  /// The script of each run that ended `RunOk` (its storage was written).
  final storageWrites = <String>[];
  final _open = <Completer<RunOutcome>>[];

  int callsOf(String script) => calls.where((c) => c.script == script).length;

  /// Ends the run that was started as call number [index] with [outcome].
  void finish(int index, RunOutcome outcome) => _open[index].complete(outcome);

  @override
  Future<RunOutcome> run(PluginRunRequest request, {RunCancel? cancel}) async {
    calls.add(request);
    tokens.add(cancel);
    final done = Completer<RunOutcome>();
    _open.add(done);
    final outcome = await done.future;
    if (outcome is RunOk) storageWrites.add(request.script);
    return outcome;
  }

  @override
  void reportRejectedOutput(String installId, String script, String reason) {}

  @override
  void reportProxyFailure(
    String installId, {
    required String kind,
    required String message,
  }) {}
}
