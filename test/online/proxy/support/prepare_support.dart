import 'dart:async';
import 'dart:convert';

import 'package:kanaru/src/online/data/proxy/prepare_flow.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';
import 'package:kanaru/src/plugins/domain/run/run_request.dart';

import 'proxy_world.dart';

/// The item id a `stream` request asks for.
String itemOf(PluginRunRequest r) => (r.input as Map)['id'] as String;

extension PrepareWorld on ProxyWorld {
  /// `prepare` of [u], awaited.
  Future<void> prepare(Uri u) => PrepareFlow(playthroughs).run(u);

  /// The `stream` requests of [item], in order.
  List<PluginRunRequest> runsOf(String item) => [
    for (final c in runner.calls)
      if (c.script == 'stream' && itemOf(c) == item) c,
  ];

  /// The first run of each item in [held] never answers by itself (only a
  /// cancel or the returned completer ends it); every other run answers.
  Map<String, Completer<RunOutcome>> hold(Set<String> held) {
    final gates = {for (final i in held) i: Completer<RunOutcome>()};
    final taken = <String>{};
    runner.on(installId, 'stream', (req, _) {
      final gate = gates[itemOf(req)];
      if (gate != null && taken.add(itemOf(req))) return gate.future;
      return RunOk(jsonEncode({'url': streamUrl, 'mimeType': 'audio/mpeg'}));
    });
    return gates;
  }
}
