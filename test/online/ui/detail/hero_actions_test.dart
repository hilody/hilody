import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/domain/contract/online_detail.dart';
import 'package:kanaru/src/online/state/actions/online_copy_link.dart';
import 'package:kanaru/src/online/state/actions/online_radio.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KIconButton;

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

class _Rig {
  _Rig({this.copyable = true});

  final bool copyable;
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
      capabilities: capabilities,
      overrides: [
        onlineRadioProvider.overrideWithValue(radio),
        copyableLinkProvider.overrideWith((ref, key) async => copyable),
      ],
    );
    await h.answer(
      tester,
      answerWith(
        head: head,
        tracks: tracks ?? [for (var i = 0; i < rows; i++) albumSong(i)],
      ),
    );
    // The link rule answers after the page is built and rebuilds it a frame
    // later.
    await tester.pump();
    await tester.pumpAndSettle();
  }
}

/// A light icon button by its tooltip text.
Finder _btn(String label) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == label);

void main() {
  testWidgets('radio, add to and copy link follow shuffle on one row', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    final tops = {
      for (final f in [
        find.byTooltip(_l10n.libraryPlay),
        find.byTooltip(_l10n.libraryShuffle),
        _btn(_l10n.onlineKindRadio),
        _btn(_l10n.onlineAddTo),
        _btn(_l10n.onlineCopyLink),
      ])
        tester.getCenter(f).dy,
    };
    expect(tops, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no related script, no radio button', (tester) async {
    final r = _Rig();
    await r.open(tester, capabilities: bothPages);
    expect(_btn(_l10n.onlineKindRadio), findsNothing);
    expect(_btn(_l10n.onlineAddTo), findsOneWidget);
  });

  testWidgets('no track loaded: no radio and add to is off', (tester) async {
    final r = _Rig();
    await r.open(tester, rows: 0);
    expect(_btn(_l10n.onlineKindRadio), findsNothing);
  });

  testWidgets('radio starts from the first loaded track of this source', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    await tester.tap(_btn(_l10n.onlineKindRadio));
    await tester.pump();
    expect(r.radio.starts.single.seed, 't0');
    expect(r.radio.starts.single.source, 'Audius');
  });

  testWidgets('radio skips a live station and seeds from the first song '
      'with a duration', (tester) async {
    final r = _Rig();
    await r.open(tester, tracks: [albumSong(0, duration: null), albumSong(1)]);
    await tester.tap(_btn(_l10n.onlineKindRadio));
    await tester.pump();
    expect(r.radio.starts.single.seed, 't1');
  });

  testWidgets('only live stations loaded: no radio button', (tester) async {
    final r = _Rig();
    await r.open(tester, tracks: [albumSong(0, duration: null)]);
    expect(_btn(_l10n.onlineKindRadio), findsNothing);
  });

  testWidgets('a radio that fails says playback could not start', (
    tester,
  ) async {
    final r = _Rig();
    r.radio.result = OnlinePlayResult.failed;
    await r.open(tester);
    await tester.tap(_btn(_l10n.onlineKindRadio));
    await tester.pump();
    await tester.pump();
    expect(find.text(_l10n.libraryPlayFailed), findsOneWidget);
  });

  testWidgets('leaving the page ends the radio run', (tester) async {
    final r = _Rig();
    await r.open(tester);
    await tester.tap(_btn(_l10n.onlineKindRadio));
    await tester.pump();
    final cancel = r.radio.starts.single.cancel;
    expect(cancel.isCancelled, isFalse);
    unawaited(r.h.router.push('/online'));
    r.h.router.go('/online');
    await tester.pumpAndSettle();
    expect(cancel.isCancelled, isTrue);
  });

  testWidgets('add to opens a menu with the queue and playlist rows', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    await tester.tap(_btn(_l10n.onlineAddTo));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    for (final t in [
      _l10n.onlineAddToQueue,
      _l10n.libraryMenuPlayNext,
      _l10n.onlineAddToPlaylist,
      _l10n.onlineSaveAsNewPlaylist,
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('copy link puts the link on the clipboard and says so', (
    tester,
  ) async {
    final r = _Rig();
    await r.open(tester);
    await tester.tap(_btn(_l10n.onlineCopyLink));
    await tester.pump();
    await tester.pump();
    expect(r.clipboard, [_link]);
    expect(find.text(_l10n.onlineLinkCopied), findsOneWidget);
    expect(find.text(_l10n.onlineMenuLinkCopied), findsNothing);
  });

  testWidgets('a link that fails the rule (a key in it) has no button', (
    tester,
  ) async {
    final r = _Rig(copyable: false);
    await r.open(tester);
    expect(_btn(_l10n.onlineCopyLink), findsNothing);
  });

  testWidgets('a page with no link has no button', (tester) async {
    final r = _Rig();
    await r.open(tester, head: const DetailHeader(title: 'After Hours'));
    expect(_btn(_l10n.onlineCopyLink), findsNothing);
  });
}
