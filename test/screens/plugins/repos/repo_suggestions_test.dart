import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/plugins/domain/catalog/suggested_repo.dart';
import 'package:hilody/src/plugins/domain/install/repo_results.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/screens/plugins/repos/repo_suggestions.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/plugin_fixtures.dart';

const _hilody = SuggestedRepo(
  name: 'Official',
  url: 'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json',
  kinds: {SuggestedRepoKind.skin},
  description: {'vi': 'Mô tả tiếng Việt.', 'en': 'English text.'},
);
const _other = SuggestedRepo(
  name: 'Hilody',
  url: 'https://other.example.com/plugins.json',
  kinds: {SuggestedRepoKind.plugin, SuggestedRepoKind.skin},
  description: {'en': 'Only English.'},
);
const _third = SuggestedRepo(
  name: 'Third',
  url: 'https://third.example.com/plugins.json',
  kinds: {SuggestedRepoKind.plugin},
);

class _UnreadableStoreOps extends FakeStoreOps {
  @override
  Future<RepoView?> describe(int repoId) async => throw StateError('describe');
}

/// The block alone, over a list the test can change.
Future<ValueNotifier<List<SuggestedRepo>>> _pump(
  WidgetTester tester,
  List<SuggestedRepo> repos, {
  FakeStoreOps? ops,
  Size size = const Size(400, 900),
  double textScale = 1,
  Locale locale = const Locale('en'),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final list = ValueNotifier(repos);
  addTearDown(list.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [storeOpsProvider.overrideWithValue(ops ?? FakeStoreOps())],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: list,
              builder: (_, value, _) => value.isEmpty
                  ? const SizedBox.shrink()
                  : RepoSuggestions(repos: value),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return list;
}

Finder _rowOf(SuggestedRepo repo) => find.byKey(ValueKey(repo.url));

bool _focusIn(SuggestedRepo repo) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  var found = false;
  context.visitAncestorElements((element) {
    if (element.widget.key == ValueKey(repo.url)) found = true;
    return !found;
  });
  return found;
}

/// Lets the started add run up to its gate (the spinner never settles).
Future<void> _start(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('whose it is comes from the address, and the address is whole', (
    tester,
  ) async {
    await _pump(tester, const [_hilody, _other]);
    expect(find.text('Suggested'), findsOneWidget);
    expect(find.text('By Hilody · Skins'), findsOneWidget);
    expect(find.text('Third party · Plugins, skins'), findsOneWidget);
    expect(find.text(_other.url), findsOneWidget);
    expect(find.text('English text.'), findsOneWidget);
  });

  testWidgets('the Vietnamese app shows the Vietnamese description', (
    tester,
  ) async {
    await _pump(tester, const [_hilody, _other], locale: const Locale('vi'));
    expect(find.text('Gợi ý'), findsOneWidget);
    expect(
      find.text('Hilody chỉ giới thiệu, không tự thêm repository nào.'),
      findsOneWidget,
    );
    expect(find.text('Của Hilody · Skin'), findsOneWidget);
    expect(find.text('Bên thứ ba · Plugin, skin'), findsOneWidget);
    expect(find.text('Mô tả tiếng Việt.'), findsOneWidget);
    expect(find.text('Only English.'), findsOneWidget);
  });

  testWidgets('a repository with skills says so', (tester) async {
    const skills = SuggestedRepo(
      name: 'Skills',
      url: 'https://raw.githubusercontent.com/hilody/x/main/skills.json',
      kinds: {SuggestedRepoKind.skill},
    );
    const all = SuggestedRepo(
      name: 'All',
      url: 'https://other.example.com/all.json',
      kinds: {
        SuggestedRepoKind.skill,
        SuggestedRepoKind.skin,
        SuggestedRepoKind.plugin,
      },
    );
    await _pump(tester, const [skills, all], locale: const Locale('vi'));
    expect(find.text('Của Hilody · Skill'), findsOneWidget);
    expect(find.text('Bên thứ ba · Plugin, skin, skill'), findsOneWidget);
  });

  testWidgets('only a tap adds, once, and the other row still works', (
    tester,
  ) async {
    final gate = Completer<void>();
    final ops = FakeStoreOps()..addGate = gate.future;
    await _pump(tester, const [_hilody, _other], ops: ops);
    expect(ops.added, isEmpty);

    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    await tester.tap(_rowOf(_hilody), warnIfMissed: false);
    await _start(tester);
    expect(ops.added, [_hilody.url]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(_rowOf(_other));
    await _start(tester);
    expect(ops.added, [_hilody.url, _other.url]);

    gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('added: the SnackBar names it, also when its row already left', (
    tester,
  ) async {
    final gate = Completer<void>();
    final ops = FakeStoreOps()..addGate = gate.future;
    final list = await _pump(tester, const [_hilody, _other], ops: ops);
    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    list.value = const [_other];
    await _start(tester);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Added Nhạc Việt Plugins · 6 plugins'), findsOneWidget);
  });

  testWidgets('added but not readable: the suggested name', (tester) async {
    final ops = FakeStoreOps()..described = null;
    await _pump(tester, const [_hilody], ops: ops);
    await tester.tap(_rowOf(_hilody));
    await tester.pumpAndSettle();
    expect(find.text('Added Official · 0 plugins'), findsOneWidget);
  });

  testWidgets('add throws: said on the row, and the row works again', (
    tester,
  ) async {
    final ops = FakeStoreOps()..onAdd = (_) => throw StateError('add');
    await _pump(tester, const [_hilody], ops: ops);
    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining("Couldn't save"), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    expect(ops.added, hasLength(2));
  });

  testWidgets('describe throws: the suggested name and nothing counted', (
    tester,
  ) async {
    await _pump(tester, const [_hilody], ops: _UnreadableStoreOps());
    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('Added Official · 0 plugins'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('failed: the reason on the row, and a second tap tries again', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final ops = FakeStoreOps()
      ..onAdd = (_) => const RepoAddFailed(RepoError.network);
    await _pump(tester, const [_hilody], ops: ops);
    await tester.tap(_rowOf(_hilody));
    await tester.pumpAndSettle();
    final reason = find.textContaining('network error');
    expect(
      find.descendant(of: _rowOf(_hilody), matching: reason),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.getSemantics(reason).flagsCollection.isLiveRegion, isTrue);

    final gate = Completer<void>();
    ops.addGate = gate.future;
    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    expect(reason, findsNothing);
    expect(ops.added, hasLength(2));
    gate.complete();
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('keyboard: the row keeps the focus, then the first left has it', (
    tester,
  ) async {
    var gate = Completer<void>();
    final ops = FakeStoreOps()
      ..addGate = gate.future
      ..onAdd = (_) => const RepoAddFailed(RepoError.network);
    final list = await _pump(
      tester,
      const [_hilody, _other, _third],
      ops: ops,
      size: const Size(1280, 900),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusIn(_hilody), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _start(tester);
    expect(ops.added, [_hilody.url]);
    expect(_focusIn(_hilody), isTrue);
    gate.complete();
    await tester.pumpAndSettle();
    expect(_focusIn(_hilody), isTrue);

    gate = Completer<void>();
    ops
      ..addGate = gate.future
      ..onAdd = (_) => const RepoAdded(1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _start(tester);
    gate.complete();
    await tester.pumpAndSettle();
    list.value = const [_other, _third];
    await tester.pumpAndSettle();
    expect(_focusIn(_other), isTrue);
  });

  testWidgets('keyboard: the top row on screen, not the first built', (
    tester,
  ) async {
    final list = await _pump(tester, const [_hilody, _other]);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(_focusIn(_hilody), isTrue);
    list.value = const [_third, _hilody, _other];
    await tester.pumpAndSettle();
    expect(_focusIn(_hilody), isTrue);
    list.value = const [_third, _other];
    await tester.pumpAndSettle();
    expect(_focusIn(_third), isTrue);
  });

  testWidgets('screen reader: one button that says it all', (tester) async {
    final handle = tester.ensureSemantics();
    final gate = Completer<void>();
    final ops = FakeStoreOps()..addGate = gate.future;
    await _pump(tester, const [_hilody], ops: ops);
    final node = find.bySemanticsLabel(RegExp('^Add repository Official'));
    expect(node, findsOneWidget);
    final label = tester.getSemantics(node).label;
    for (final part in ['By Hilody', 'Skins', 'English text.', _hilody.url]) {
      expect(part.allMatches(label), hasLength(1), reason: part);
    }
    var flags = tester.getSemantics(node).flagsCollection;
    expect(flags.isButton, isTrue);
    expect(flags.isEnabled, Tristate.isTrue);

    await tester.tap(_rowOf(_hilody));
    await _start(tester);
    flags = tester
        .getSemantics(find.bySemanticsLabel(RegExp('^Add repository Official')))
        .flagsCollection;
    expect(flags.isEnabled, Tristate.isFalse);
    gate.complete();
    await tester.pumpAndSettle();
    handle.dispose();
  });

  testWidgets('320 wide at 200 %: the longest texts are whole', (tester) async {
    final long = SuggestedRepo(
      name: 'N' * 80,
      url: 'https://example.com/${'a' * (maxSuggestedRepoUrlLength - 20)}',
      kinds: const {SuggestedRepoKind.plugin, SuggestedRepoKind.skin},
      description: {'en': 'd' * 200},
    );
    await _pump(tester, [long], size: const Size(320, 900), textScale: 2);
    expect(tester.takeException(), isNull);
    final texts = find.descendant(
      of: _rowOf(long),
      matching: find.byType(RichText),
    );
    expect(texts, findsAtLeast(4));
    for (final element in texts.evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      expect(paragraph.didExceedMaxLines, isFalse);
    }
  });
}
