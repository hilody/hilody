import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/rows/online_favorite_button.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/hilody_ui_finders.dart';
import '../online_ui_support.dart' show sourceId;
import 'menu_support.dart';

const _card = OnlineCard(
  kind: OnlineCardKind.track,
  id: 'blinding-lights',
  title: 'Blinding Lights',
);

AppLocalizations get _en => lookupAppLocalizations(const Locale('en'));

const _heartOn = 'Favorite';

Future<MenuRig> _pump(
  WidgetTester tester, {
  Set<String> favorites = const {},
}) async {
  final rig = MenuRig()..setFavorites(favorites);
  await rig.pump(
    tester,
    const Center(
      child: OnlineFavoriteButton(installId: sourceId, card: _card),
    ),
  );
  await tester.pump();
  return rig;
}

SemanticsFinder get _on => byToggledState(_heartOn);
SemanticsFinder get _off => byToggledState(_heartOn, on: false);

void main() {
  testWidgets('the heart follows the favourites stream', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester);
    expect(_off, findsOneWidget);
    rig.setFavorites({_card.id});
    await tester.pumpAndSettle();
    expect(_on, findsOneWidget);
    rig.setFavorites({'another-song'});
    await tester.pumpAndSettle();
    expect(_off, findsOneWidget);
    handle.dispose();
  });

  testWidgets('a press writes the row and the favourite, and shows the new '
      'value at once', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester);
    rig.writer.gate = Completer<void>();
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    expect(rig.writer.written, [
      [_card.id],
    ]);
    expect(_on, findsOneWidget);
    rig.writer.gate!.complete();
    await tester.pump();
    await tester.pump();
    expect(rig.favorites.calls, hasLength(1));
    expect(rig.favorites.calls.single.$1, [rig.writer.idOf(_card.id)]);
    expect(rig.favorites.calls.single.$2, isTrue);
    rig.setFavorites({_card.id});
    await tester.pumpAndSettle();
    expect(_on, findsOneWidget);
    handle.dispose();
  });

  testWidgets('a favourite is taken out by a press', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester, favorites: {_card.id});
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump();
    expect(rig.writer.written, [
      [_card.id],
    ]);
    expect(rig.favorites.calls, hasLength(1));
    expect(rig.favorites.calls.single.$1, [rig.writer.idOf(_card.id)]);
    expect(rig.favorites.calls.single.$2, isFalse);
    expect(_off, findsOneWidget);
    rig.setFavorites(const {});
    await tester.pump();
    expect(_off, findsOneWidget);
    handle.dispose();
  });

  testWidgets('a double tap during the write is one net change', (
    tester,
  ) async {
    final rig = await _pump(tester);
    rig.writer.gate = Completer<void>();
    await tester.tap(find.byType(KIconButton));
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    rig.writer.gate!.complete();
    rig.writer.gate = null;
    await tester.pump();
    await tester.pump();
    rig.setFavorites({_card.id});
    await tester.pump();
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump();
    // The second tap before the stream agreed was dropped; this one is the
    // next, honest change.
    expect(
      [for (final c in rig.favorites.calls) (c.$1.single, c.$2)],
      [(rig.writer.idOf(_card.id), true), (rig.writer.idOf(_card.id), false)],
    );
  });

  testWidgets('a write that finished but whose stream lags keeps the new '
      'value, and presses are ignored until it agrees', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester);
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_on, findsOneWidget);
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    expect(rig.favorites.calls, hasLength(1));
    rig.setFavorites({_card.id});
    await tester.pumpAndSettle();
    expect(_on, findsOneWidget);
    handle.dispose();
  });

  testWidgets('a stream that never agrees is believed again after a while', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    expect(_on, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(_off, findsOneWidget);
    handle.dispose();
  });

  testWidgets('a failed write goes back and says so', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester);
    rig.writer.failure = StateError('disk');
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_off, findsOneWidget);
    expect(find.text(_en.libraryFavoriteFailed), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a plugin that is gone refuses the write: same toast, no '
      'favourite', (tester) async {
    final handle = tester.ensureSemantics();
    final rig = await _pump(tester);
    rig.writer.failure = const OnlineWriteRefused('plugin gone');
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_off, findsOneWidget);
    expect(find.text(_en.libraryFavoriteFailed), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a failure shows its toast even when the row went away', (
    tester,
  ) async {
    final rig = MenuRig();
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await rig.pump(
      tester,
      Center(
        child: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, on, _) => on
              ? const OnlineFavoriteButton(installId: sourceId, card: _card)
              : const SizedBox(),
        ),
      ),
    );
    await tester.pump();
    rig.writer.gate = Completer<void>();
    rig.writer.failure = StateError('disk');
    await tester.tap(find.byType(KIconButton));
    await tester.pump();
    shown.value = false;
    await tester.pump();
    expect(find.byType(OnlineFavoriteButton), findsNothing);
    rig.writer.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(_en.libraryFavoriteFailed), findsOneWidget);
  });
}
