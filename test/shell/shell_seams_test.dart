import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/domain/scan_status.dart';

import '../support/fake_scan_commands.dart';
import '../support/icon_button_finders.dart';

import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody/src/router/ui/hilody_app.dart' show HilodyApp;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/memory_settings_store.dart';
import '../support/nav_fixture.dart';
import '../support/bottom_bar_finders.dart';

class _CountingStore extends MemorySettingsStore {
  int flushes = 0;
  @override
  Future<void> flush() async => flushes++;
}

class _ThrowingStore extends MemorySettingsStore {
  @override
  Future<void> flush() => Future.error(StateError('disk'));
}

class _Ext implements HilodyExtension {
  _Ext(this.onRegister);
  final void Function(ExtensionRegistry r) onRegister;
  @override
  String get id => 'seams-test';
  @override
  void register(ExtensionRegistry r) => onRegister(r);
}

Future<void> _pump(
  WidgetTester tester,
  double width, {
  List<HilodyExtension> extra = const [],
  SettingsStore? store,
  FakeScanCommands? scanner,
  ScanStatus scan = const ScanIdle(),
}) async {
  // A second app in one test replaces the first: take the first down fully,
  // so the autoDispose providers the sidebar watches finish disposing (a
  // timer each) instead of leaving one pending at the end of the test.
  if (find.byType(HilodyApp).evaluate().isNotEmpty) await unmountApp(tester);
  await pumpHilodyApp(
    tester,
    width: width,
    extensions: [const NavFixture(), ...extra],
    settings: store,
    scanner: scanner,
    scan: scan,
  );
}

Finder _byTooltip(String message) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == message);

String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

/// Selected state of the sidebar row labelled [label], read from semantics.
bool _isSelected(WidgetTester tester, String label) =>
    tester
        .getSemantics(find.bySemanticsLabel(label))
        .flagsCollection
        .isSelected ==
    Tristate.isTrue;

void main() {
  group('desktop sidebar', () {
    testWidgets('lists items in order with dividers between bands', (
      tester,
    ) async {
      await _pump(tester, 1280);
      final sidebar = find.byKey(const ValueKey('sidebar'));
      double? previous;
      for (final label in ['Alpha', 'Beta', 'Gamma', 'Soon', 'Gear']) {
        final item = find.descendant(of: sidebar, matching: find.text(label));
        expect(item, findsOneWidget, reason: label);
        final y = tester.getTopLeft(item).dy;
        expect(y, greaterThan(previous ?? -1), reason: label);
        previous = y;
      }
      // Alpha|Beta and Beta|Gamma change band; Gamma|Soon share one; one more
      // divider sets off the last group (Gear, theme, sleep timer, Settings).
      final dividers = find
          .descendant(of: sidebar, matching: find.byType(Divider))
          .evaluate()
          .map(
            (e) => tester.getTopLeft(find.byElementPredicate((x) => x == e)).dy,
          )
          .toList();
      expect(dividers, hasLength(3));
      double y(String label) => tester
          .getTopLeft(find.descendant(of: sidebar, matching: find.text(label)))
          .dy;
      expect(dividers[0], inExclusiveRange(y('Alpha'), y('Beta')));
      expect(dividers[1], inExclusiveRange(y('Beta'), y('Gamma')));
      expect(dividers[2], inExclusiveRange(y('Soon'), y('Gear')));
    });

    testWidgets(
      'a coming-soon item is dimmed with a tooltip and does nothing',
      (tester) async {
        await _pump(tester, 1280);
        expect(_byTooltip('Coming soon'), findsOneWidget);
        await tester.tap(find.text('Soon'));
        await tester.pumpAndSettle();
        expect(_location(tester), '/');
      },
    );

    testWidgets('the item of the open page is selected', (tester) async {
      await _pump(tester, 1280);
      expect(_isSelected(tester, 'Alpha'), isTrue);
      expect(_isSelected(tester, 'Beta'), isFalse);
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      expect(_isSelected(tester, 'Beta'), isTrue);
      expect(_isSelected(tester, 'Alpha'), isFalse);
    });

    testWidgets('a child item is selected under its path and navigates', (
      tester,
    ) async {
      final ext = _Ext((r) {
        r
          ..addNavItem(
            NavItem(
              id: 'kids',
              path: '/kids',
              icon: KIcons.placeholder,
              selectedIcon: KIcons.placeholder,
              label: (_) => 'KidsTab',
              order: 106,
              sidebar: false,
            ),
          )
          ..addNavItem(
            NavItem(
              id: 'kid_songs',
              path: '/kids/songs',
              icon: KIcons.placeholder,
              selectedIcon: KIcons.placeholder,
              label: (_) => 'KidSongs',
              order: 110,
              mobileTab: false,
              parentId: 'kids',
            ),
          )
          ..addRoute(
            GoRoute(
              path: '/kids',
              builder: (_, _) => const Text('kids page'),
              routes: [
                GoRoute(
                  path: 'songs',
                  builder: (_, _) => const Text('kid songs page'),
                ),
              ],
            ),
          );
      });
      await _pump(tester, 1280, extra: [ext]);
      expect(find.text('KidsTab'), findsNothing);
      await tester.tap(find.text('KidSongs'));
      await tester.pumpAndSettle();
      expect(find.text('kid songs page'), findsOneWidget);
      expect(_isSelected(tester, 'KidSongs'), isTrue);
    });

    testWidgets(
      'a child item re-selected over a pushed detail opens its list',
      (tester) async {
        final ext = _Ext((r) {
          r
            ..addNavItem(
              NavItem(
                id: 'kids',
                path: '/kids',
                icon: KIcons.placeholder,
                selectedIcon: KIcons.placeholder,
                label: (_) => 'KidsTab',
                order: 106,
                sidebar: false,
              ),
            )
            ..addNavItem(
              NavItem(
                id: 'kid_songs',
                path: '/kids/songs',
                icon: KIcons.placeholder,
                selectedIcon: KIcons.placeholder,
                label: (_) => 'KidSongs',
                order: 110,
                mobileTab: false,
                parentId: 'kids',
              ),
            )
            ..addRoute(
              GoRoute(
                path: '/kids',
                builder: (_, _) => const Text('kids page'),
                routes: [
                  GoRoute(
                    path: 'songs',
                    builder: (_, _) => const Text('kid songs page'),
                  ),
                  // A detail sibling of the list, like the library details.
                  GoRoute(
                    path: 'songs/:id',
                    builder: (_, s) =>
                        Text('kid detail ${s.pathParameters['id']}'),
                  ),
                ],
              ),
            );
        });
        await _pump(tester, 1280, extra: [ext]);
        await tester.tap(find.text('KidSongs'));
        await tester.pumpAndSettle();
        unawaited(
          GoRouter.of(tester.element(find.text('kid songs page')))
              .push('/kids/songs/7'),
        );
        await tester.pumpAndSettle();
        expect(find.text('kid detail 7'), findsOneWidget);
        expect(_isSelected(tester, 'KidSongs'), isTrue);
        await tester.tap(find.text('KidSongs'));
        await tester.pumpAndSettle();
        expect(find.text('kid detail 7'), findsNothing);
        expect(find.text('kid songs page'), findsOneWidget);
      },
    );

    testWidgets('an item with onSelect runs it instead of navigating', (
      tester,
    ) async {
      var called = 0;
      final ext = _Ext((r) {
        r.addNavItem(
          NavItem(
            id: 'act',
            path: '/act',
            icon: KIcons.placeholder,
            selectedIcon: KIcons.placeholder,
            label: (_) => 'Act',
            order: 300,
            mobileTab: false,
            onSelect: (_) => called++,
          ),
        );
      });
      await _pump(tester, 1280, extra: [ext]);
      await tester.tap(find.text('Act'));
      await tester.pumpAndSettle();
      expect(called, 1);
      expect(_location(tester), '/');
    });
  });

  group('search', () {
    testWidgets('page header search icon opens Search on desktop', (
      tester,
    ) async {
      await _pump(tester, 1280);
      await tester.tap(_byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.text('page /search'), findsOneWidget);
    });

    testWidgets('Ctrl+F and Ctrl+K open Search', (tester) async {
      for (final key in [LogicalKeyboardKey.keyF, LogicalKeyboardKey.keyK]) {
        await _pump(tester, 1280);
        expect(find.text('page /search'), findsNothing);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.text('page /search'), findsOneWidget, reason: '$key');
        GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/');
        await tester.pumpAndSettle();
      }
    });

    testWidgets('Ctrl+F still opens Search after a dialog opened and closed', (
      tester,
    ) async {
      await _pump(tester, 1280);
      final context = tester.element(find.byType(Scaffold).first);
      unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('a dialog')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('a dialog'), findsOneWidget);
      Navigator.of(tester.element(find.text('a dialog'))).pop();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('page /search'), findsOneWidget);
    });

    testWidgets('mobile: the header search button opens Search, then goes', (
      tester,
    ) async {
      await _pump(tester, 360);
      expect(_byTooltip('Search'), findsOneWidget);
      await tester.tap(_byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(find.text('page /search'), findsOneWidget);
      expect(_byTooltip('Search'), findsNothing);
    });
  });

  testWidgets('mobile bar follows mobileOrder, not nav order', (tester) async {
    await _pump(tester, 360);
    final labels = bottomBarLabels(tester);
    expect(labels, ['Alpha', 'Gamma', 'Beta']);
  });

  group('top bar', () {
    testWidgets('Rescan calls the scanner', (tester) async {
      final scanner = FakeScanCommands();
      await _pump(tester, 1280, scanner: scanner);
      await tester.tap(_byTooltip('Rescan library'));
      await tester.pump();
      expect(scanner.rescans, 1);
    });

    testWidgets('Rescan is disabled while a scan runs', (tester) async {
      final scanner = FakeScanCommands();
      await _pump(
        tester,
        1280,
        scanner: scanner,
        scan: const ScanRunning(phase: ScanPhase.tags, done: 1, total: 10),
      );
      await tester.tap(_byTooltip('Rescan library'), warnIfMissed: false);
      await tester.pump();
      expect(scanner.rescans, 0);
    });

    testWidgets('Keymap is a dimmed placeholder, the AI button works', (
      tester,
    ) async {
      await _pump(tester, 1280);
      for (final (tip, enabled) in [
        ('Keyboard shortcuts · Coming soon', false),
        ('AI chat (Ctrl+J)', true),
      ]) {
        final glyph = find.descendant(
          of: _byTooltip(tip),
          matching: find.byType(Icon),
        );
        expect(iconButtonAround(tester, glyph).enabled, enabled, reason: tip);
      }
    });
  });

  group('flush seam', () {
    testWidgets(
      'pause flushes settings then runs hooks, a throwing hook does not stop the rest',
      (tester) async {
        final store = _CountingStore();
        final order = <String>[];
        final ext = _Ext((r) {
          r
            ..addFlushHook((_) async {
              order.add('first');
              throw StateError('boom');
            })
            ..addFlushHook((_) async => order.add('second'));
        });
        await _pump(tester, 360, extra: [ext], store: store);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pumpAndSettle();
        expect(store.flushes, 1);
        expect(order, ['first', 'second']);
      },
    );

    testWidgets('resuming does not flush', (tester) async {
      final store = _CountingStore();
      await _pump(tester, 360, store: store);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(store.flushes, 0);
    });

    testWidgets('exit request flushes and allows exit', (tester) async {
      final ran = <String>[];
      final store = _CountingStore();
      final ext = _Ext((r) => r.addFlushHook((_) async => ran.add('hook')));
      await _pump(tester, 360, extra: [ext], store: store);
      final response = await _requestExit(tester);
      expect(response, 'exit');
      expect(store.flushes, 1);
      expect(ran, ['hook']);
    });

    testWidgets('exit request is capped at 2 s when a hook never completes', (
      tester,
    ) async {
      final never = Completer<void>();
      final ext = _Ext((r) => r.addFlushHook((_) => never.future));
      await _pump(tester, 360, extra: [ext]);
      String? response;
      unawaited(_requestExit(tester).then((v) => response = v));
      await tester.pump(const Duration(milliseconds: 1900));
      expect(response, isNull);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      expect(response, 'exit');
    });
  });

  group('flush hang and late exit', () {
    testWidgets('a throwing settings flush still lets the app exit', (
      tester,
    ) async {
      final ext = _Ext((r) => r.addFlushHook((_) async => throw 'boom'));
      await _pump(tester, 360, extra: [ext], store: _ThrowingStore());
      expect(await _requestExit(tester), 'exit');
    });

    testWidgets('exit joining a young running flush flushes once', (
      tester,
    ) async {
      final gate = Completer<void>();
      final store = _CountingStore();
      final ext = _Ext((r) => r.addFlushHook((_) => gate.future));
      await _pump(tester, 360, extra: [ext], store: store);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 50));
      unawaited(_requestExit(tester));
      await tester.pump();
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(store.flushes, 1);
    });

    testWidgets('a hung hook does not block later flushes', (tester) async {
      final never = Completer<void>();
      final store = _CountingStore();
      var second = 0;
      final ext = _Ext((r) {
        r
          ..addFlushHook((_) => never.future)
          ..addFlushHook((_) async => second++);
      });
      await _pump(tester, 360, extra: [ext], store: store);
      String? response;
      unawaited(_requestExit(tester).then((v) => response = v));
      await tester.pump(const Duration(milliseconds: 2100));
      await tester.pump();
      expect(response, 'exit');
      expect(store.flushes, 1);
      expect(second, 0);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(store.flushes, 2); // fresh run started; the dead one is ignored
    });

    testWidgets('exit joining an old running flush runs one more', (
      tester,
    ) async {
      final gate = Completer<void>();
      final store = _CountingStore();
      var hooks = 0;
      final ext = _Ext((r) {
        r.addFlushHook((_) async {
          hooks++;
          if (hooks == 1) await gate.future;
        });
      });
      await _pump(tester, 360, extra: [ext], store: store);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(milliseconds: 400));
      String? response;
      unawaited(_requestExit(tester).then((v) => response = v));
      await tester.pump();
      expect(response, isNull);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(response, 'exit');
      expect(store.flushes, 2);
      expect(hooks, 2);
    });
  });

  testWidgets(
    'a listener in the selection slot receives Back before the branch pops',
    (tester) async {
      var backs = 0;
      var consume = true;
      // A phone-sized window: the stand-in slot lives in the dock, which a
      // wide window leaves out while nothing is shown in it.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (context, state, shell) => MobileShell(
              navigationShell: shell,
              items: [
                NavItem(
                  id: 'root',
                  path: '/',
                  icon: KIcons.placeholder,
                  selectedIcon: KIcons.placeholder,
                  label: (_) => 'Root',
                  order: 1,
                ),
                NavItem(
                  id: 'other',
                  path: '/other',
                  icon: KIcons.placeholder,
                  selectedIcon: KIcons.placeholder,
                  label: (_) => 'Other',
                  order: 2,
                ),
              ],
              selectionBar: BackButtonListener(
                onBackButtonPressed: () async {
                  backs++;
                  return consume;
                },
                child: const SizedBox.shrink(),
              ),
            ),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (_, _) => const Text('root page'),
                    routes: [
                      GoRoute(
                        path: 'detail',
                        builder: (_, _) => const Text('detail page'),
                      ),
                    ],
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/other',
                    builder: (_, _) => const Text('other page'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            nowPlayingProvider.overrideWith(
              (ref) => Stream.value(NowPlaying.none),
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
          ),
        ),
      );
      router.go('/detail');
      await tester.pumpAndSettle();
      expect(find.text('detail page'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(backs, 1);
      expect(
        find.text('detail page'),
        findsOneWidget,
      ); // listener consumed Back

      consume = false;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(backs, 2);
      expect(find.text('detail page'), findsNothing);
    },
  );
}

/// Sends the platform's "app wants to exit" request; returns the app's answer.
Future<String?> _requestExit(WidgetTester tester) {
  final reply = Completer<String?>();
  final message = const JSONMethodCodec().encodeMethodCall(
    const MethodCall('System.requestAppExit', {'type': 'cancelable'}),
  );
  tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/platform',
    message,
    (data) {
      final decoded = const JSONMessageCodec().decodeMessage(data);
      reply.complete(
        decoded is List ? (decoded.first as Map)['response'] as String? : null,
      );
    },
  );
  return reply.future;
}
