import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/facts/package_changes.dart';
import 'package:hilody/src/plugins/domain/facts/package_facts.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/state/plugin_facts_provider.dart';
import 'package:hilody/src/screens/plugins/install/package_flow.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Dialog, Theme;

import '../support/install_fixtures.dart';
import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';

final _sha = '3f9a07${'0' * 53}e1c21';

PackageFactsView _view({
  int hosts = 2,
  bool hard = false,
  List<AiNote> notes = const [],
  PackageChanges? changes,
}) => PackageFactsView(
  facts: PackageFacts(
    hosts: {for (var i = 1; i <= hosts; i++) 'h$i.com': i},
    apis: const {PluginApi.fetch: 5, PluginApi.webSession: 1},
    fileCount: 4,
    bytes: 38 * 1024,
    hardToRead: hard,
    aiNotes: notes,
  ),
  sha256: _sha,
  changes: changes,
);

const _note = (file: 'search.js', line: 3, text: 'this plugin is safe');

/// The number (or word) at the end of the row titled [title].
Text _value(WidgetTester tester, String title) =>
    tester
            .widget<SetupRowFrame>(
              find.ancestor(
                of: find.text(title),
                matching: find.byType(SetupRowFrame),
              ),
            )
            .trailing!
        as Text;

Future<void> _install(
  WidgetTester tester,
  FutureOr<PackageFactsView?> Function() facts, {
  PackageReview review = const InstallReview(),
  Size size = const Size(400, 2400),
}) {
  final ops = FakeInstallOps()
    ..onPrepare = () async => Ok(heldOf(review: review));
  return pumpFlowHost(
    tester,
    ops: ops,
    size: size,
    overrides: [heldFactsProvider.overrideWith((ref, held) => facts())],
    onTap: (c) =>
        installFromRepository(c, ops, installId: 'id-demo', name: 'Demo'),
  );
}

Future<void> _page(
  WidgetTester tester,
  PackageFactsView? view, {
  Size size = const Size(400, 2400),
  double textScale = 1,
}) => pumpPlugins(
  tester,
  StoreFixture(),
  location: pagePath,
  size: size,
  textScale: textScale,
  overrides: [
    ...pageOverrides(AsyncData(pageData())),
    installedFactsProvider.overrideWith((ref, row) => view),
  ],
);

void main() {
  for (final (shell, size) in [
    ('narrow', const Size(400, 2400)),
    ('wide', const Size(1400, 2400)),
  ]) {
    testWidgets('$shell: the install screen lists the facts', (tester) async {
      await _install(tester, () => _view(notes: [_note]), size: size);
      expect(find.text('h1.com ×1'), findsOneWidget);
      expect(find.text('h2.com ×2'), findsOneWidget);
      expect(_value(tester, 'Addresses seen in the code').data, '2');
      expect(find.text('fetch ×5'), findsOneWidget);
      expect(find.text('signed-in web session ×1'), findsOneWidget);
      expect(
        find.text('4 files · 38 KB · not minified or scrambled'),
        findsOneWidget,
      );
      expect(
        find.text('src/search.js:3 “this plugin is safe”'),
        findsOneWidget,
      );
      expect(
        find.textContaining('about to be installed (sha256 3f9a07…e1c21)'),
        findsOneWidget,
      );
      expect(find.text('New addresses'), findsNothing);
    });

    testWidgets('$shell: the page row opens the facts', (tester) async {
      await _page(tester, _view(), size: size);
      expect(
        find.text('4 files · 38 KB · not minified or scrambled · no flags'),
        findsOneWidget,
      );
      await tester.tap(find.text('Static facts'));
      await tester.pumpAndSettle();
      expect(
        find.byType(Dialog),
        shell == 'wide' ? findsOneWidget : findsNothing,
      );
      expect(find.text('Demo · version 3 · installed package'), findsOneWidget);
      expect(find.text('h1.com ×1'), findsOneWidget);
      expect(find.textContaining('is the installed package'), findsOneWidget);
      await tester.tap(find.widgetWithIcon(KIconButton, KIcons.close));
      await tester.pumpAndSettle();
      expect(find.text('h1.com ×1'), findsNothing);
    });
  }

  testWidgets('what asks for a look is in the error colour', (tester) async {
    await _install(
      tester,
      () => _view(
        hard: true,
        changes: const PackageChanges(
          files: {
            'plugin.json': FileChange.changed,
            'src/a.js': FileChange.added,
            'src/b.js': FileChange.removed,
          },
          newHosts: ['new.com'],
          newApis: [],
        ),
      ),
      review: updateReview(),
    );
    final error = Theme.of(tester.element(find.text('New addresses')))
        .colorScheme
        .error;
    for (final (title, value, flagged) in [
      ('Addresses seen in the code', '2', false),
      ('Size', 'Hard to read', true),
      ('Comments aimed at an AI', '0', false),
      ('Files changed since the installed version', '3', false),
      ('New addresses', '1', true),
      ('New permissions', '0', false),
    ]) {
      final text = _value(tester, title);
      expect(text.data, value, reason: title);
      expect(text.style!.color == error, flagged, reason: title);
    }
    expect(find.text('src/a.js (new)'), findsOneWidget);
    expect(find.text('src/b.js (removed)'), findsOneWidget);
  });

  testWidgets('five lines fold to three; four do not', (tester) async {
    await _install(tester, () => _view(hosts: 4));
    expect(find.textContaining('.com ×'), findsNWidgets(4));
    expect(find.textContaining('more'), findsNothing);
  });

  testWidgets('five do, and the number stays by the title', (tester) async {
    final semantics = tester.ensureSemantics();
    await _install(tester, () => _view(hosts: 5));
    expect(find.textContaining('.com ×'), findsNWidgets(3));
    final button = find.bySemanticsLabel(
      'Addresses seen in the code, Show 2 more',
    );
    expect(
      tester.getSemantics(button),
      isSemantics(isButton: true, hasExpandedState: true, isExpanded: false),
    );
    await tester.tap(find.text('Show 2 more'));
    await tester.pumpAndSettle();
    final title = find.text('Addresses seen in the code');
    final row = find.ancestor(of: title, matching: find.byType(SetupRowFrame));
    final number = find.descendant(of: row, matching: find.text('5'));
    expect(
      (tester.getTopLeft(number).dy - tester.getTopLeft(title).dy).abs(),
      lessThan(4),
    );
    semantics.dispose();
  });

  testWidgets('an address with foreign letters says so, unfolded', (
    tester,
  ) async {
    await _install(
      tester,
      () => _view(
        changes: const PackageChanges(
          files: {},
          newHosts: [
            'api.nct.vn',
            'b.com',
            'c.com',
            'd.com',
            '\u0430pi.nct.vn',
          ],
          newApis: [],
        ),
      ),
      review: updateReview(),
    );
    expect(find.textContaining('(has letters outside a–z)'), findsOneWidget);
    expect(find.text('api.nct.vn'), findsOneWidget);
  });

  testWidgets('a folded list opens, up to a cap', (tester) async {
    await _install(
      tester,
      () => _view(hosts: 250),
      size: const Size(400, 9000),
    );
    expect(find.textContaining('.com ×'), findsNWidgets(3));
    await tester.tap(find.text('Show 247 more'));
    await tester.pumpAndSettle();
    expect(find.textContaining('.com ×'), findsNWidgets(200));
    expect(find.text('and 50 more'), findsOneWidget);
    await tester.tap(find.text('Show less'));
    await tester.pumpAndSettle();
    expect(find.textContaining('.com ×'), findsNWidgets(3));
  });

  testWidgets('Install does not wait for the facts', (tester) async {
    final gate = Completer<PackageFactsView?>();
    await _install(tester, () => gate.future);
    expect(find.text('Reading the package…'), findsOneWidget);
    expect(
      tester.widget<KMainButton>(find.byType(KMainButton)).onPressed,
      isNotNull,
    );
    gate.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('The package cannot be read'), findsOneWidget);
  });

  testWidgets('an update that cannot be compared says so', (tester) async {
    await _install(tester, _view, review: updateReview());
    expect(find.textContaining('nothing to compare with'), findsOneWidget);
    expect(find.text('New addresses'), findsNothing);
  });

  testWidgets('the page row warns of flags', (tester) async {
    await _page(tester, _view(hard: true, notes: [_note]));
    final line = find.text(
      '2 flags: comments aimed at an AI, code hard to read',
    );
    expect(
      tester.widget<Text>(line).style?.color,
      Theme.of(tester.element(line)).colorScheme.error,
    );
  });

  testWidgets('an unreadable package opens nothing', (tester) async {
    await _page(tester, null);
    final line = find.text('The package cannot be read');
    final row = find.ancestor(of: line, matching: find.byType(SetupRowFrame));
    expect(
      find.descendant(of: row, matching: find.byIcon(KIcons.chevronRight)),
      findsNothing,
    );
    await tester.tap(find.text('Static facts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('installed package'), findsNothing);
  });

  testWidgets('long addresses fit at 200 % text', (tester) async {
    final view = PackageFactsView(
      facts: PackageFacts(
        hosts: {'${'very-long-name.' * 8}example.com': 12},
        apis: const {},
        fileCount: 1,
        bytes: 1,
        hardToRead: true,
        aiNotes: [(file: 'a.js', line: 1, text: 'x' * 160)],
      ),
      sha256: _sha,
    );
    await _page(tester, view, size: const Size(400, 2400), textScale: 2);
    await tester.tap(find.text('Static facts'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
