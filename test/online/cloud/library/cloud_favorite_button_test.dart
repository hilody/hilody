import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Counts every call; the button must make none while the state is unknown.
class _SpyWriter implements BrowseTrackWriter {
  var calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls++;
    return super.noSuchMethod(invocation);
  }
}

const _song = CloudSongItem(
  accountUid: 'sub-1',
  locator: 's-1',
  relPath: '',
  serverTags: CloudSongTags(title: 'Blinding Lights', artists: ['The Weeknd']),
);

Future<_SpyWriter> _pumpButton(
  WidgetTester tester,
  Stream<Set<String>> favorites,
) async {
  final writer = _SpyWriter();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        cloudFavoriteLocatorsProvider('sub-1').overrideWith((_) => favorites),
        browseTrackWriterProvider.overrideWithValue(writer),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: CloudFavoriteButton(accountUid: 'sub-1', song: _song),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return writer;
}

KIconButton _button(WidgetTester tester) =>
    tester.widget<KIconButton>(find.byType(KIconButton));

Future<void> _expectDead(WidgetTester tester, _SpyWriter writer) async {
  expect(_button(tester).onPressed, isNull);
  expect(_button(tester).selected, isFalse);
  await tester.tap(find.byType(KIconButton));
  await tester.pump();
  expect(writer.calls, 0);
}

void main() {
  testWidgets('a loading favourites stream disables the heart', (tester) async {
    final favorites = StreamController<Set<String>>();
    addTearDown(favorites.close);
    final writer = await _pumpButton(tester, favorites.stream);
    await _expectDead(tester, writer);

    favorites.add({'s-1'});
    await tester.pumpAndSettle();
    expect(_button(tester).onPressed, isNotNull);
    expect(_button(tester).selected, isTrue);
  });

  testWidgets('a failed favourites stream disables the heart', (tester) async {
    final favorites = StreamController<Set<String>>();
    addTearDown(favorites.close);
    final writer = await _pumpButton(tester, favorites.stream);
    favorites.add({'s-1'});
    await tester.pumpAndSettle();

    favorites.addError(StateError('db'));
    await tester.pumpAndSettle();
    await _expectDead(tester, writer);
  });
}
