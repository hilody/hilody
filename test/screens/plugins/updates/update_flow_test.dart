import 'dart:async';

import 'package:flutter/widgets.dart' show Size;
import 'package:material_ui/material_ui.dart' show SnackBar;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/store_items_provider.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';

import '../support/install_fixtures.dart';
import '../support/plugin_fixtures.dart';

const _cancelled = InstallPrepareFailed(PrepareCancelled());
const _failed = InstallPrepareFailed(
  DownloadFailed(FetchFailure(FetchFailureKind.network)),
);

StoreFixture _store({List<String> reviewIds = const []}) => StoreFixture(
  items: [
    itemOf('upd', StoreItemState.updateAvailable, name: 'Updatable'),
    itemOf('upd2', StoreItemState.updateAvailable, name: 'Other'),
  ],
  live: [
    liveRow('id-upd', name: 'Updatable'),
    liveRow('id-upd2', name: 'Other'),
  ],
  updateAllCount: 1,
  reviewIds: reviewIds,
);

/// The icon button that updates the plugin [name], found by its label.
Finder _updateOf(String name) => find.bySemanticsLabel('Update $name');

void main() {
  for (final (name, size) in [
    ('narrow', const Size(400, 1000)),
    ('wide', const Size(1400, 1000)),
  ]) {
    group(name, () {
      testWidgets('Update runs in place and says the new version', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        expect(ops.updateCalls, ['id-upd']);
        expect(find.text('Updated Updatable to version 4'), findsOneWidget);
        expect(find.textContaining('Couldn’t update'), findsNothing);
      });

      testWidgets('a failed update puts the red line on its row and a toast', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..onUpdate = (_) async => const UpdateRun(
            InstallPrepareFailed(
              DownloadFailed(FetchFailure(FetchFailureKind.network)),
            ),
          );
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        // The row line and the SnackBar say the same sentence.
        expect(find.text('Couldn’t update: network error'), findsNWidgets(2));
      });

      testWidgets('a retry clears the red line when it works', (tester) async {
        var fail = true;
        final ops = FakeInstallOps()
          ..onUpdate = (_) async => fail
              ? const UpdateRun(InstallRefused(InstallFailure.diskFailed))
              : const UpdateRun(
                  Installed('id-upd', InstallOutcome.updated),
                  version: 5,
                );
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        expect(
          find.text('Couldn’t update: it could not be saved on this device'),
          findsNWidgets(2),
        );
        fail = false;
        await tester.pump(const Duration(seconds: 5));
        await tester.tap(find.bySemanticsLabel('Try again: Updatable'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Couldn’t update'), findsNothing);
        expect(find.text('Updated Updatable to version 5'), findsOneWidget);
      });

      testWidgets('a cancelled update says nothing', (tester) async {
        final ops = FakeInstallOps()
          ..onUpdate = (_) async => const UpdateRun(_cancelled);
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Couldn’t update'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(_updateOf('Updatable'), findsOneWidget);
      });

      testWidgets('a failed row offers Try again', (tester) async {
        final ops = FakeInstallOps()
          ..onUpdate = (_) async => const UpdateRun(_failed);
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        expect(_updateOf('Updatable'), findsNothing);
        await tester.tap(find.bySemanticsLabel('Try again: Updatable'));
        await tester.pumpAndSettle();
        expect(ops.updateCalls, ['id-upd', 'id-upd']);
      });

      testWidgets('Update all writes each row as its item ends', (
        tester,
      ) async {
        final run = Completer<UpdateAllState>();
        final ops = FakeInstallOps()
          ..onUpdate = ((_) async => const UpdateRun(_failed))
          ..onUpdateAll = () => run.future;
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.tap(find.text('Update all (1)'));
        await tester.pump();

        // The old line goes when the item starts, a new one comes when it ends,
        // both while the run is still going.
        ops.onItemStart!('id-upd');
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t update: network error'), findsNothing);
        ops.onItemDone!(
          'id-upd',
          const Installed('id-upd', InstallOutcome.updated),
        );
        ops.onItemStart!('id-upd2');
        ops.onItemDone!('id-upd2', _failed);
        await tester.pumpAndSettle();
        expect(find.text('Couldn’t update: network error'), findsOneWidget);
        expect(find.bySemanticsLabel('Try again: Other'), findsOneWidget);
        expect(_updateOf('Updatable'), findsOneWidget);
        run.complete(const UpdateAllState());
        await tester.pumpAndSettle();
      });

      testWidgets('Update all with everything cancelled says nothing', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..onUpdateAll = () async => const UpdateAllState(
            total: 1,
            done: 1,
            outcomes: [UpdateOutcome('id-upd', 'Updatable', _cancelled)],
          );
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(find.text('Update all (1)'));
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('Update all skips an item already on the newest version', (
        tester,
      ) async {
        const newest = InstallRefused(InstallFailure.noNewerVersion);
        final run = Completer<UpdateAllState>();
        final ops = FakeInstallOps()..onUpdateAll = () => run.future;
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(find.text('Update all (1)'));
        await tester.pump();
        ops.onItemDone!('id-upd', newest);
        await tester.pumpAndSettle();
        expect(find.textContaining('Couldn’t update'), findsNothing);
        run.complete(
          const UpdateAllState(
            total: 1,
            done: 1,
            outcomes: [UpdateOutcome('id-upd', 'Updatable', newest)],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('a version that adds hosts turns the toast into a hint', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..onUpdate = (_) async =>
              const UpdateRun(InstallRefused(InstallFailure.needsReview));
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(_updateOf('Updatable'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'The new version of Updatable adds hosts or permissions: tap Review.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Couldn’t update'), findsNothing);
      });

      testWidgets('Review opens the update screen for that plugin', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onPrepare = () async => Ok(heldOf(review: updateReview()));
        await pumpPlugins(
          tester,
          _store(reviewIds: const ['id-upd']),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(
          find.bySemanticsLabel('Review the update of Updatable'),
        );
        await tester.pumpAndSettle();
        expect(ops.prepared, ['update:id-upd']);
        expect(find.text('Update Demo'), findsOneWidget);
      });

      testWidgets('Update all runs once and counts what happened', (
        tester,
      ) async {
        final ops = FakeInstallOps()
          ..onUpdateAll = () async => const UpdateAllState(
            total: 4,
            done: 4,
            outcomes: [
              UpdateOutcome('a', 'A', Installed('a', InstallOutcome.updated)),
              UpdateOutcome(
                'b',
                'B',
                InstallRefused(InstallFailure.needsReview),
              ),
              UpdateOutcome(
                'c',
                'C',
                InstallRefused(InstallFailure.needsReview),
              ),
              UpdateOutcome(
                'd',
                'D',
                InstallRefused(InstallFailure.databaseFailed),
              ),
            ],
          );
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(find.text('Update all (1)'));
        await tester.pumpAndSettle();
        expect(ops.updateAllCalls, 1);
        expect(
          find.text(
            'Updated 1 plugin · 2 versions to review (new hosts or permissions): open each one · 1 could not be updated',
          ),
          findsOneWidget,
        );
      });

      testWidgets('Update all that broke off says so', (tester) async {
        final ops = FakeInstallOps()
          ..onUpdateAll = () async => const UpdateAllState(stopped: true);
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [installOpsProvider.overrideWithValue(ops)],
        );
        await tester.tap(find.text('Update all (1)'));
        await tester.pumpAndSettle();
        expect(
          find.text('Couldn’t update: something went wrong'),
          findsOneWidget,
        );
      });

      testWidgets('while it runs the header button shows the progress', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await pumpPlugins(
          tester,
          _store(),
          size: size,
          overrides: [
            installOpsProvider.overrideWithValue(ops),
            updateAllStateProvider.overrideWithValue(
              const UpdateAllState(running: true, done: 1, total: 3),
            ),
          ],
        );
        expect(find.text('Updating 2 / 3…'), findsOneWidget);
        expect(find.textContaining('Update all'), findsNothing);
        await tester.tap(find.text('Updating 2 / 3…'));
        await tester.pump();
        expect(ops.updateAllCalls, 0);
      });
    });
  }
}
