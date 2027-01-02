import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/chat_core.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/driver_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/review/plugin_review.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/plugin_review_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/plugins/domain/facts/package_facts.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../support/stand_in_chat_core.dart';
import 'chat_harness.dart';

/// A chat engine with a review that runs its turns on the stand-in driver.
class _Core extends StandInChatCore {
  late final reviews = _Reviews(this);

  @override
  PluginReviewCore get pluginReview => reviews;
}

class _Reviews extends PluginReviewCore {
  _Reviews(this.chat);

  final _Core chat;
  Object? failure;
  var starts = 0;
  late LoopStore store;
  late ModelRoundRunner runner;
  late LoopEnvironment env;

  @override
  PluginReviewSession start({
    required ReviewSubject subject,
    required String language,
    required int conversationId,
    required LoopStore store,
    required ModelRoundRunner runner,
    required LoopEnvironment env,
    void Function(Object error, StackTrace stack)? onInternalError,
  }) {
    starts++;
    final failure = this.failure;
    if (failure != null) throw failure;
    this.store = store;
    this.runner = runner;
    this.env = env;
    return _Session(
      chat.driver(
        conversationId: conversationId,
        store: store,
        runner: runner,
        env: env,
      ),
    );
  }
}

class _Session extends PluginReviewSession {
  _Session(this.driver);

  @override
  final ChatDriver driver;

  @override
  List<AiPart> opening(String question) => [TextPart(question)];

  @override
  List<AiPart>? readOn(String question) => null;

  @override
  ReviewAnswer read(AiMessage answer) => const ReviewAnswer(
    inForm: false,
    filesRead: 0,
    filesTotal: 0,
    bytesRead: 0,
    bytesTotal: 0,
    turnsRead: 0,
    turnsLeft: 0,
  );
}

class _Db extends AppDatabase {
  _Db() : super(NativeDatabase.memory(setup: configureConnection));

  var closed = false;

  @override
  Future<void> close() {
    closed = true;
    return super.close();
  }
}

const _subject = ReviewSubject(
  installId: 'subject',
  name: 'Demo',
  version: 1,
  package: (manifestText: '{}', scripts: {}),
  facts: PackageFacts(
    hosts: {},
    apis: {},
    fileCount: 1,
    bytes: 2,
    hardToRead: false,
    aiNotes: [],
  ),
);

void main() {
  late ChatHarness c;
  late _Core core;
  late List<_Db> dbs;
  void Function()? onDatabase;

  setUp(() async {
    core = _Core();
    dbs = [];
    onDatabase = null;
    c = await ChatHarness.create(
      core: core,
      more: [
        reviewDatabaseProvider.overrideWithValue(() {
          final db = _Db();
          dbs.add(db);
          onDatabase?.call();
          return db;
        }),
      ],
    );
  });
  tearDown(() => c.dispose());

  Future<PluginReview> open() async {
    final row = await c.container
        .read(pluginRowsProvider)
        .liveById(c.installId);
    return c.container
        .read(pluginReviewsProvider)
        .open(subject: _subject, language: 'vi', chatPlugin: row!)!;
  }

  Future<int> realRows() async =>
      (await c.h.db.select(c.h.db.aiConversations).get()).length +
      (await c.h.db.select(c.h.db.aiMessages).get()).length;

  test(
    'a review runs on its own store, with no tools or instructions',
    () async {
      final review = await open();
      final opened = (await review.opened)!;

      final env = core.reviews.env;
      expect(env.registry.all, isEmpty);
      final settings = await env.settings();
      expect(settings.instructions, isEmpty);
      expect(AiToolGroup.values.every(settings.groupEnabled), isTrue);
      final conversation = await opened.store.conversation(
        opened.conversationId,
      );
      expect((await env.plugin(conversation!))?.installId, c.installId);

      final sent = await opened.session.driver.send(
        opened.session.opening('q'),
      );
      expect(sent, isA<DriverStarted>());
      expect(await core.reviews.store.history(conversation.id), hasLength(1));
      expect(await realRows(), 0);
      await review.close();
    },
  );

  test(
    'a Stop of a review does not block the chat of the same number',
    () async {
      final review = await open();
      final id = (await review.opened)!.conversationId;

      core.reviews.env.stopDebt.mark(id);

      expect(c.container.read(aiStopDebtProvider).hasDebt(id), isFalse);
      expect(
        core.reviews.env.detachedWrites,
        isNot(same(c.container.read(aiDetachedWritesProvider))),
      );
      await review.close();
    },
  );

  test('closing mid-turn cancels the run, then closes the driver', () async {
    final review = await open();
    final opened = (await review.opened)!;
    final conversation = await opened.store.conversation(opened.conversationId);
    c.engine.rounds.add(const ScriptedRound(untilCancelled: true));
    late Future<RunOutcome> run;
    core.onSend = (_) => run = core.reviews.runner.run(
      ModelRoundRequest(conversation: conversation!, input: const {}),
      onDelta: (_) {},
    );
    // As the real driver does: a Stop cancels the run and ends the turn.
    core.onStop = (_) async {
      core.reviews.runner.cancel();
      await run;
    };
    await opened.session.driver.send([const TextPart('q')]);

    await review.close().timeout(const Duration(seconds: 5));

    expect(await run, isA<RunCancelled>());
    expect(core.log, containsAllInOrder(['stop 1', 'dispose 1', 'disposed 1']));
    expect(await realRows(), 0);
  });

  test('the database closes only after the driver has', () async {
    final review = await open();
    await review.opened;
    final db = dbs.single;
    final hold = core.holdDispose = Completer<void>();

    final closing = review.close();
    await pumpEventQueue();
    expect(db.closed, isFalse);
    hold.complete();
    await closing;
    expect(db.closed, isTrue);
  });

  test(
    'closing while it opens starts nothing and leaves nothing open',
    () async {
      late final PluginReview review;
      onDatabase = () => unawaited(review.close());
      review = await open();

      expect(await review.opened, isNull);
      await review.close();

      expect(dbs.single.closed, isTrue);
      expect(core.reviews.starts, 0);
    },
  );

  test('an engine that fails to start leaves no database open', () async {
    core.reviews.failure = StateError('no');
    final review = await open();

    await expectLater(review.opened, throwsStateError);

    expect(dbs.single.closed, isTrue);
    await review.close();
  });

  test('an engine without a review opens none', () async {
    final plain = await ChatHarness.create();
    addTearDown(plain.dispose);
    final row = await plain.container
        .read(pluginRowsProvider)
        .liveById(plain.installId);

    expect(
      plain.container
          .read(pluginReviewsProvider)
          .open(subject: _subject, language: 'vi', chatPlugin: row!),
      isNull,
    );
  });
}
