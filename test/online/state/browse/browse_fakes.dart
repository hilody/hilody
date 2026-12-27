import 'dart:async';

import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/genre_list.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

/// One call the page made; the test answers it by hand.
class FakeCall<T> {
  FakeCall(
    this.kind,
    this.cancel, {
    this.script,
    this.next,
    bool ignoreCancel = false,
  }) {
    // A cancelled run answers "abandoned", like the real client. With
    // [ignoreCancel] it keeps running: a run that finishes just as it is
    // cancelled.
    if (!ignoreCancel) {
      cancel.listen(() {
        if (!_done.isCompleted) _done.complete(OnlineAbandoned<T>());
      });
    }
  }

  final String kind;
  final RunCancel cancel;
  final ScriptCall? script;
  final String? next;
  final _done = Completer<OnlineResult<T>>();

  Future<OnlineResult<T>> get future => _done.future;
  bool get answered => _done.isCompleted;

  void answer(OnlineResult<T> result) {
    if (!_done.isCompleted) _done.complete(result);
  }
}

/// The browse client of a test: every call waits for the test's answer.
class FakeBrowse implements OnlineBrowseClient {
  /// Calls made from now on ignore their cancel (see [FakeCall]).
  bool ignoreCancel = false;

  final calls = <FakeCall<Object?>>[];

  List<FakeCall<HomeRead>> get homes =>
      calls.whereType<FakeCall<HomeRead>>().toList();
  List<FakeCall<PageRead>> get pages => calls
      .whereType<FakeCall<PageRead>>()
      .where((c) => c.kind == 'page')
      .toList();
  List<FakeCall<PageRead>> get lazies => calls
      .whereType<FakeCall<PageRead>>()
      .where((c) => c.kind == 'lazy')
      .toList();

  /// The `genre` (list of genres) runs, in call order.
  List<FakeCall<GenreListRead>> get genreLists =>
      calls.whereType<FakeCall<GenreListRead>>().toList();

  /// The runs that were submitted and not answered.
  int get open => calls.where((c) => !c.answered).length;

  @override
  Future<OnlineResult<HomeRead>> home(
    DeclaredScripts scripts, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    final c = FakeCall<HomeRead>('home', cancel, ignoreCancel: ignoreCancel);
    calls.add(c);
    return c.future;
  }

  @override
  Future<OnlineResult<PageRead>> page(
    DeclaredScripts scripts,
    ScriptCall call, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    final c = FakeCall<PageRead>(
      'page',
      cancel,
      script: call,
      next: next,
      ignoreCancel: ignoreCancel,
    );
    calls.add(c);
    return c.future;
  }

  @override
  Future<OnlineResult<PageRead>> lazy(
    DeclaredScripts scripts,
    ScriptCall call, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    final c = FakeCall<PageRead>(
      'lazy',
      cancel,
      script: call,
      ignoreCancel: ignoreCancel,
    );
    calls.add(c);
    return c.future;
  }

  @override
  Future<OnlineResult<GenreListRead>> genres(
    DeclaredScripts scripts, {
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) {
    final c = FakeCall<GenreListRead>(
      'genres',
      cancel,
      ignoreCancel: ignoreCancel,
    );
    calls.add(c);
    return c.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
