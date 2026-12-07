import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/library/ui/selection/selection_row.dart';
import 'package:kanaru/src/media/domain/remote_sources.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/blocked_source_support.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  List<TrackInfo> songs,
) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoriteTrackIdsProvider.overrideWith((ref) => Stream.value(const {})),
        ...blockedSourceOverrides(),
      ],
      child: Builder(
        builder: (context) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: buildKanaruTheme(brightness: Brightness.light),
            locale: const Locale('vi'),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ReorderableListView(
                onReorderItem: (_, _) {},
                children: [
                  for (final (i, s) in songs.indexed)
                    SelectedSongRow(key: ValueKey(s.id), info: s, index: i),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump();
  return container;
}

KMediaCard _card(WidgetTester tester, String title) => tester
    .widgetList<KMediaCard>(find.byType(KMediaCard))
    .firstWhere((c) => c.title == title);

void main() {
  final online = onlineSong();
  final local = localSong();

  testWidgets('a playing online row and a local row look as before', (
    tester,
  ) async {
    await _pump(tester, [online, local]);
    expect(_card(tester, online.title).line3, 'Divide');
    expect(_card(tester, online.title).dimmed, isFalse);
    expect(_card(tester, online.title).semanticsNote, 'Nguồn: Audius');
    expect(_card(tester, local.title).semanticsNote, isNull);
  });

  testWidgets('removed and locked rows say why, quietly for Pro', (
    tester,
  ) async {
    final other = onlineSong(id: 3, install: 'inst-2', title: 'Levitating');
    final c = await _pump(tester, [online, other]);
    c
        .read(testSourcesProvider.notifier)
        .set(
          RemoteSources({
            'inst-1': sourceEntry('Audius', live: false),
            'inst-2': sourceEntry('ZingMP3', locked: true),
          }),
        );
    await tester.pump();
    final removed = _card(tester, online.title);
    expect(removed.line3, 'Plugin đã gỡ · Audius');
    expect(removed.broken, isTrue);
    expect(removed.dimmed, isTrue);
    final locked = _card(tester, other.title);
    expect(locked.line3, 'Cần Hilody Pro · ZingMP3');
    expect(locked.broken, isFalse);
    expect(locked.dimmed, isTrue);
  });

  testWidgets('the row comes back when the plugin does', (tester) async {
    final c = await _pump(tester, [online]);
    final sources = c.read(testSourcesProvider.notifier);
    sources.set(removedSources());
    await tester.pump();
    expect(_card(tester, online.title).broken, isTrue);
    sources.set(availableSources());
    await tester.pump();
    expect(_card(tester, online.title).broken, isFalse);
    expect(_card(tester, online.title).line3, 'Divide');
  });
}
