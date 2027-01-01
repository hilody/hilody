import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_pauses.dart';
import 'package:hilody/src/plugins/data/run/plugin_runner.dart';
import 'package:hilody/src/plugins/data/run/run_admission.dart';
import 'package:hilody/src/plugins/data/run/run_log_recorder.dart';
import 'package:hilody/src/plugins/data/run/run_setup.dart';
import 'package:hilody/src/plugins/data/run/stream_fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/stream_table.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_storage_store.dart';
import 'package:hilody/src/plugins/domain/install/install_id.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';

import 'stream_runner_support.dart';

import '../../data/install_test_support.dart';
import 'fake_plugin_engine.dart';
import '../../domain/plugin_test_support.dart';
import '../../fixtures/zip_builders.dart';

/// The install id of the demo lyrics plugin of the test packages.
final demoPluginId = fileInstallId('Demo', 'someone');

/// A handler that records the requests and answers [answer] (default: 200).
class RecordingFetchHandler implements PluginFetchHandler {
  RecordingFetchHandler([this.answer]);

  Future<EngineFetchResponse> Function(
    EngineFetchRequest request,
    JobContext context,
  )?
  answer;
  final seen = <(EngineFetchRequest, JobContext)>[];

  @override
  Future<EngineFetchResponse> handle(
    EngineFetchRequest request,
    JobContext context,
  ) async {
    seen.add((request, context));
    return answer?.call(request, context) ??
        EngineFetchResponse(
          outcome: EngineFetchOutcome.ok,
          status: 200,
          body: Uint8List(0),
        );
  }
}

/// A runner over [h]'s database, folders and run gate with a fake engine.
class RunnerHarness {
  RunnerHarness(
    this.h, {
    FakePluginEngine? engine,
    RecordingFetchHandler? handler,
    PluginFetchHandler? fetchHandler,
    Duration spacing = Duration.zero,
    Duration grace = const Duration(milliseconds: 80),
    int slots = 4,
    int reserved = 0,
    PluginConfigStore? config,
    PluginStorageStore? storage,
    DateTime Function()? clock,
    StreamFetchHandler? streamHandler,
    RunAdmission? streamAdmission,
    Duration streamWait = const Duration(seconds: 10),
    Duration urgentWait = const Duration(seconds: 5),
    Duration settle = const Duration(milliseconds: 50),
    SessionHostOf? sessionHostOf,
  }) : engine = engine ?? FakePluginEngine(),
       handler = handler ?? RecordingFetchHandler(),
       pauses = PluginPauses(),
       admission = RunAdmission(slots: slots, reserved: reserved),
       streamAdmission = streamAdmission ?? RunAdmission(slots: 1) {
    runner = PluginRunner(
      engine: this.engine,
      handler: fetchHandler ?? this.handler,
      gate: h.runGate,
      pauses: pauses,
      rows: h.rows,
      files: h.files,
      config: config ?? h.config,
      storage: storage ?? h.storage,
      recorder: RunLogRecorder(
        log: h.logs,
        rows: h.rows,
        config: config ?? h.config,
        storage: storage ?? h.storage,
        clock: clock,
      ),
      admission: admission,
      streamAdmission: this.streamAdmission,
      streamHandler: streamHandler ?? FakeStreamHandler(),
      streamTables: (cancel) {
        final table = StreamTable(cancel);
        tables.add(table);
        return table;
      },
      streamWait: streamWait,
      urgentWait: urgentWait,
      settle: settle,
      spacing: spacing,
      grace: grace,
      sessionHostOf: sessionHostOf,
    );
  }

  final InstallHarness h;
  final FakePluginEngine engine;
  final RecordingFetchHandler handler;
  final PluginPauses pauses;
  final RunAdmission admission;
  final RunAdmission streamAdmission;

  /// The stream table of every streaming dispatch, in order.
  final tables = <StreamTable>[];
  late final PluginRunner runner;

  void dispose() => pauses.dispose();

  /// Installs the demo plugin from a file zip made from [manifest].
  Future<void> install({
    Map<String, Object?>? manifest,
    Map<String, Object> extra = const {},
  }) async {
    final held = await h.prepareFile(
      validZip(manifest: manifest ?? validManifest(), extra: extra),
    );
    final result = await h.actions.installer.install(held.token);
    if (result is! Installed) throw StateError('install failed: $result');
  }
}

PluginRunRequest runRequest({
  String? installId,
  String script = 'lyrics.search',
  Object? input = const {'title': 'x'},
  Duration timeout = const Duration(seconds: 30),
  Map<String, String> configAppend = const {},
  Set<PluginKind> kinds = const {},
  StreamOptions? stream,
  bool persistStorage = true,
  bool urgent = false,
  bool forPlayback = false,
  bool pausesOnRateLimit = true,
  bool logText = true,
  bool logInput = true,
  bool Function()? stillWanted,
}) => PluginRunRequest(
  installId: installId ?? demoPluginId,
  script: script,
  input: input,
  timeout: timeout,
  configAppend: configAppend,
  kinds: kinds,
  stream: stream,
  persistStorage: persistStorage,
  urgent: urgent,
  forPlayback: forPlayback,
  pausesOnRateLimit: pausesOnRateLimit,
  logText: logText,
  logInput: logInput,
  stillWanted: stillWanted,
);
