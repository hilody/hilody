import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_header.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/menus/online_menu_present.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/menus/menu_fakes.dart' show FakeFileManager;
import '../../../shell/support/pull_page_walk.dart';
import '../../../support/memory_settings_store.dart';
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';

const _card = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'blinding-lights',
  title: 'Blinding Lights',
  artist: 'The Weeknd',
);

/// A writer that counts, can wait on [gate] and can fail.
class _Writer implements OnlineTrackWriter {
  int writes = 0;
  Completer<void>? gate;
  Object? failure;

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    writes++;
    await gate?.future;
    if (failure != null) throw failure!;
    return [TrackId(7)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _row = TrackInfo(
  id: TrackId(7),
  title: 'Blinding Lights',
  status: TrackAvailability.remote,
  relPath: 'blinding-lights',
  artist: 'The Weeknd',
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      onPressed: () => unawaited(
        openOnlineSongMenu(context, card: _card, installId: sourceId),
      ),
      child: const Text('open'),
    ),
  );
}

/// The menu head: the song title is its only text of that value until the
/// info page is open.
Finder get _menuHead => find.text('Blinding Lights');

/// The info page, by its message: the details stream answers "not found",
/// which both shells draw as text (the loading bars have none).
Finder get _info => find.text(_en.libraryNotFoundMessage);

/// Opens the menu from the host button.
Future<void> _openMenu(
  WidgetTester tester,
  _Writer writer, {
  List<TrackInfo> loaded = const [],
  double width = 412,
}) async {
  final rig = MenuRig(customWriter: writer);
  await rig.pump(
    tester,
    const _Host(),
    width: width,
    extra: [
      trackRowLoaderProvider.overrideWithValue((ids) async => loaded),
      songDetailsProvider.overrideWith(
        (ref, id) => Stream<SongDetails?>.value(null),
      ),
      favoriteTrackIdsProvider.overrideWith(
        (ref) => const Stream<Set<TrackId>>.empty(),
      ),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
      fileManagerProvider.overrideWithValue(FakeFileManager()),
    ],
  );
  await tester.tap(find.text('open'));
  await settleMenu(tester);
}

Future<void> _tapHeader(WidgetTester tester) => tester.tap(_menuHead);

/// The loading info page never settles (its spinner runs): pump by time.
Future<void> _pumpInfo(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'pulling Song info releases the online menu header for another tap',
    (tester) async {
      final writer = _Writer();
      await _openMenu(tester, writer, loaded: [_row]);
      final chevron = find.byIcon(KIcons.chevronRight).first;
      await tester.tap(chevron);
      await _pumpInfo(tester);
      await pullInfoAway(tester, find.byType(MenuHeaderView));
      await tester.tap(chevron);
      await _pumpInfo(tester);
      expect(_info, findsOneWidget);
      expect(writer.writes, 2);
    },
  );

  testWidgets('opening the menu writes nothing', (tester) async {
    final writer = _Writer();
    await _openMenu(tester, writer, loaded: [_row]);
    expect(writer.writes, 0);
  });

  testWidgets('the header tap writes the row once and opens the song info', (
    tester,
  ) async {
    final writer = _Writer();
    await _openMenu(tester, writer, loaded: [_row]);
    await _tapHeader(tester);
    await _pumpInfo(tester);
    expect(writer.writes, 1);
    expect(_info, findsOneWidget);
    expect(find.text(_en.libraryInfoLoadFailed), findsNothing);
  });

  testWidgets('on desktop the header tap opens the info over the dialog', (
    tester,
  ) async {
    final writer = _Writer();
    await _openMenu(tester, writer, loaded: [_row], width: 1400);
    await _tapHeader(tester);
    await _pumpInfo(tester);
    expect(writer.writes, 1);
    expect(_info, findsOneWidget);
  });

  testWidgets('a second tap while the first runs writes once, opens once', (
    tester,
  ) async {
    final writer = _Writer()..gate = Completer<void>();
    await _openMenu(tester, writer, loaded: [_row]);
    await _tapHeader(tester);
    await tester.pump();
    await _tapHeader(tester);
    await tester.pump();
    writer.gate!.complete();
    await _pumpInfo(tester);
    expect(writer.writes, 1);
    expect(_info, findsOneWidget);
  });

  testWidgets('a menu closed during the write opens nothing', (tester) async {
    final writer = _Writer()..gate = Completer<void>();
    await _openMenu(tester, writer, loaded: [_row]);
    await _tapHeader(tester);
    await tester.pump();
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    writer.gate!.complete();
    await settleMenu(tester);
    expect(_info, findsNothing);
    expect(_menuHead, findsNothing);
    expect(find.text(_en.libraryInfoLoadFailed), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  for (final (name, failure) in <(String, Object)>[
    ('a plugin that is gone', const OnlineWriteRefused('plugin gone')),
    ('a link-shaped id (an Error)', ArgumentError('https://x.test/a')),
  ]) {
    testWidgets('$name says so and opens nothing', (tester) async {
      final writer = _Writer()..failure = failure;
      await _openMenu(tester, writer, loaded: [_row]);
      await _tapHeader(tester);
      await settleMenu(tester);
      expect(_info, findsNothing);
      expect(find.text(_en.libraryInfoLoadFailed), findsOneWidget);
    });
  }

  testWidgets('a row that cannot be read back says so', (tester) async {
    await _openMenu(tester, _Writer());
    await _tapHeader(tester);
    await settleMenu(tester);
    expect(_info, findsNothing);
    expect(find.text(_en.libraryInfoLoadFailed), findsOneWidget);
  });

  testWidgets('a write that never ends gives up after the load limit', (
    tester,
  ) async {
    final writer = _Writer()..gate = Completer<void>();
    await _openMenu(tester, writer, loaded: [_row]);
    await _tapHeader(tester);
    await tester.pump();
    await tester.pump(menuLoadLimit + const Duration(seconds: 1));
    await tester.pump();
    expect(_info, findsNothing);
    expect(find.text(_en.libraryInfoLoadFailed), findsOneWidget);
  });
}
