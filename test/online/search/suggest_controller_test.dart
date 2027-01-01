import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/suggest_controller.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import 'search_test_support.dart';

RunOk names(List<String> n) => RunOk(jsonEncode(n));

const _step = Duration(milliseconds: 50);
const _wait = suggestDebounce;

void main() {
  late FakePluginRunner runner;

  ProviderContainer open({bool autocomplete = true}) => containerOver(
    runner,
    overrides: [
      onlineCapabilitiesProvider(install)
          .overrideWithValue(OnlineCapabilities(autocomplete: autocomplete)),
    ],
  );

  setUp(() => runner = FakePluginRunner());

  SuggestController ctl(ProviderContainer c) =>
      c.read(suggestControllerProvider(install).notifier);
  List<String> shown(ProviderContainer c) =>
      c.read(suggestControllerProvider(install));

  testWidgets('one run for a burst of typing, after 250 ms of quiet', (
    tester,
  ) async {
    runner.answer(install, 'music.suggest', names(['Blinding Lights']));
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('b');
    await tester.pump(_step);
    ctl(c).typed('bl');
    await tester.pump(_step);
    ctl(c).typed('bli');
    await tester.pump(_wait - const Duration(milliseconds: 1));
    expect(runner.callsOf(install, 'music.suggest'), 0);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    expect(runner.callsOf(install, 'music.suggest'), 1);
    expect(shown(c), ['Blinding Lights']);
  });

  testWidgets('a pasted link asks the plugin for nothing', (tester) async {
    runner.answer(install, 'music.suggest', names(['Blinding Lights']));
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed(' HTTPS://youtu.be/x');
    await tester.pump(_wait * 2);
    await tester.pump();
    expect(runner.callsOf(install, 'music.suggest'), 0);
    expect(shown(c), isEmpty);
  });

  testWidgets('a newer text supersedes a run in flight', (tester) async {
    final first = Completer<RunOutcome>();
    var n = 0;
    runner.on(
      install,
      'music.suggest',
      (_, _) => n++ == 0 ? first.future : names(['Levitating']),
    );
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('lev');
    await tester.pump(_wait);
    ctl(c).typed('levi');
    await tester.pump(_wait);
    await tester.pump();
    first.complete(names(['Old answer']));
    await tester.pump();
    expect(shown(c), ['Levitating']);
  });

  testWidgets('an answer after submitted() is ignored; typing shows again', (
    tester,
  ) async {
    final pending = Completer<RunOutcome>();
    var n = 0;
    runner.on(
      install,
      'music.suggest',
      (_, _) => n++ == 0 ? pending.future : names(['Shape of You']),
    );
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('sha');
    await tester.pump(_wait);
    ctl(c).submitted();
    pending.complete(names(['Shape of You']));
    await tester.pump();
    expect(shown(c), isEmpty);
    ctl(c).typed('shap');
    await tester.pump(_wait);
    await tester.pump();
    expect(shown(c), ['Shape of You']);
  });

  testWidgets('dispose during the debounce leaves no timer and no run', (
    tester,
  ) async {
    runner.answer(install, 'music.suggest', names(['x']));
    final c = open();
    final sub = c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('blin');
    sub.close();
    await tester.pump(_wait * 2);
    expect(runner.callsOf(install, 'music.suggest'), 0);
    // flutter_test fails the test on a timer still pending here.
  });

  testWidgets('at most 6 suggestions', (tester) async {
    runner.answer(
      install,
      'music.suggest',
      names([for (var i = 0; i < 10; i++) 'Song $i']),
    );
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('song');
    await tester.pump(_wait);
    await tester.pump();
    expect(shown(c).length, maxShownSuggestions);
    expect(shown(c).first, 'Song 0');
  });

  testWidgets('a source without autocomplete never runs', (tester) async {
    runner.answer(install, 'music.suggest', names(['x']));
    final c = open(autocomplete: false);
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('song');
    await tester.pump(_wait * 2);
    expect(runner.callsOf(install, 'music.suggest'), 0);
    expect(shown(c), isEmpty);
  });

  testWidgets('blank text clears and does not run', (tester) async {
    runner.answer(install, 'music.suggest', names(['Levitating']));
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('lev');
    await tester.pump(_wait);
    await tester.pump();
    expect(shown(c), isNotEmpty);
    ctl(c).typed('   ');
    expect(shown(c), isEmpty);
    await tester.pump(_wait * 2);
    expect(runner.callsOf(install, 'music.suggest'), 1);
  });

  testWidgets('a failure shows no suggestions', (tester) async {
    runner.answer(
      install,
      'music.suggest',
      const RunScriptError(RunErrorKind.server, 'm'),
    );
    final c = open();
    c.listen(suggestControllerProvider(install), (_, _) {});
    ctl(c).typed('lev');
    await tester.pump(_wait);
    await tester.pump();
    expect(shown(c), isEmpty);
  });
}
