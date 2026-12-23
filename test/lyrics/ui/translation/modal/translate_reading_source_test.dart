import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/reading/reading_prefs_store.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import 'translate_reading_host.dart';

const _reset = 'Use the default for this song';
const _hint =
    'Choose a plugin to transliterate this song. Until then the lyrics use '
    'on-device transliteration.';
const _scope = 'Default for every song';
const _refused = 'Could not save transliteration choice';

class _Store extends ReadingPrefsStore {
  _Store(super.db);

  bool refuse = false;
  Completer<void>? gate;

  @override
  Future<bool> update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride current) change, {
    required int now,
  }) async {
    if (refuse) return false;
    await gate?.future;
    return super.update(id, change, now: now);
  }
}

void main() {
  late ReadingRig rig;
  setUp(() async => rig = await ReadingRig.create());
  tearDown(() => rig.db.close());

  Future<List<TrackReadingPref>> rows() =>
      rig.db.select(rig.db.trackReadingPrefs).get();

  testWidgets('tapping the AI source stays and shows the plugins', (
    tester,
  ) async {
    final h = rig.host();
    await h.open(tester);
    await rig.tap(tester, h, find.text('Automatic'));
    await rig.tap(tester, h, find.text('AI plugin'));
    expect(find.text('Transliteration source'), findsOneWidget);
    expect(find.text(_hint), findsOneWidget);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('Claude'), findsOneWidget);
    expect((await rows()).single.source, 'aiPlugin');
    await rig.tap(tester, h, find.text('Add an AI plugin'));
    expect(h.location, '/settings/plugins?kind=translate');
    await rig.unmount(tester);
  });

  testWidgets('a plugin is written with the source and the page closes; '
      'the other song keeps its own', (tester) async {
    final h = rig.host();
    await h.open(tester);
    await rig.tap(tester, h, find.text('Automatic'));
    await rig.tap(tester, h, find.text('AI plugin'));
    await rig.tap(tester, h, find.text('Claude'));
    expect(find.text('Transliteration source'), findsNothing);
    final row = (await rows()).single;
    expect(row.trackId, trackOne.value);
    expect(row.source, 'aiPlugin');
    expect((row.aiPlugin, row.aiPluginInstalledAt), ('claude', 9));
    await rig.unmount(tester);
  });

  testWidgets('the plugin in use closes without a write; reset clears both', (
    tester,
  ) async {
    final h = rig.host();
    await rig.useAi(h, gemini);
    await h.open(tester);
    await rig.tap(tester, h, find.text(_scope));
    expect(find.text(_hint), findsNothing);
    expect(find.text(_reset), findsNothing);
    await rig.tap(tester, h, find.text('Gemini').last);
    expect(find.text('Transliteration source'), findsNothing);
    expect(await rows(), isEmpty);

    await rig.tap(tester, h, find.text(_scope));
    await rig.tap(tester, h, find.text('Claude'));
    await rig.tap(tester, h, find.textContaining('This song only'));
    expect(find.text('Back to Gemini'), findsOneWidget);
    await rig.tap(tester, h, find.text(_reset));
    expect(await rows(), isEmpty);
    await rig.unmount(tester);
  });

  testWidgets('a refused write of a plugin keeps the page and says so', (
    tester,
  ) async {
    final store = _Store(rig.db);
    final h = rig.host(store: store);
    await rig.useAi(h, gemini);
    await h.open(tester);
    await rig.tap(tester, h, find.text(_scope));
    store.refuse = true;
    await rig.tap(tester, h, find.text('Claude'));
    expect(find.text('Transliteration source'), findsOneWidget);
    expect(find.text(_refused), findsOneWidget);
    await rig.unmount(tester);
  });

  testWidgets('closing while a plugin is written closes only the page', (
    tester,
  ) async {
    final store = _Store(rig.db);
    final h = rig.host(store: store);
    await rig.useAi(h, gemini);
    await h.open(tester);
    await rig.tap(tester, h, find.text(_scope));
    store.gate = Completer<void>();
    await rig.tap(tester, h, find.text('Claude'));
    await h.esc(tester);
    store.gate!.complete();
    await h.settle(tester);
    expect(find.text('Transliteration source'), findsNothing);
    expect(find.text('Translate lyrics'), findsOneWidget);
    await rig.unmount(tester);
  });
}
