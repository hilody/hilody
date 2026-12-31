import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/ui/info/song_info_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_song_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/cloud_kinds.dart';
import '../../../support/fake_playback_commands.dart';
import '../menus/menu_support.dart';
import '../online_ui_support.dart' show sourceId;

const _list = SearchListKey((installId: sourceId, query: 'q'));
const _song = CloudSongItem(
  accountUid: 'sub-1',
  locator: 'cloud-id',
  relPath: '',
  serverTags: CloudSongTags(title: 'Perfect'),
);
final _en = lookupAppLocalizations(const Locale('en'));

class _CloudWriter implements BrowseTrackWriter {
  _CloudWriter(this.writer);
  final CountingWriter writer;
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
      Future<void> mount(WidgetTester tester, {double width = 412}) async {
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
            browseTrackWriterProvider.overrideWithValue(
              _CloudWriter(rig.writer),
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
        );
      }

      void checkNext() {
        expect(rig.writer.written, [
          [id],
        ]);
        expect(rig.commands.calls.single, isA<PlayNextCall>());
        expect(rig.commands.calls.single.tracks, [rig.writer.idOf(id)]);
        expect(find.text(_en.libraryMenuPlayingNext), findsOneWidget);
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
