import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

final _playlist = PlaylistSummary(
  id: 0,
  uid: 'mix',
  name: 'Mix',
  description: '',
  isFavorites: false,
  trackCount: 1,
  durationMs: 1,
  createdAt: 0,
  updatedAt: 0,
  autoCovers: [],
);

final _album = AlbumSummary(
  key: 'album',
  title: 'Album',
  artist: 'Artist',
  year: null,
  trackCount: 1,
  durationMs: 1,
  coverKey: null,
  addedAt: 0,
);

void main() {
  testWidgets('playlist and album rows dim only when asked', (tester) async {
    for (final dimmed in [null, true]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Column(
                children: dimmed == null
                    ? [
                        PlaylistTile(playlist: _playlist),
                        AlbumTile(album: _album),
                      ]
                    : [
                        PlaylistTile(playlist: _playlist, dimmed: true),
                        AlbumTile(album: _album, dimmed: true),
                      ],
              ),
            ),
          ),
        ),
      );
      final cards = tester.widgetList<KMediaCard>(find.byType(KMediaCard));
      expect(cards.map((c) => c.dimmed), [dimmed ?? false, dimmed ?? false]);
      expect(cards.every((c) => c.onTap != null), isTrue);
    }
  });

  test('an extension reaches the account page and the local day', () {
    expect(openCloudAccountPage, isNotNull);
    expect(localDayProvider, isNotNull);
  });
}
