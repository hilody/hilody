import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/ai_skill_providers.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';

import '../../../database/support/test_db.dart';
import '../support/settings_host.dart';

/// The test font is far wider than the bundled one: widths are judged with the
/// real face.
Future<void> loadAppFont() async {
  final loader = FontLoader('Nunito');
  for (final f in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// A real skill store over an in-memory database, for the pages that read it.
/// [open] the database in the test body; the pumped app holds [overrides].
class SkillDb {
  SkillDb() : db = openTestDb() {
    addTearDown(db.close);
  }

  final AppDatabase db;

  List<Override> get overrides => [appDatabaseProvider.overrideWithValue(db)];

  /// Through the store: a stored skill can be broken (an app update drops a
  /// variable), which the user's own save refuses.
  Future<String> add(
    String name, {
    String description = '',
    String instructions = 'Do it.',
    List<String>? tools,
  }) async {
    final container = ProviderContainer(overrides: overrides);
    final written = await container.read(aiSkillStoreProvider).insert((
      name: name,
      description: description,
      instructions: instructions,
      tools: tools,
    ));
    container.dispose();
    return (written as SkillWritten).id;
  }

  /// What the app of [harness] has stored.
  Future<List<AiSkill>> stored(SettingsHarness harness) =>
      harness.container.read(aiSkillStoreProvider).all();
}

/// The real actions, each waiting for [gate]; with [fail] they then break as a
/// broken database does.
class GatedOps implements SkillOps {
  GatedOps(this.real, this.gate, {this.fail = false});

  final SkillOps real;
  final Completer<void> gate;
  final bool fail;

  Future<T> _run<T>(Future<T> Function() action) async {
    await gate.future;
    if (fail) throw StateError('disk');
    return action();
  }

  @override
  Future<SkillWrite> create(SkillDraft draft) => _run(() => real.create(draft));

  @override
  Future<SkillWrite> edit(
    String id,
    SkillDraft draft, {
    required int expectedUpdatedAt,
  }) => _run(() => real.edit(id, draft, expectedUpdatedAt: expectedUpdatedAt));

  @override
  Future<SkillWrite> delete(String id, {required int expectedUpdatedAt}) =>
      _run(() => real.delete(id, expectedUpdatedAt: expectedUpdatedAt));

  @override
  Future<bool> toggleSlash(String id, {required bool show}) =>
      _run(() => real.toggleSlash(id, show: show));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
