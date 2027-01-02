import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show BuildContext, Size;
import 'package:material_ui/material_ui.dart'
    show Dialog, FilledButton, Material, TextButton, Tooltip;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/data/install/held_token_store.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/screens/plugins/install/install_progress.dart';
import 'package:hilody/src/screens/plugins/install/package_band.dart';
import 'package:hilody/src/screens/plugins/install/package_controller.dart';
import 'package:hilody/src/screens/plugins/install/package_flow.dart';
import 'package:hilody/src/screens/plugins/install/plugin_package_screen.dart';
import 'package:hilody/src/screens/plugins/plugin_slots.dart';

import '../../../plugins/domain/plugin_test_support.dart';
import '../support/install_fixtures.dart';

void _open(BuildContext context, FakeInstallOps ops) =>
    installFromRepository(context, ops, installId: 'id-demo', name: 'Demo');

final _frameCancel = find.descendant(
  of: find.byType(InstallProgress),
  matching: find.widgetWithText(TextButton, 'Cancel'),
);
// The footer comes after the frame in the tree.
final _footerCancel = find.widgetWithText(TextButton, 'Cancel').last;

/// Opens the install screen on a download that the test drives.
Future<(FakeInstallOps, StreamController<PrepareProgress>, Completer<Prepared>)>
_openLoading(WidgetTester tester, Size size) async {
  final events = StreamController<PrepareProgress>.broadcast();
  addTearDown(events.close);
  final gate = Completer<Prepared>();
  final ops = FakeInstallOps()
    ..progress = events.stream
    ..onPrepare = () => gate.future;
  await pumpFlowHost(
    tester,
    ops: ops,
    size: size,
    settle: false,
    onTap: (c) => _open(c, ops),
  );
  return (ops, events, gate);
}

const _sends = 'its title and artist are sent to the plugin\'s service';
const _trust = 'Only install plugins you trust.';

void main() {
  group('metadata data sentence', () {
    for (final (name, manifest, review, shown) in [
      ('install', metadataManifest(), const InstallReview(), findsOneWidget),
      ('update', metadataManifest(), updateReview(), findsNothing),
      ('lyrics', null, const InstallReview(), findsNothing),
    ]) {
      testWidgets(name, (tester) async {
        final ops = FakeInstallOps()
          ..onPrepare = () async => Ok(
            heldOf(
              manifest: manifest,
              extra: {'src/song.js': 'function execute() {}'},
              review: review,
            ),
          );
        await pumpFlowHost(tester, ops: ops, onTap: (c) => _open(c, ops));
        final sentence = find.textContaining(_sends);
        expect(sentence, shown);
      });
    }
  });

  group('extension note', () {
    for (final (name, review, asks, shown) in [
      ('install', const InstallReview(), 'demo', findsOneWidget),
      ('update', updateReview(), 'demo', findsNothing),
      ('another plugin', const InstallReview(), 'other', findsNothing),
    ]) {
      testWidgets(name, (tester) async {
        final held = heldOf(review: review);
        final ops = FakeInstallOps()..onPrepare = () async => Ok(held);
        await pumpFlowHost(
          tester,
          ops: ops,
          onTap: (c) => _open(c, ops),
          overrides: [
            pluginInstallNoteProvider.overrideWithValue(
              (_, json) => asks == 'demo' && json == held.package.manifestText
                  ? (title: 'Note title', message: 'Note text')
                  : null,
            ),
          ],
        );
        expect(find.text('Note title'), shown);
        expect(find.text('Note text'), shown);
      });
    }
  });

  testWidgets('an extension note that fails leaves the screen whole', (
    tester,
  ) async {
    final held = heldOf();
    final ops = FakeInstallOps()..onPrepare = () async => Ok(held);
    await pumpFlowHost(
      tester,
      ops: ops,
      onTap: (c) => _open(c, ops),
      overrides: [
        pluginInstallNoteProvider.overrideWithValue(
          (_, _) => throw StateError('x'),
        ),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining(_trust), findsOneWidget);
  });

  group('view-only data sentence', () {
    for (final (name, scripts, shown) in [
      ('view only', {'music.search': 'search.js'}, findsOneWidget),
      (
        'playing',
        {'music.search': 'search.js', 'music.stream': 'stream.js'},
        findsNothing,
      ),
    ]) {
      testWidgets(name, (tester) async {
        final ops = FakeInstallOps()
          ..onPrepare = () async => Ok(
            heldOf(
              manifest: streamingManifest(script: scripts),
              extra: {'src/stream.js': 'x'},
            ),
          );
        await pumpFlowHost(tester, ops: ops, onTap: (c) => _open(c, ops));
        expect(
          find.textContaining('sent to your installed playing sources'),
          shown,
        );
      });
    }
  });

  testWidgets('Esc leaves the full-page install screen, but not while it '
      'writes', (tester) async {
    final gate = Completer<InstallResult>();
    final ops = FakeInstallOps();
    await pumpFlowHost(
      tester,
      ops: ops,
      size: const Size(900, 800),
      onTap: (c) => _open(c, ops),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PluginPackageScreen), findsNothing);
    expect(ops.discarded, ['token-1']);

    ops.onInstall = (_) => gate.future;
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Install'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PluginPackageScreen), findsOneWidget);
    gate.complete(const Installed('id-demo', InstallOutcome.installed));
    await tester.pumpAndSettle();
  });

  for (final (name, size) in [('narrow', narrowWindow), ('wide', wideWindow)]) {
    group(name, () {
      testWidgets('shows the progress, then the install screen', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        final gate = Completer<Prepared>();
        ops.onPrepare = () => gate.future;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          onTap: (c) => _open(c, ops),
        );
        expect(find.text('Waiting…'), findsOneWidget);
        expect(find.text('Install Demo'), findsNothing);
        gate.complete(Ok(heldOf()));
        await tester.pumpAndSettle();
        expect(find.text('Install Demo?'), findsOneWidget);
        expect(
          find.text('Lyrics plugin · version 3 · someone (self-declared)'),
          findsOneWidget,
        );
        expect(find.text('From repository Hilody Plugins'), findsOneWidget);
        expect(find.text('Demo plugin'), findsOneWidget);
        expect(find.textContaining(_trust), findsOneWidget);
        expect(find.text('Static facts'), findsOneWidget);
        expect(find.text('Ask AI about this plugin'), findsOneWidget);
        expect(ops.installed, isEmpty, reason: 'nothing before Install');
      });

      testWidgets('Install writes the held package and says so', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        await tester.tap(find.text('Install'));
        await tester.pumpAndSettle();
        expect(ops.installed, ['token-1']);
        expect(find.text('Installed Demo'), findsOneWidget);
        expect(find.text('Install Demo?'), findsNothing);
      });

      testWidgets('Install keeps its size and says it is installing', (
        tester,
      ) async {
        final gate = Completer<InstallResult>();
        final ops = FakeInstallOps()..onInstall = (_) => gate.future;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        final button = find.byType(FilledButton).last;
        final before = tester.getSize(button);
        await tester.tap(button);
        await tester.pump();
        expect(tester.getSize(button), before);
        expect(find.bySemanticsLabel('Installing…'), findsOneWidget);
        gate.complete(const Installed('id-demo', InstallOutcome.installed));
        await tester.pumpAndSettle();
      });

      testWidgets('closing without installing discards the held package', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        expect(find.byIcon(KIcons.close), findsNothing);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(ops.discarded, contains('token-1'));
        expect(ops.installed, isEmpty);
        expect(find.text('Install Demo?'), findsNothing);
      });

      testWidgets('a refusal that arrives while Cancel closes pops nothing '
          'else', (tester) async {
        final ops = FakeInstallOps();
        final gate = Completer<Prepared>();
        ops.onPrepare = () => gate.future;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          onTap: (c) => _open(c, ops),
        );
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Cancel'), findsNWidgets(2));
        await tester.tap(_footerCancel);
        await tester.pump();
        gate.complete(const Err(EntryNeedsNewerApp()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('go'), findsOneWidget);
      });

      testWidgets('the frame shows the per cent and the size', (tester) async {
        final (ops, events, _) = await _openLoading(tester, size);
        events.add(
          const PrepareProgress(
            PrepareStage.downloading,
            done: 24 * 1024,
            total: 38 * 1024,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Downloading 63 %'), findsOneWidget);
        expect(find.text('24 / 38 KB'), findsOneWidget);
        events.add(
          const PrepareProgress(PrepareStage.downloading, done: 24 * 1024),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Downloading…'), findsOneWidget);
        expect(find.text('24 KB'), findsOneWidget);
        expect(ops.cancels.single.isCancelled, isFalse);
      });

      testWidgets('Cancel in the frame leaves, stops the download and drops a '
          'late package', (tester) async {
        final (ops, _, gate) = await _openLoading(tester, size);
        await tester.tap(_frameCancel);
        await tester.pumpAndSettle();
        expect(ops.cancels.single.isCancelled, isTrue);
        expect(find.text('go'), findsOneWidget);
        expect(find.byType(InstallProgress), findsNothing);
        gate.complete(Ok(heldOf()));
        await tester.pumpAndSettle();
        expect(ops.discarded, ['token-1']);
        expect(tester.takeException(), isNull);
      });

      for (final (way, leave) in [
        ('Cancel in the frame', (WidgetTester t) => t.tap(_frameCancel)),
        ('Cancel in the footer', (WidgetTester t) => t.tap(_footerCancel)),
        ('the system back', (WidgetTester t) => t.binding.handlePopRoute()),
        // Only the desktop dialog has a scrim.
        if (size == wideWindow)
          ('the scrim', (WidgetTester t) => t.tapAt(const Offset(10, 10))),
      ]) {
        for (final (what, answer) in <(String, Prepared)>[
          (
            'an error',
            const Err(DownloadFailed(FetchFailure(FetchFailureKind.network))),
          ),
          ('a good package', Ok(heldOf())),
        ]) {
          testWidgets('after $way, $what arriving while the screen closes is '
              'dropped', (tester) async {
            final store = HeldTokenStore<HeldPackage>()
              ..put('other-1', heldOf(token: 'other-1'))
              ..put('other-2', heldOf(token: 'other-2'));
            final (ops, _, gate) = await _openLoading(tester, size);
            await leave(tester);
            await tester.pump();
            // Like the real builder: nothing is held once cancelled.
            if (answer case Ok(:final value)) {
              if (!ops.cancels.single.isCancelled) {
                store.put(value.token, value);
              }
            }
            gate.complete(answer);
            await tester.pump();
            await tester.pump();
            // Still on screen: the close animation has not ended.
            expect(find.byType(PluginPackageScreen), findsOneWidget);
            expect(find.byType(PackageErrorBand), findsNothing);
            expect(find.textContaining(_trust), findsNothing);
            expect(ops.cancels.single.isCancelled, isTrue);
            expect(ops.discarded, [if (answer is Ok) 'token-1']);
            expect(store.peek('other-1'), isNotNull);
            expect(store.peek('other-2'), isNotNull);
            await tester.pumpAndSettle();
            expect(find.byType(PluginPackageScreen), findsNothing);
            expect(tester.takeException(), isNull);
          });
        }
      }

      testWidgets('leaving during the Free rule check shows no review and '
          'drops the package', (tester) async {
        final check = Completer<FreeSlot?>();
        final ops = FakeInstallOps()..onFreeSlotFull = (_) => check.future;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          onTap: (c) => _open(c, ops),
        );
        await tester.tap(_footerCancel);
        await tester.pump();
        check.complete(null);
        await tester.pump();
        await tester.pump();
        expect(find.byType(PluginPackageScreen), findsOneWidget);
        expect(find.textContaining(_trust), findsNothing);
        await tester.pumpAndSettle();
        expect(ops.discarded, ['token-1']);
      });

      testWidgets('Cancel in the frame names what it stops', (tester) async {
        await _openLoading(tester, size);
        final tip = find.ancestor(
          of: _frameCancel,
          matching: find.byType(Tooltip),
        );
        expect(tester.widget<Tooltip>(tip).message, 'Cancel download of Demo');
        expect(
          tester.getSemantics(_frameCancel).label,
          'Cancel download of Demo',
        );
      });

      testWidgets('Cancel of a link install names no plugin', (tester) async {
        final gate = Completer<Prepared>();
        final ops = FakeInstallOps()..onPrepare = () => gate.future;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          onTap: (c) => runPackageFlow(
            c,
            ops: ops,
            start: () => ops.prepareLink('https://x.example/p.zip'),
            subject: const PackageSubject('p.zip', named: false),
          ),
        );
        final tip = find.ancestor(
          of: _frameCancel,
          matching: find.byType(Tooltip),
        );
        expect(tester.widget<Tooltip>(tip).message, 'Cancel');
        expect(find.textContaining('Cancel download'), findsNothing);
      });

      testWidgets('the checking step has no Cancel in the frame', (
        tester,
      ) async {
        final (_, events, _) = await _openLoading(tester, size);
        events.add(const PrepareProgress(PrepareStage.reading));
        await tester.pump();
        await tester.pump();
        expect(find.text('Checking the package…'), findsOneWidget);
        expect(find.text('Checking file names and scripts'), findsOneWidget);
        expect(_frameCancel, findsNothing);
        expect(_footerCancel, findsOneWidget);
      });

      testWidgets('a picked file is never waiting or downloading', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        final gate = Completer<Prepared>();
        ops.onPrepare = () => gate.future;
        const doc = PickedDocument(name: 'nhac.zip', handle: '/x/nhac.zip');
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          settle: false,
          onTap: (c) => installFromFile(c, ops, fakeZipPicker(doc)),
        );
        expect(find.text('Checking the package…'), findsOneWidget);
        expect(find.textContaining('Downloading'), findsNothing);
        expect(find.text('Waiting…'), findsNothing);
        expect(_frameCancel, findsNothing);
      });

      testWidgets('a network error shows the band; Retry prepares again', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        var first = true;
        ops.onPrepare = () async {
          if (!first) return Ok(heldOf());
          first = false;
          return const Err(
            DownloadFailed(FetchFailure(FetchFailureKind.network)),
          );
        };
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        expect(
          find.text('Couldn’t download the plugin package: network error'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Check your connection and try again. Nothing has been installed.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(ops.prepared, hasLength(2));
        expect(find.text('Install Demo?'), findsOneWidget);
      });

      testWidgets('a new install says who chooses, and lists no host', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        expect(find.textContaining(_trust), findsOneWidget);
        expect(find.text('music.example.com'), findsNothing);
        expect(find.textContaining('Sends data'), findsNothing);
      });

      // A file or link that is a newer version of an installed plugin still
      // opens this screen: nothing is written before [Update].
      testWidgets('the update screen writes only on Update, with no host', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onPrepare = () async => Ok(
          heldOf(manifest: lyricsManifest(version: 4), review: updateReview()),
        );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) =>
              openPluginUpdate(c, ops, installId: 'id-demo', name: 'Demo'),
        );
        expect(find.text('Update Demo'), findsOneWidget);
        expect(
          find.text('Lyrics plugin · someone (self-declared)'),
          findsOneWidget,
        );
        expect(find.textContaining(_trust), findsNothing);
        expect(find.text('music.example.com'), findsNothing);
        expect(find.text('Demo plugin'), findsNothing);
        expect(
          find.text('Static facts · compared with the installed version'),
          findsOneWidget,
        );
        expect(find.text('Later'), findsOneWidget);
        expect(ops.installed, isEmpty);
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        expect(ops.installed, ['token-1']);
        expect(find.text('Updated Demo to version 4'), findsOneWidget);
      });

      testWidgets('a stale review prepares again with a notice', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onInstall = (_) async =>
            const InstallRefused(InstallFailure.reviewStale);
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        await tester.tap(find.text('Install'));
        await tester.pumpAndSettle();
        expect(ops.prepared, hasLength(2));
        expect(
          find.textContaining('The plugin changed while you were looking'),
          findsOneWidget,
        );
        expect(find.text('Install Demo?'), findsOneWidget);
      });

      testWidgets(
        'a streaming plugin past the Free limit is locked behind the Pro band',
        (tester) async {
          final ops = FakeInstallOps()..fullSlot = FreeSlot.music;
          await pumpFlowHost(
            tester,
            ops: ops,
            size: size,
            onTap: (c) => _open(c, ops),
          );
          expect(find.text('Needs Hilody Pro'), findsOneWidget);
          expect(
            find.textContaining(
              'The Free edition installs 2 music source plugins.',
            ),
            findsOneWidget,
          );
          await tester.tap(find.text('Install'));
          await tester.pumpAndSettle();
          expect(ops.installed, isEmpty);
        },
      );

      testWidgets('the Pro band takes its number from the limits', (
        tester,
      ) async {
        final ops = FakeInstallOps()..fullSlot = FreeSlot.lyrics;
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
          overrides: [
            freePluginLimitsProvider.overrideWithValue(const {
              FreeSlot.lyrics: 7,
            }),
          ],
        );
        expect(
          find.textContaining('installs 7 lyrics plugins'),
          findsOneWidget,
        );
      });

      testWidgets('a failed write shows the band and Retry checks again', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onInstall = (_) async =>
            const InstallRefused(InstallFailure.diskFailed);
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => _open(c, ops),
        );
        await tester.tap(find.text('Install'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The plugin could not be saved on this device. Nothing has changed.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(ops.prepared, hasLength(2));
      });

      testWidgets('Install from file reads the picked document', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onPrepare = () async =>
            Ok(heldOf(source: const FileHeldSource('nhac.zip')));
        const doc = PickedDocument(name: 'nhac.zip', handle: '/x/nhac.zip');
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) => installFromFile(c, ops, fakeZipPicker(doc)),
        );
        expect(ops.prepared, ['file:nhac.zip']);
        expect(find.textContaining('From file nhac.zip'), findsOneWidget);
      });

      testWidgets('a picker that fails says so and opens nothing', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: size,
          onTap: (c) =>
              installFromFile(c, ops, fakeZipPicker(null, fails: true)),
        );
        expect(find.text('Couldn’t open the file picker.'), findsOneWidget);
        expect(ops.prepared, isEmpty);
      });
    });
  }

  testWidgets('on desktop the install box is 600 wide and at most 840 high', (
    tester,
  ) async {
    final ops = FakeInstallOps();
    await pumpFlowHost(
      tester,
      ops: ops,
      size: wideWindow,
      onTap: (c) => _open(c, ops),
    );
    // The Dialog widget fills the window; its Material is the box.
    final box = tester.getRect(
      find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first,
    );
    expect(box.width, 600);
    expect(box.height, lessThanOrEqualTo(840));
  });
}
