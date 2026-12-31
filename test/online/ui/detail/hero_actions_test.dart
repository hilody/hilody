import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet;
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/state/actions/online_copy_link.dart';
import 'package:hilody/src/online/state/actions/online_radio.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/detail/detail_hero_actions.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../../../support/icon_button_finders.dart';

import 'package:hilody_ui/hilody_ui.dart' show KIcons, KMenuActionBar;

import 'detail_support.dart';

final _l10n = lookupAppLocalizations(const Locale('vi'));

const _link = 'https://music.audius.co/the-weeknd/after-hours';
const _head = DetailHeader(title: 'After Hours', webUrl: _link);

/// Records radio starts; answers with [result].
class _FakeRadio implements OnlineRadio {
  final starts = <({String seed, String source, RunCancel cancel})>[];
  OnlinePlayResult result = OnlinePlayResult.played;

  @override
  Future<OnlinePlayResult> start(
    String installId,
    DeclaredScripts scripts,
    OnlineCard seed,
    String sourceName, {
    required RunCancel cancel,
  }) async {
    starts.add((seed: seed.id, source: sourceName, cancel: cancel));
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A page of another kind of thing only: a hero, but nothing to play.
const _shelfOnly = [
  PageSection(
    title: 'Album',
    layout: SectionLayout.shelf,
    cards: [
      OnlineCard(kind: OnlineCardKind.album, id: 'al1', title: 'Dawn FM'),
    ],
  ),
];

class _FakeSaved implements SavedItems {
  _FakeSaved(this.saved);

  final bool saved;

  @override
  Stream<bool> watchSaved(SavedRef ref) => Stream.value(saved);

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async => saved ? {...remoteIds} : {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Rig {
  _Rig({this.copyable = true, this.saved = false});

  final bool copyable;
  final bool saved;
  final radio = _FakeRadio();
  final clipboard = <String>[];
  late DetailHarness h;

  Future<void> open(
    WidgetTester tester, {
    OnlineCapabilities capabilities = const OnlineCapabilities(
      album: true,
      artist: true,
      related: true,
    ),
    int rows = 3,
    List<OnlineCard>? tracks,
    DetailHeader head = _head,
    List<PageSection> sections = const [],
    double width = 412,
  }) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );
    h = await pumpDetail(
      tester,
      nameHint: 'After Hours',
      width: width,
      height: 1400,
      capabilities: capabilities,
      overrides: [
        onlineRadioProvider.overrideWithValue(radio),
        savedItemsProvider.overrideWithValue(_FakeSaved(saved)),
        copyableLinkProvider.overrideWith((ref, key) async => copyable),
      ],
    );
    await h.answer(
      tester,
      answerWith(
        head: head,
        sections: sections,
        tracks: tracks ?? [for (var i = 0; i < rows; i++) albumSong(i)],
      ),
    );
    // The link rule answers after the page is built and rebuilds it a frame
    // later.
    await tester.pump();
    await tester.pumpAndSettle();
  }
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(byIconButton(_l10n.libraryMenuMore).first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pumpAndSettle();
}

/// A row of the menu: the page behind it has a Play button of its own.
Finder _row(String label) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(label));

Future<void> _openAdvanced(WidgetTester tester) async {
  await tester.tap(_row(_l10n.libraryMenuAdvanced));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('play, shuffle and ⋮ are one row on a 360 dp phone', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester, width: 360);
    final tops = {
      for (final f in [
        find.byIcon(KIcons.play),
        find.byTooltip(_l10n.libraryShuffle),
        byIconButton(_l10n.libraryMenuMore).first,
      ])
        tester.getCenter(f).dy,
    };
    expect(tops, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ⋮ holds everything the old buttons did', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _openMenu(tester);
    final rows = [
      _l10n.libraryPlay,
      _l10n.libraryShuffle,
      _l10n.libraryMenuAddToLibrary,
      _l10n.onlinePageRadio,
    ];
    final tops = [for (final t in rows) tester.getTopLeft(_row(t)).dy];
    expect(tops, [...tops]..sort());
    expect(
      _row(_l10n.onlinePageRadioHint('After Hours', 'Audius')),
      findsOneWidget,
    );
    for (final slot in [
      _l10n.libraryMenuPlayNext,
      _l10n.libraryMenuAddToQueueEnd,
      _l10n.libraryMenuAddToPlaylist,
    ]) {
      expect(byMenuAction(slot), findsOneWidget, reason: slot);
    }
    expect(
      bySheetIconButton(
        '${_l10n.libraryMenuFavoriteAll}, ${_l10n.onlinePageBarNoFavoriteAll}',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(KIcons.startRadio), findsOneWidget);
    await _openAdvanced(tester);
    for (final row in [
      _l10n.onlineSaveAsNewPlaylist,
      _l10n.libraryMenuCopy,
      _l10n.libraryInfoOpenOn('Audius'),
    ]) {
      expect(_row(row), findsOneWidget, reason: row);
    }
  });

  testWidgets('Phát and Phát ngẫu nhiên in the ⋮ play what the buttons '
      'play', (tester) async {
    final r = _Rig();
    await r.open(tester);
    for (final (label, shuffle) in [
      (_l10n.libraryPlay, false),
      (_l10n.libraryShuffle, true),
    ]) {
      await _openMenu(tester);
      await tester.tap(_row(label));
      await tester.pumpAndSettle();
      final call = r.h.play.calls.last;
      expect(call.shuffle, shuffle);
      expect(call.tapped == null, !shuffle);
      expect(call.cards, hasLength(3));
      expect(call.page, (kind: OnlineCardKind.album, title: 'After Hours'));
    }
    expect(r.h.play.calls, hasLength(2));
  });

  testWidgets('no related script, no radio row', (tester) async {
    final r = _Rig();
    await r.open(tester, capabilities: bothPages);
    await _openMenu(tester);
    expect(_row(_l10n.onlinePageRadio), findsNothing);
    await _openAdvanced(tester);
    expect(_row(_l10n.onlineSaveAsNewPlaylist), findsOneWidget);
  });

  testWidgets('no track loaded: play dimmed with the reason, no bar', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester, rows: 0, sections: _shelfOnly);
    final actions = tester.widget<DetailHeroActions>(
      find.byType(DetailHeroActions),
    );
    expect(actions.canPlay, isFalse);
    await _openMenu(tester);
    expect(_row(_l10n.libraryPlay), findsOneWidget);
    expect(_row(_l10n.libraryShuffle), findsOneWidget);
    expect(_row(_l10n.libraryNothingToPlay), findsNWidgets(2));
    expect(_row(_l10n.libraryMenuCopy), findsOneWidget);
    expect(_row(_l10n.libraryMenuAdvanced), findsNothing);
    expect(_row(_l10n.onlineSaveAsNewPlaylist), findsNothing);
    expect(find.byType(KMenuActionBar), findsNothing);
  });

  testWidgets('a saved page with no track and no link keeps the ⋮ to leave '
      'the library', (tester) async {
    final r = _Rig(copyable: false, saved: true);
    await r.open(tester, rows: 0, sections: _shelfOnly);
    await _openMenu(tester);
    expect(_row(_l10n.libraryMenuRemoveFromLibrary), findsOneWidget);
  });

  testWidgets('no track and no row to offer: no ⋮', (tester) async {
    final r = _Rig(copyable: false);
    await r.open(tester, rows: 0, sections: _shelfOnly);
    expect(find.byType(DetailHeroActions), findsOneWidget);
    expect(byIconButton(_l10n.libraryMenuMore), findsNothing);
  });

  testWidgets('radio starts from the first loaded track of this source', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    await _openMenu(tester);
    await tester.tap(_row(_l10n.onlinePageRadio));
    await tester.pump();
    expect(r.radio.starts.single.seed, 't0');
    expect(r.radio.starts.single.source, 'Audius');
  });

  testWidgets('radio skips a live station and seeds from the first song '
      'with a duration', (tester) async {
    final r = _Rig();
    await r.open(tester, tracks: [albumSong(0, duration: null), albumSong(1)]);
    await _openMenu(tester);
    await tester.tap(_row(_l10n.onlinePageRadio));
    await tester.pump();
    expect(r.radio.starts.single.seed, 't1');
  });

  testWidgets('only live stations loaded: no radio button', (tester) async {
    final r = _Rig();
    await r.open(tester, tracks: [albumSong(0, duration: null)]);
    await _openMenu(tester);
    expect(_row(_l10n.onlinePageRadio), findsNothing);
  });

  testWidgets('a radio that fails says playback could not start', (
    tester,
  ) async {
    final r = _Rig();
    r.radio.result = OnlinePlayResult.failed;
    await r.open(tester);
    await _openMenu(tester);
    await tester.tap(_row(_l10n.onlinePageRadio));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.libraryPlayFailed), findsOneWidget);
  });

  testWidgets('leaving the page ends the radio run', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await _openMenu(tester);
    await tester.tap(_row(_l10n.onlinePageRadio));
    await tester.pump();
    final cancel = r.radio.starts.single.cancel;
    expect(cancel.isCancelled, isFalse);
    unawaited(r.h.router.push('/online'));
    r.h.router.go('/online');
    await tester.pumpAndSettle();
    expect(cancel.isCancelled, isTrue);
  });

  testWidgets('copy link puts the link on the clipboard and says so', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    await _openMenu(tester);
    await _openAdvanced(tester);
    await tester.tap(_row(_l10n.libraryMenuCopy));
    await tester.pumpAndSettle();
    await tester.tap(_row(_link));
    await tester.pumpAndSettle();
    expect(r.clipboard, [_link]);
    expect(find.text(_l10n.onlineMenuLinkCopied), findsOneWidget);
  });

  testWidgets('a link that fails the rule (a key in it) has no rows', (
    tester,
  ) async {
    final r = _Rig(copyable: false);
    await r.open(tester);
    await _openMenu(tester);
    await _openAdvanced(tester);
    expect(_row(_l10n.libraryInfoOpenOn('Audius')), findsNothing);
    // The album's name is the only thing left to copy: a direct row.
    expect(
      _row(
        _l10n.libraryMenuCopyItem(
          _l10n.libraryMenuCopyFieldAlbumName.toLowerCase(),
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a page with no link has no Advanced', (tester) async {
    final r = _Rig();
    await r.open(
      tester,
      capabilities: bothPages,
      head: const DetailHeader(title: 'After Hours'),
    );
    await _openMenu(tester);
    expect(_row(_l10n.libraryMenuAdvanced), findsNothing);
  });
}
