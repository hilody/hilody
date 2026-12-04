import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_kind.dart';
import 'package:kanaru/src/plugins/state/install_ops.dart';
import 'package:kanaru/src/playback/domain/seek_bar_options.dart';
import 'package:kanaru/src/playback/domain/seek_bar_style.dart';
import 'package:kanaru/src/playback/domain/seek_style_choice.dart';
import 'package:kanaru/src/playback/domain/seek_style_tuning.dart';
import 'package:kanaru/src/screens/plugins/remove/remove_flow.dart';

import '../../../support/memory_settings_store.dart';
import '../support/failing_settings_store.dart';
import '../support/install_fixtures.dart';

const _id = 'plugin-00000000000000000000000000000001';
const _wanted = 'plugin:$_id';

final _preview = RemovePreview(
  installId: _id,
  name: 'Neon',
  author: 'someone',
  version: 2,
  kind: PluginKind.seekbar,
);

/// Runs [during] while the delete is in flight (an edit made meanwhile).
class _Ops extends FakeInstallOps {
  Future<void> Function()? during;

  @override
  Future<RemoveResult> remove(String installId) async {
    final result = await super.remove(installId);
    await during?.call();
    return result;
  }
}

Future<MemorySettingsStore> _store({
  MemorySettingsStore? into,
  String? style,
  String? star,
  bool tuned = true,
}) async {
  final store = into ?? MemorySettingsStore();
  if (style != null) await store.write(seekBarStyleSetting.key, style);
  if (star != null) await store.write(seekBarFallbackSetting.key, star);
  if (tuned) {
    await store.write(seekStyleTuningSetting.key, {
      _wanted: {'colour': 'mine'},
      'bars': {'density': WaveDensity.values.first.name},
    });
  }
  return store;
}

Future<_Ops> _pump(
  WidgetTester tester,
  MemorySettingsStore store, {
  void Function(bool done)? onDone,
}) async {
  final ops = _Ops()..preview = _preview;
  await pumpFlowHost(
    tester,
    ops: ops,
    settings: store,
    onTap: (c) async {
      final done = await removePluginFlow(c, ops, _id);
      onDone?.call(done);
    },
  );
  return ops;
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.text('Remove'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists only the package and no sentence when not in use', (
    tester,
  ) async {
    await _pump(tester, await _store(style: 'dots'));
    expect(
      find.text('The plugin’s package (declaration and images)'),
      findsOneWidget,
    );
    expect(find.text('The plugin’s code'), findsNothing);
    expect(find.text('Kept'), findsNothing);
    expect(find.textContaining('goes back'), findsNothing);
    expect(find.textContaining('ask again', findRichText: true), findsNothing);
  });

  for (final (name, style, star, sentence, toast) in [
    (
      'the chosen style',
      _wanted,
      null,
      'Seek bar goes back to Bars.',
      'Removed Neon. Seek bar goes back to Bars.',
    ),
    (
      'the ★ style',
      'dots',
      _wanted,
      '★ goes back to Flat bar.',
      'Removed Neon. ★ goes back to Flat bar.',
    ),
    (
      'both',
      _wanted,
      _wanted,
      'Seek bar goes back to Bars. ★ goes back to Flat bar.',
      'Removed Neon. Seek bar goes back to Bars. ★ goes back to Flat bar.',
    ),
  ]) {
    testWidgets('removing $name says it and resets the settings', (
      tester,
    ) async {
      final store = await _store(style: style, star: star ?? 'squiggle');
      await _pump(tester, store);
      expect(find.text(sentence), findsOneWidget);
      await _confirm(tester);
      expect(find.text(toast), findsOneWidget);
      expect(
        store.read(seekBarStyleSetting.key),
        style == _wanted ? 'bars' : 'dots',
      );
      expect(
        store.read(seekBarFallbackSetting.key),
        star == _wanted ? 'flat' : 'squiggle',
      );
      final tuning = SeekStyleTuning.fromJson(
        store.read(seekStyleTuningSetting.key),
      );
      expect(tuning.toJson().keys, ['bars']);
    });
  }

  testWidgets('cancel and a failed delete change nothing', (tester) async {
    final store = await _store(style: _wanted, star: _wanted);
    final ops = await _pump(tester, store);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(ops.removed, isEmpty);
    ops.removeResult = RemoveResult.failed;
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(find.text('Couldn’t remove Neon'), findsOneWidget);
    expect(store.read(seekBarStyleSetting.key), _wanted);
    expect(store.read(seekBarFallbackSetting.key), _wanted);
    expect(store.read(seekStyleTuningSetting.key), contains(_wanted));
  });

  testWidgets(
    'settings are read after the delete: an edit made meanwhile stays',
    (tester) async {
      final store = await _store(style: _wanted, star: 'flat');
      final ops = await _pump(tester, store);
      // The dialog said "Vạch", but the user picked another style while the
      // files were going: that choice is not overwritten.
      ops.during = () => store.write(seekBarStyleSetting.key, 'mirror');
      await _confirm(tester);
      expect(store.read(seekBarStyleSetting.key), 'mirror');
      expect(find.text('Removed Neon'), findsOneWidget);
    },
  );

  testWidgets('settings that began to name it meanwhile are reset', (
    tester,
  ) async {
    final store = await _store(style: 'dots', star: 'flat');
    final ops = await _pump(tester, store);
    expect(find.textContaining('goes back'), findsNothing);
    ops.during = () => store.write(seekBarStyleSetting.key, _wanted);
    await _confirm(tester);
    expect(store.read(seekBarStyleSetting.key), 'bars');
    expect(
      find.text('Removed Neon. Seek bar goes back to Bars.'),
      findsOneWidget,
    );
  });

  testWidgets('an edit of the ★ made while the style saves is kept', (
    tester,
  ) async {
    late FailingSettingsStore store;
    store = FailingSettingsStore(
      beforeWrite: (key, value) async {
        // Someone moves ★ to another style just as Vạch is being saved.
        if (key == seekBarStyleSetting.key && value == 'bars') {
          await store.write(seekBarFallbackSetting.key, 'squiggle');
        }
      },
    );
    await _store(into: store, style: _wanted, star: _wanted);
    await _pump(tester, store);
    await _confirm(tester);
    expect(store.read(seekBarStyleSetting.key), 'bars');
    expect(store.read(seekBarFallbackSetting.key), 'squiggle');
    expect(
      find.text('Removed Neon. Seek bar goes back to Bars.'),
      findsOneWidget,
    );
  });

  testWidgets('a style write that throws does not stop the rest, and the '
      'toast says only what was written', (tester) async {
    final store = FailingSettingsStore();
    await _store(into: store, style: _wanted, star: _wanted);
    store.failKey = seekBarStyleSetting.key;
    bool? done;
    await _pump(tester, store, onDone: (d) => done = d);
    await _confirm(tester);
    expect(done, isTrue);
    expect(store.read(seekBarStyleSetting.key), _wanted);
    expect(store.read(seekBarFallbackSetting.key), 'flat');
    final tuning = SeekStyleTuning.fromJson(
      store.read(seekStyleTuningSetting.key),
    );
    expect(tuning.toJson().keys, ['bars']);
    expect(find.text('Removed Neon. ★ goes back to Flat bar.'), findsOneWidget);
  });

  testWidgets('a plugin that was already gone is reset too', (tester) async {
    final store = await _store(style: _wanted, star: _wanted);
    final ops = await _pump(tester, store);
    ops.removeResult = RemoveResult.alreadyRemoved;
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await _confirm(tester);
    expect(store.read(seekBarStyleSetting.key), 'bars');
    expect(store.read(seekBarFallbackSetting.key), 'flat');
    expect(
      find.text(
        'Removed Neon. Seek bar goes back to Bars. ★ goes back to Flat bar.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the flow does not navigate and returns true when gone', (
    tester,
  ) async {
    bool? done;
    await _pump(tester, await _store(style: _wanted), onDone: (d) => done = d);
    await _confirm(tester);
    expect(done, isTrue);
    expect(find.text('go'), findsOneWidget);
  });

  test('wire values the test seeds are the real ones', () {
    expect(const PluginSeekStyle(_id).wire, _wanted);
    expect(const BuiltinSeekStyle(SeekBarStyle.bars).wire, 'bars');
  });
}
