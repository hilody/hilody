import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/database.dart';
import '../../plugins/domain/install/held_package.dart';
import '../../plugins/state/plugin_facts_provider.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../data/chat_turn_runner.dart';
import '../data/conversation_store.dart';
import '../data/loop_store_adapter.dart';
import '../data/review_database.dart';
import '../domain/permission.dart';
import '../domain/review/plugin_review.dart';
import 'chat_core_provider.dart';
import 'chat_session_env.dart';

final _log = Logger('ai.review');

/// Makes the database one review lives in; tests watch it.
final reviewDatabaseProvider = Provider<AppDatabase Function()>(
  (ref) => openReviewDatabase,
);

/// The review subject of a package the user is about to install; null when it
/// cannot be read.
final heldReviewSubjectProvider = FutureProvider.autoDispose
    .family<ReviewSubject?, HeldPackage>((ref, held) async {
      final view = await ref.watch(heldFactsProvider(held).future);
      final manifest = held.package.manifest;
      return _subject(
        view,
        installId: held.installId,
        name: manifest.name,
        version: manifest.version,
      );
    });

/// The review subject of an installed plugin; null when it cannot be read.
final installedReviewSubjectProvider = FutureProvider.autoDispose
    .family<ReviewSubject?, PluginRow>((ref, row) async {
      final view = await ref.watch(installedFactsProvider(row).future);
      return _subject(
        view,
        installId: row.installId,
        name: row.name,
        version: row.version,
      );
    });

ReviewSubject? _subject(
  PackageFactsView? view, {
  required String installId,
  required String name,
  required int version,
}) {
  final package = view?.package;
  if (view == null || package == null) return null;
  return ReviewSubject(
    installId: installId,
    name: name,
    version: version,
    sha256: view.sha256,
    package: package,
    facts: view.facts,
    installed: view.installed,
    changes: view.changes,
  );
}

/// Opens plugin reviews.
class PluginReviews {
  PluginReviews(this._ref);

  final Ref _ref;

  /// A review of [subject] by the AI of [chatPlugin]; null in a build that
  /// has no review. The caller closes it.
  PluginReview? open({
    required ReviewSubject subject,
    required String language,
    required PluginRow chatPlugin,
  }) {
    final core = _ref.read(chatCoreProvider)?.pluginReview;
    if (core == null) return null;
    return PluginReview._(_ref, core, subject, language, chatPlugin);
  }
}

final pluginReviewsProvider = Provider<PluginReviews>(PluginReviews.new);

/// A review once it is ready for its first message.
typedef OpenedReview = ({
  PluginReviewSession session,
  ConversationStore store,
  int conversationId,
});

/// One review, with a conversation and a database of its own.
class PluginReview {
  PluginReview._(
    this._ref,
    PluginReviewCore core,
    ReviewSubject subject,
    String language,
    PluginRow chatPlugin,
  ) {
    opened = _open(core, subject, language, chatPlugin);
    // Who awaits [opened] gets the error; nobody has to.
    opened.ignore();
  }

  final Ref _ref;
  AppDatabase? _db;
  ConversationStore? _store;
  PluginReviewSession? _session;
  Future<void>? _closing;
  bool _closed = false;

  /// Null when the review was closed before it was ready.
  late final Future<OpenedReview?> opened;

  /// Stops the turn, waits for the driver to close, then drops the database.
  Future<void> close() {
    _closed = true;
    return _closing ??= _close();
  }

  Future<OpenedReview?> _open(
    PluginReviewCore core,
    ReviewSubject subject,
    String language,
    PluginRow chatPlugin,
  ) async {
    try {
      final model = await pluginDefaultModel(_ref, chatPlugin.installId);
      if (_closed) return null;
      final db = _db = _ref.read(reviewDatabaseProvider)();
      final store = _store = ConversationStore(db);
      final conversation = await store.create(
        title: '',
        permission: AiPermission.readOnly,
        installId: chatPlugin.installId,
        installGeneration: chatPlugin.installedAt,
        model: model,
      );
      if (_closed) return null;
      final session = _session = core.start(
        subject: subject,
        language: language,
        conversationId: conversation.id,
        store: LoopStoreAdapter(store),
        runner: ChatTurnRunner(
          runner: _ref.read(pluginRunnerProvider),
          idleTimeout: (installId) => pluginIdleTimeout(_ref, installId),
        ),
        env: ReviewEnvironment(_ref),
        onInternalError: (e, s) =>
            _log.warning('review loop failure: ${e.runtimeType}', e, s),
      );
      return (session: session, store: store, conversationId: conversation.id);
    } on Object {
      await _release();
      rethrow;
    }
  }

  Future<void> _close() async {
    try {
      await opened;
    } on Object {
      // Reported to whoever awaits [opened].
    }
    await _release();
  }

  Future<void> _release() async {
    final driver = _session?.driver;
    final store = _store;
    final db = _db;
    _session = null;
    _store = null;
    _db = null;
    try {
      // `dispose` waits for the turn in flight: stop it first.
      await driver?.stop();
    } finally {
      try {
        await driver?.dispose();
      } finally {
        store?.dispose();
        await db?.close();
      }
    }
  }
}
