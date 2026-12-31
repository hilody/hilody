import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_song_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody/src/plugins/domain/install/free_rule.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../playback/support/fake_local_copies.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/fake_playback_commands.dart';
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show audius, sourceId;

const _list = SearchListKey((installId: sourceId, query: 'q'));
const _song = CloudSongItem(
  accountUid: 'sub-1',
  locator: 'cloud-id',
  relPath: '',
  serverTags: CloudSongTags(title: 'Perfect'),
);
final _en = lookupAppLocalizations(const Locale('en'));

class _CloudWriter implements BrowseTrackWriter {
  _CloudWriter(this.writer, this.idsGate);
  final CountingWriter writer;
  final Future<void>? Function() idsGate;
  @override
  Future<List<TrackId>> ensureTrack(
    String accountUid,
    List<CloudSongItem> items, {
    int? priorityIndex,
  }) async {
    writer.written.add([
      for (final item in items) '$accountUid/${item.locator}',
    ]);
    await writer.gate?.future;
    if (writer.failure != null) throw writer.failure!;
    return [
      for (final item in items) writer.idOf('$accountUid/${item.locator}'),
    ];
  }

  @override
  Future<List<TrackId>> existingIds(
    String accountUid,
    List<String> locators,
  ) async {
    await idsGate();
    return [
      for (final locator in locators) writer.idOf('$accountUid/$locator'),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _plugin(OnlineCardKind kind) => SizedBox(
  height: 80,
  child: OnlineCardRow(
    card: OnlineCard(kind: kind, id: 'plugin-id', title: kind.name),
    listKey: _list,
    onPlay: () {},
  ),
);

void main() {
  for (final cloud in [false, true]) {
    group(cloud ? 'cloud' : 'plugin', () {
      final id = cloud ? 'sub-1/cloud-id' : 'plugin-id';
      late MenuRig rig;
      late ValueNotifier<bool> visible;
      final row = find.byType(KMediaCard);
      setUp(() {
        rig = MenuRig();
        visible = ValueNotifier(true);
        addTearDown(visible.dispose);
      });
      final copies = FakeLocalCopies();
      late AppDatabase db;
      String? account;
      var offline = false;
      var locked = false;
      var lapsed = false;
      var removed = false;
      var failed = false;
      var phase = SyncPhase.idle;
      Stream<CloudSyncStatus>? status;
      final opened = <String>[];
      final stored = <int>{};
      Stream<Set<int>>? storedRead;
      Future<void>? idsGate;
      setUp(() {
        stored.clear();
        storedRead = null;
        idsGate = null;
        account = null;
        copies.ready.clear();
        offline = locked = lapsed = removed = failed = false;
        phase = SyncPhase.idle;
        status = null;
        opened.clear();
      });
      Future<void> mount(
        WidgetTester tester, {
        double width = 412,
        String? origin,
      }) async {
        db = openTestDb();
        addTearDown(db.close);
        if (cloud && removed) {
          await tester.runAsync(() async {
            final src = await addSource(
              db,
              kind: SourceKind.subsonic,
              uid: _song.accountUid,
            );
            await (db.update(db.sources)..where((s) => s.id.equals(src))).write(
              const SourcesCompanion(deletedAt: Value(1000)),
            );
          });
        }
        if (origin != null) {
          final plugin = audius().copyWith(origin: origin, installedAt: 1234);
          account = 'install:${plugin.installedAt}';
          rig = MenuRig(
            pluginRowOverride: installedPluginProvider(sourceId)
                .overrideWithValue(AsyncData(plugin)),
          );
        }
        if (!cloud && removed) {
          rig = MenuRig(
            pluginRowOverride: installedPluginProvider(sourceId)
                .overrideWithValue(const AsyncData(null)),
          );
        }
        await rig.pump(
          tester,
          ValueListenableBuilder(
            valueListenable: visible,
            builder: (_, show, child) =>
                show ? child! : const SizedBox.shrink(),
            child: cloud
                ? SizedBox(
                    height: 80,
                    child: CloudSongRow(
                      kind: subsonicKind,
                      accountUid: _song.accountUid,
                      accountName: 'Home',
                      listKey: 'songs',
                      song: _song,
                      onPlay: () {},
                    ),
                  )
                : _plugin(OnlineCardKind.track),
          ),
          width: width,
          extra: [
            ...songInfoOverrides('Perfect'),
            appDatabaseProvider.overrideWithValue(db),
            networkOfflineProvider.overrideWith((_) => offline),
            cachedTrackIdsProvider.overrideWith(
              (_) => storedRead ?? Stream.value({...stored}),
            ),
            cloudSourceBlockProvider.overrideWith(
              (_, _) => locked ? CloudSourceBlock.locked : null,
            ),
            cloudSourceLapsedProvider.overrideWith((_, _) => lapsed),
            cloudAccountStatesOverride((_) => null),
            cloudStatusProvider.overrideWith(
              (_, _) =>
                  status ??
                  (failed
                      ? Stream.error(StateError('status'))
                      : Stream.value(CloudSyncStatus(phase))),
            ),
            openCloudAccountProvider.overrideWithValue(
              (_, _, uid) => opened.add(uid),
            ),
            openCloudAccountReAddProvider.overrideWithValue(
              (_, uid) => opened.add(uid),
            ),
            localLibraryCoverKeyLookupProvider.overrideWithValue(
              (_, {cancel}) async => null,
            ),
            localCopiesProvider.overrideWithValue(copies),
            remoteSourcesProvider.overrideWith((_) {
              if (failed) throw StateError('source read');
              return RemoteSources({
                sourceId: RemoteSourceEntry(
                  name: 'Audius',
                  live: !removed,
                  account: account,
                  locked: locked,
                ),
              });
            }),
            browseTrackWriterProvider.overrideWithValue(
              _CloudWriter(rig.writer, () => idsGate),
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
        );
      }

      /// The library row of the card or song, as a play would have made it.
      Future<int> trackRow(WidgetTester tester) async {
        final track = cloud
            ? rig.writer.idOf(id).value
            : (await tester.runAsync(() async {
                final uid = sourceUidForRemote(
                  SourceKind.plugin,
                  account,
                  sourceId,
                );
                final src = await addSource(
                  db,
                  kind: SourceKind.plugin,
                  root: sourceId,
                  uid: uid,
                );
                if (account != null) {
                  await (db.update(db.sources)..where((s) => s.id.equals(src)))
                      .write(SourcesCompanion(account: Value(account)));
                }
                return addTrack(
                  db,
                  src,
                  locator: id,
                  uid: trackUid(uid, id),
                  status: TrackStatus.remote,
                );
              }))!;
        return track;
      }

      Future<void> keep(WidgetTester tester) async {
        copies.ready[await trackRow(tester)] = const LocalCopyFile(
          fileName: 'song.mp3',
          format: 'mp3',
        );
      }

      Future<void> menu(WidgetTester tester, String? reason) async {
        await tester.tap(find.byIcon(KIcons.moreVert));
        await settleMenu(tester);
        for (final label in [
          _en.libraryMenuPlayNext,
          _en.libraryMenuAddToQueueEnd,
        ]) {
          final name = reason == null ? label : '$label, $reason';
          expect(
            find.byWidgetPredicate((w) => w is Tooltip && w.message == name),
            findsOneWidget,
            reason: name,
          );
          final tile = find.bySemanticsLabel(name);
          expect(tile, findsOneWidget);
          final opacity = find.descendant(
            of: tile,
            matching: find.byType(Opacity),
          );
          expect(
            tester.widget<Opacity>(opacity).opacity,
            reason == null ? 1.0 : lessThan(1.0),
          );
          expect(
            tester
                .getSemantics(tile)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            reason == null,
          );
        }
        expect(rig.writer.written, isEmpty);
        expect(rig.commands.calls, isEmpty);
        if (reason != null) {
          await tester.binding.handlePopRoute();
          await settleMenu(tester);
        }
      }

      String reasonFor(String scenario) => switch (scenario) {
        'locked' =>
          cloud
              ? _en.cloudNeedsProTap('Home')
              : _en.onlineSourcesFreeLine(freeStreamingLimit),
        'removed' =>
          cloud
              ? _en.cloudRemovedTap('Home')
              : _en.libraryRowPluginGoneTap('Audius'),
        'login' => '${_en.cloudLogin} · Home',
        _ => _en.playbackNoticePausedOffline,
      };
      for (final scenario in [
        'locked',
        'removed',
        if (cloud) 'login',
        'offline',
      ]) {
        testWidgets('menu disables both queue actions when $scenario', (
          tester,
        ) async {
          locked = scenario == 'locked';
          removed = scenario == 'removed';
          offline = scenario == 'offline';
          if (scenario == 'login') phase = SyncPhase.needsLogin;
          await mount(tester);
          await menu(tester, reasonFor(scenario));
          expect(await db.select(db.tracks).get(), isEmpty);
        });
      }

      testWidgets(
        'menu queues playable songs and reads the network on each open',
        (tester) async {
          await mount(tester);
          final container = ProviderScope.containerOf(
            tester.element(row),
            listen: false,
          );
          for (final scenario in [
            'normal',
            'error',
            if (cloud) 'unreachable',
            'offline',
            'copy',
          ]) {
            failed = scenario == 'error';
            phase = scenario == 'unreachable'
                ? SyncPhase.failed
                : SyncPhase.idle;
            offline = scenario == 'offline' || scenario == 'copy';
            if (scenario == 'copy') await keep(tester);
            container.invalidate(networkOfflineProvider);
            container.invalidate(remoteSourcesProvider);
            container.invalidate(cloudStatusProvider('sub-1'));
            final blocked = scenario == 'offline';
            await menu(
              tester,
              blocked ? _en.playbackNoticePausedOffline : null,
            );
            if (!blocked) {
              await tester.tap(find.text(_en.libraryMenuBarNext));
              await settleMenu(tester);
              expect(rig.commands.calls.single, isA<PlayNextCall>());
              rig.commands.calls.clear();
              rig.writer.written.clear();
            }
          }
        },
      );

      void checkNext() {
        expect(rig.writer.written, [
          [id],
        ]);
        expect(rig.commands.calls.single, isA<PlayNextCall>());
        expect(rig.commands.calls.single.tracks, [rig.writer.idOf(id)]);
        expect(find.text(_en.libraryMenuPlayingNext), findsOneWidget);
      }

      Future<void> left(WidgetTester tester) async {
        await tester.drag(row, const Offset(-160, 0));
        await tester.pumpAndSettle();
      }

      Future<void> expectBlockedSwipe(
        WidgetTester tester,
        String reason,
      ) async {
        await left(tester);
        expect(rig.writer.written, isEmpty);
        expect(rig.commands.calls, isEmpty);
        expect(await db.select(db.tracks).get(), isEmpty);
        expect(find.text(reason), findsOneWidget);
        expect(find.text(_en.libraryMenuPlayingNext), findsNothing);
      }

      if (cloud) {
        testWidgets(
          'revoked access disables both menu actions even with a copy',
          (tester) async {
            locked = true;
            await mount(tester);
            await keep(tester);
            await menu(tester, reasonFor('locked'));
            expect(await db.select(db.tracks).get(), isEmpty);
          },
        );

        testWidgets('left explains revoked access even with a copy', (
          tester,
        ) async {
          locked = true;
          await mount(tester);
          await keep(tester);
          await expectBlockedSwipe(tester, reasonFor('locked'));
        });

        testWidgets(
          'a lapsed subscription still allows a copy in the menu and on swipe',
          (tester) async {
            locked = lapsed = true;
            await mount(tester);
            await keep(tester);
            await menu(tester, null);
            await tester.binding.handlePopRoute();
            await settleMenu(tester);
            await left(tester);
            checkNext();
          },
        );
      } else {
        for (final origin in [
          PluginOriginValues.file,
          PluginOriginValues.link,
        ]) {
          testWidgets('offline $origin install explains a missing copy', (
            tester,
          ) async {
            offline = true;
            await mount(tester, origin: origin);
            await menu(tester, reasonFor('offline'));
            await expectBlockedSwipe(tester, reasonFor('offline'));
          });

          testWidgets('offline $origin install queues its own copy', (
            tester,
          ) async {
            offline = true;
            await mount(tester, origin: origin);
            await keep(tester);
            await menu(tester, null);
            await tester.binding.handlePopRoute();
            await settleMenu(tester);
            await left(tester);
            checkNext();
          });
        }
      }

      Future<void> expectBlockedOffline(WidgetTester tester) async {
        await tester.tap(find.byIcon(KIcons.moreVert));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await settleMenu(tester);
        expect(
          find.bySemanticsLabel(
            '${_en.libraryMenuPlayNext}, ${reasonFor('offline')}',
          ),
          findsOneWidget,
        );
        await tester.binding.handlePopRoute();
        await settleMenu(tester);
        await left(tester);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(rig.writer.written, isEmpty);
        expect(rig.commands.calls, isEmpty);
        expect(find.text(reasonFor('offline')), findsOneWidget);
      }

      testWidgets('offline, a song stored whole queues from menu and swipe', (
        tester,
      ) async {
        offline = true;
        await mount(tester);
        stored.add(await trackRow(tester));
        await menu(tester, null);
        await tester.binding.handlePopRoute();
        await settleMenu(tester);
        await left(tester);
        checkNext();
      });

      testWidgets('offline, a song not stored whole stays blocked', (
        tester,
      ) async {
        offline = true;
        await mount(tester);
        await trackRow(tester);
        await expectBlockedOffline(tester);
      });

      testWidgets('offline, stored songs read overdue stays blocked', (
        tester,
      ) async {
        offline = true;
        storedRead = Stream.fromFuture(Completer<Set<int>>().future);
        await mount(tester);
        await trackRow(tester);
        await expectBlockedOffline(tester);
      });

      if (cloud) {
        testWidgets('offline, a stored song of a signed out account asks to '
            'sign in', (tester) async {
          offline = true;
          phase = SyncPhase.needsLogin;
          await mount(tester);
          stored.add(await trackRow(tester));
          await menu(tester, reasonFor('login'));
          await left(tester);
          expect(rig.writer.written, isEmpty);
          expect(rig.commands.calls, isEmpty);
          expect(find.text(reasonFor('login')), findsOneWidget);
          await tester.tap(find.text(_en.cloudSignIn));
          expect(opened, [_song.accountUid]);
        });
      }

      if (cloud) {
        testWidgets('offline, a song whose row is read overdue stays blocked', (
          tester,
        ) async {
          offline = true;
          idsGate = Completer<void>().future;
          await mount(tester);
          await expectBlockedOffline(tester);
        });
      }

      for (final scenario in [
        'locked',
        'removed',
        if (cloud) 'login',
        'offline',
      ]) {
        testWidgets('left explains $scenario before writing', (tester) async {
          locked = scenario == 'locked';
          removed = scenario == 'removed';
          offline = scenario == 'offline';
          if (scenario == 'login') phase = SyncPhase.needsLogin;
          await mount(tester);
          await left(tester);
          expect(rig.writer.written, isEmpty);
          expect(rig.commands.calls, isEmpty);
          expect(await db.select(db.tracks).get(), isEmpty);
          expect(find.text(reasonFor(scenario)), findsOneWidget);
          expect(find.text(_en.libraryMenuPlayingNext), findsNothing);
          expect(find.text(_en.playbackNoticeRetry), findsNothing);
          if (cloud && (removed || phase == SyncPhase.needsLogin)) {
            await tester.tap(
              find.text(removed ? _en.cloudReAdd : _en.cloudSignIn),
            );
            expect(opened, [_song.accountUid]);
          }
        });
      }

      testWidgets(
        'left rereads the source and queues copies and uncertain states',
        (tester) async {
          await mount(tester);
          final container = ProviderScope.containerOf(
            tester.element(row),
            listen: false,
          );
          for (final scenario in [
            'offline',
            'copy',
            if (cloud) 'lapsed',
            'error',
            if (cloud) 'unreachable',
            if (cloud) 'timeout',
          ]) {
            final blocked = scenario == 'offline';
            offline = blocked || scenario == 'copy';
            if (scenario == 'copy') await keep(tester);
            locked = lapsed = scenario == 'lapsed';
            container.invalidate(cloudSourceBlockProvider(subsonicKind.name));
            if (!offline && !lapsed) copies.ready.clear();
            failed = scenario == 'error';
            phase = scenario == 'unreachable'
                ? SyncPhase.failed
                : SyncPhase.idle;
            if (scenario == 'timeout') {
              status = Stream.fromFuture(Completer<CloudSyncStatus>().future);
            }
            container.invalidate(networkOfflineProvider);
            container.invalidate(remoteSourcesProvider);
            container.invalidate(cloudStatusProvider('sub-1'));
            await left(tester);
            if (scenario == 'timeout') {
              await tester.pump(const Duration(seconds: 1));
              await tester.pumpAndSettle();
            }
            if (blocked) {
              expect(rig.writer.written, isEmpty);
              expect(rig.commands.calls, isEmpty);
              expect(
                find.text(_en.playbackNoticePausedOffline),
                findsOneWidget,
              );
            } else {
              checkNext();
              rig.writer.written.clear();
              rig.commands.calls.clear();
            }
            await tester.pump(const Duration(seconds: 8));
            await tester.pumpAndSettle();
          }
        },
      );

      if (cloud) {
        testWidgets(
          'sign in survives the row leaving during the account read',
          (tester) async {
            final gate = Completer<CloudSyncStatus>();
            status = Stream.fromFuture(gate.future);
            await mount(tester);
            // Let the account answer before the timeout, without waiting for
            // the entire swipe animation to settle.
            await tester.drag(row, const Offset(-160, 0));
            await tester.pump();
            expect(rig.writer.written, isEmpty);
            visible.value = false;
            await tester.pump();
            expect(row, findsNothing);
            gate.complete(const CloudSyncStatus(SyncPhase.needsLogin));
            await tester.pumpAndSettle();
            expect(rig.writer.written, isEmpty);
            expect(rig.commands.calls, isEmpty);
            expect(find.text(reasonFor('login')), findsOneWidget);
            await tester.tap(find.text(_en.cloudSignIn));
            expect(opened, [_song.accountUid]);
          },
        );
      }

      testWidgets('left queues the row only on release', (tester) async {
        await mount(tester);
        final drag = await tester.startGesture(tester.getCenter(row));
        await drag.moveBy(const Offset(-30, 0));
        await drag.moveBy(const Offset(-110, 0));
        await tester.pump();
        expect(rig.writer.written, isEmpty);
        await drag.up();
        await tester.pumpAndSettle();
        checkNext();
      });
      testWidgets('two quick mouse drags queue once per release', (
        tester,
      ) async {
        await mount(tester, width: 1280);
        final gate = rig.writer.gate = Completer<void>();
        for (var i = 0; i < 2; i++) {
          await tester.drag(
            row,
            const Offset(-180, 0),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
        }
        expect(rig.writer.written, [
          [id],
          [id],
        ]);
        gate.complete();
        await tester.pumpAndSettle();
        expect(rig.commands.calls, hasLength(2));
        for (final call in rig.commands.calls) {
          expect(call, isA<PlayNextCall>());
          expect(call.tracks, [rig.writer.idOf(id)]);
        }
      });

      testWidgets('rapid right swipes open one info page for the row', (
        tester,
      ) async {
        await mount(tester);
        final gate = rig.writer.gate = Completer<void>();
        for (var i = 0; i < 2; i++) {
          await tester.drag(row, const Offset(160, 0));
          await tester.pump();
        }
        expect(rig.writer.written, [
          [id],
        ]);
        gate.complete();
        await settleMenu(tester);
        expect(
          tester.widget<SongInfoView>(find.byType(SongInfoView)).info.id,
          rig.writer.idOf(id),
        );
        expect(rig.commands.calls, isEmpty);
      });
      testWidgets('short drags reveal actions without writing', (tester) async {
        await mount(tester);
        for (final dx in [-25.0, 25.0]) {
          final drag = await tester.startGesture(tester.getCenter(row));
          await drag.moveBy(Offset(dx, 0));
          await drag.moveBy(Offset(dx, 0));
          await tester.pump();
          expect(
            find.text(
              dx < 0 ? _en.libraryMenuPlayNext : _en.libraryMenuSongInfo,
            ),
            findsOneWidget,
          );
          await drag.up();
          await tester.pumpAndSettle();
          expect(rig.writer.written, isEmpty);
          expect(rig.commands.calls, isEmpty);
        }
      });
      testWidgets('failed write announces queue failure', (tester) async {
        await mount(tester);
        rig.writer.failure = StateError('write');
        await tester.drag(row, const Offset(-160, 0));
        await tester.pumpAndSettle();
        expect(find.text(_en.libraryMenuQueueFailed), findsOneWidget);
        expect(rig.commands.calls, isEmpty);
      });
      testWidgets('queue and notice survive removal during write', (
        tester,
      ) async {
        await mount(tester);
        final gate = rig.writer.gate = Completer<void>();
        await tester.drag(row, const Offset(-160, 0));
        await tester.pump();
        expect(rig.writer.written, [
          [id],
        ]);
        visible.value = false;
        await tester.pump();
        expect(row, findsNothing);
        gate.complete();
        await tester.pumpAndSettle();
        checkNext();
      });
      testWidgets('screen reader offers both actions once', (tester) async {
        await mount(tester);
        final labels = [
          for (final node in find.semantics.byPredicate((_) => true).evaluate())
            for (final action
                in node.getSemanticsData().customSemanticsActionIds ?? <int>[])
              CustomSemanticsAction.getAction(action)?.label,
        ];
        for (final label in [
          _en.libraryMenuPlayNext,
          _en.libraryMenuSongInfo,
        ]) {
          expect(labels.where((value) => value == label), hasLength(1));
        }
      });
    });
  }
  testWidgets('songs keep the tab while albums let the pager swipe', (
    tester,
  ) async {
    var tab = 0;
    await MenuRig().pump(
      tester,
      KTabPager(
        tabCount: 2,
        selectedIndex: 0,
        onSettled: (i) => tab = i,
        itemBuilder: (_, index) => index == 1
            ? const Text('Artists')
            : Column(
                children: [
                  for (final kind in [
                    OnlineCardKind.track,
                    OnlineCardKind.album,
                    OnlineCardKind.playlist,
                    OnlineCardKind.artist,
                  ])
                    _plugin(kind),
                ],
              ),
      ),
    );
    await tester.drag(find.text('track'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(tab, 0);
    expect(find.byType(KSwipeActions), findsOneWidget);
    await tester.drag(find.text('album'), const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(tab, 1);
  });
}
