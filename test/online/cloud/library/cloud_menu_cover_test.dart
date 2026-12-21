import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_cover.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_menus.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';

void main() {
  testWidgets(
    'openCloudSongMenu and openCloudCardMenu render CloudCover when local coverKey is absent',
    (tester) async {
      final db = openTestDb();
      addTearDown(db.close);
      late BuildContext hostContext;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            localLibraryCoverKeyLookupProvider.overrideWithValue(
              (_, {cancel}) async => null,
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      const song = CloudSongItem(
        accountUid: 'sub-1',
        locator: 's-1',
        relPath: '',
        serverTags: CloudSongTags(
          title: 'Moon',
          artists: ['Fixture'],
          album: 'Moon',
          coverRef: 'al-cover-1',
        ),
      );

      final songFuture = openCloudSongMenu(
        hostContext,
        kind: CloudKind.subsonic,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        song: song,
      );
      await tester.pumpAndSettle();

      final songCover = tester.widget<CloudCover>(find.byType(CloudCover));
      expect(songCover.accountUid, 'sub-1');
      expect(songCover.coverRef, 'al-cover-1');

      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();
      await songFuture;

      final cardFuture = openCloudCardMenu(
        hostContext,
        kind: CloudKind.subsonic,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        id: 'al-1',
        title: 'Gapless Test',
        subtitle: 'Fixture',
        coverRef: 'al-cover-2',
        isPlaylist: false,
      );
      await tester.pumpAndSettle();

      final cardCover = tester.widget<CloudCover>(find.byType(CloudCover));
      expect(cardCover.accountUid, 'sub-1');
      expect(cardCover.coverRef, 'al-cover-2');

      Navigator.of(hostContext).pop();
      await tester.pumpAndSettle();
      await cardFuture;
    },
  );

  testWidgets(
    'M2: widening past 1200 dp during cloud song menu reverse keeps live favorite valid and disposes after exit',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      final db = openTestDb();
      addTearDown(db.close);
      late BuildContext hostContext;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            localLibraryCoverKeyLookupProvider.overrideWithValue(
              (_, {cancel}) async => null,
            ),
            cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
            cloudFavoriteLocatorsProvider('sub-1')
                .overrideWith((_) => Stream.value(const <String>{})),
          ],
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  hostContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      const song = CloudSongItem(
        accountUid: 'sub-1',
        locator: 's-1',
        relPath: '',
        serverTags: CloudSongTags(title: 'Moon', artists: ['Fixture']),
      );

      final songFuture = openCloudSongMenu(
        hostContext,
        kind: CloudKind.subsonic,
        accountUid: 'sub-1',
        accountName: 'Navidrome',
        song: song,
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);

      final liveFav =
          tester
                  .widget<ValueListenableBuilder<bool>>(
                    find.descendant(
                      of: find.byType(KMenuActionBar),
                      matching: find.byType(ValueListenableBuilder<bool>),
                    ),
                  )
                  .valueListenable
              as ValueNotifier<bool>;

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsOneWidget);

      tester.view.physicalSize = const Size(1280, 800);
      await tester.pump(const Duration(milliseconds: 25));
      expect(tester.takeException(), isNull);
      // Still reversing in the overlay: liveFav must remain undisposed so any
      // remounting listener during exit stays valid.
      void noop() {}
      liveFav.addListener(noop);
      liveFav.removeListener(noop);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        expect(tester.takeException(), isNull);
      }

      await songFuture;
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(() => liveFav.addListener(() {}), throwsFlutterError);
    },
  );
}
