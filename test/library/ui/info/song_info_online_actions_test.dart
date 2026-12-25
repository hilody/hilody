import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'song_info_fixtures.dart';
import 'song_info_harness.dart';
import 'song_info_online_rig.dart';
import 'song_info_online_support.dart';

const _url = 'https://music.audius.co/the-weeknd/blinding-lights';

Finder get _page => find.byType(KOverlayPageScope);

/// The row of the web link: the nearest [KInfoRow] above its text.
Finder get _linkRow =>
    find.ancestor(of: find.text(_url), matching: find.byType(KInfoRow));

void main() {
  for (final (shell, size) in shells) {
    group('web link row, $shell', () {
      testWidgets('buttons sit where the path row puts them', (tester) async {
        await openOnline(tester, size: size);
        final row = tester.getRect(_linkRow);
        final text = tester.getRect(find.text(_url));
        final copy = tester.getRect(byIconButton('Copy link'));
        final open = tester.getRect(byIconButton('Open on Audius'));
        expect(copy.left, lessThan(open.left));
        if (shell == 'phone') {
          // Their own row under the text, aligned to the end.
          expect(copy.top, greaterThanOrEqualTo(text.bottom - 1));
          expect(open.top, copy.top);
          expect(row.right - open.right, lessThan(24));
        } else {
          // At the end of the line, level with the text.
          expect(copy.left, greaterThan(text.left));
          expect(open.center.dy, inInclusiveRange(text.top, text.bottom));
          expect(row.right - open.right, lessThan(60));
        }
      });

      testWidgets('copy puts the link on the clipboard and says so', (
        tester,
      ) async {
        final box = watchClipboard(tester);
        await openOnline(tester, size: size);
        await tester.tap(byIconButton('Copy link'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(box, [_url]);
        expect(find.text('Link copied'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('a refused clipboard says so, not "copied"', (tester) async {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              throw PlatformException(code: 'denied');
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await openOnline(tester, size: size);
        await tester.tap(byIconButton('Copy link'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNotNull);
        expect(find.text('Could not copy'), findsOneWidget);
        expect(find.text('Link copied'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('open hands the link to the system and stays quiet', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size);
        await tester.tap(byIconButton('Open on Audius'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(r.opener.opened, [Uri.parse(_url)]);
        expect(find.text('Could not open the link'), findsNothing);
        expect(_page, findsOneWidget);
      });

      testWidgets('a link nothing could open says so', (tester) async {
        final r = await openOnline(tester, size: size);
        r.opener.answer = Completer<bool>()..complete(false);
        await tester.tap(byIconButton('Open on Audius'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Could not open the link'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('the page closed meanwhile: no message, no error', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size);
        r.opener.hold();
        await tester.tap(byIconButton('Open on Audius'));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_page, findsNothing);
        r.opener.answer.complete(false);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Could not open the link'), findsNothing);
        expect(tester.takeException(), isNull);
        await r.h.opened;
      });

      testWidgets('a removed plugin: the link copies and opens, plain name', (
        tester,
      ) async {
        final box = watchClipboard(tester);
        final r = await openOnline(
          tester,
          size: size,
          sources: RemoteSources({
            'inst-1': const RemoteSourceEntry(
              name: 'Audius',
              live: false,
              account: null,
              locked: false,
            ),
          }),
        );
        await tester.tap(byIconButton('Copy link'));
        await tester.tap(byIconButton('Open on Audius'));
        await tester.pump();
        expect(box, [_url]);
        expect(r.opener.opened, [Uri.parse(_url)]);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('a source of no known name opens "the link"', (tester) async {
        await openOnline(tester, size: size, sources: RemoteSources({}));
        expect(byIconButton('Open link'), findsOneWidget);
        expect(byIconButton('Open on Audius'), findsNothing);
      });

      testWidgets('a 2000 character link wraps without overflow', (
        tester,
      ) async {
        final long = 'https://music.audius.co/${'a' * 1976}';
        expect(long.length, 2000);
        await openOnline(
          tester,
          size: Size(size.width, 9000),
          details: onlineDetails(webUrl: long),
          facts: linkedFacts(webLink: long),
        );
        expect(find.text(long), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(byIconButton('Open on Audius'), findsOneWidget);
      });

      testWidgets('200 % text: rows stack and nothing overflows', (
        tester,
      ) async {
        await openOnline(tester, size: Size(size.width, 9000), textScale: 2);
        expect(tester.takeException(), isNull);
        expect(link('Audius'), findsOneWidget);
        expect(link('The Weeknd'), findsOneWidget);
        expect(byIconButton('Copy link'), findsOneWidget);
        // The label is above the value, not beside it.
        expect(
          tester.getTopLeft(find.text('Plugin')).dy,
          lessThan(tester.getTopLeft(link('Audius')).dy),
        );
      });
    });

    group('copy of plain rows, $shell', () {
      testWidgets('plain artist text copies', (tester) async {
        final box = watchClipboard(tester);
        await openOnline(
          tester,
          size: size,
          facts: linkedFacts(artists: false, album: false),
        );
        final at = find.text('The Weeknd, Doja Cat');
        if (shell == 'phone') {
          await tester.longPress(at);
        } else {
          await hover(tester, at);
          await tester.tap(byIconButton('Copy'));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(box, ['The Weeknd, Doja Cat']);
        expect(find.text('Copied: The Weeknd, Doja Cat'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('the track id copies', (tester) async {
        final box = watchClipboard(tester);
        await openOnline(tester, size: size);
        final at = find.text('D7KyD');
        if (shell == 'phone') {
          await tester.longPress(at);
        } else {
          await hover(tester, at);
          await tester.tap(byIconButton('Copy'));
        }
        await tester.pump();
        expect(box, ['D7KyD']);
        await tester.pump(const Duration(seconds: 5));
      });
    });

    group('live, $shell', () {
      testWidgets('plugin removed and reinstalled while open', (tester) async {
        final r = await openOnline(tester, size: size);
        expect(find.text('Plugin Audius removed'), findsNothing);
        expect(link('Audius'), findsOneWidget);

        r.sources(
          RemoteSources({
            'inst-1': const RemoteSourceEntry(
              name: 'Audius',
              live: false,
              account: null,
              locked: false,
            ),
          }),
        );
        r.facts(linkedFacts(artists: false, album: false));
        await tester.pump();
        await tester.pump();
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(link('Audius'), findsNothing);
        expect(link('The Weeknd'), findsNothing);
        expect(find.byType(KSourceAvatar), findsNothing);

        r.sources(availableSources());
        r.facts(linkedFacts());
        await tester.pump();
        await tester.pump();
        expect(find.text('Plugin Audius removed'), findsNothing);
        expect(link('Audius'), findsOneWidget);
        expect(link('The Weeknd'), findsOneWidget);
        expect(find.byType(KSourceAvatar), findsOneWidget);
      });

      testWidgets('the source state alone moves the notice and the row', (
        tester,
      ) async {
        // The facts of the port do not change: only the plugin rows do.
        final r = await openOnline(tester, size: size);
        r.sources(
          RemoteSources({
            'inst-1': const RemoteSourceEntry(
              name: 'Audius',
              live: false,
              account: null,
              locked: false,
            ),
          }),
        );
        await tester.pump();
        await tester.pump();
        expect(find.text('Plugin Audius removed'), findsOneWidget);
        expect(link('Audius'), findsNothing);
        r.sources(availableSources());
        await tester.pump();
        await tester.pump();
        expect(find.text('Plugin Audius removed'), findsNothing);
        expect(link('Audius'), findsOneWidget);
        // A renamed plugin shows its new name.
        r.sources(RemoteSources({'inst-1': sourceEntry('Audius Music')}));
        await tester.pump();
        await tester.pump();
        expect(link('Audius Music'), findsOneWidget);
      });

      testWidgets('locked while open: the row stays a normal link', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size);
        r.sources(lockedSources());
        await tester.pump();
        await tester.pump();
        expect(link('Audius'), findsOneWidget);
        expect(find.textContaining('removed'), findsNothing);
      });

      testWidgets('the link appears and goes with the port; id follows', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size);
        r.facts(linkedFacts(webLink: null));
        await tester.pump();
        expect(find.text('Link'), findsNothing);
        r.facts(linkedFacts());
        await tester.pump();
        expect(find.text('Link'), findsOneWidget);
        await r.emit(onlineDetails(locator: 'X9'));
        expect(find.text('X9'), findsOneWidget);
        expect(find.text('D7KyD'), findsNothing);
      });
    });

    group('opening a page, $shell', () {
      testWidgets('an artist link pushes the page with its name', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size, routed: true);
        await tester.tap(link('Doja Cat'));
        await tester.pumpAndSettle();
        expect(_page, findsNothing);
        expect(r.h.pushed.last, (
          '/online/source/inst-1/artist/a2',
          'Doja Cat',
        ));
        r.h.router!.pop();
        await tester.pumpAndSettle();
        expect(find.text('open'), findsOneWidget);
        await r.h.opened;
      });

      testWidgets('the album link pushes its page with the stored name', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size, routed: true);
        await tester.tap(link('After Hours'));
        await tester.pumpAndSettle();
        expect(r.h.pushed.last, (
          '/online/source/inst-1/album/b1',
          'After Hours',
        ));
        await r.h.opened;
      });

      testWidgets('the plugin link opens its plugin page, no name', (
        tester,
      ) async {
        final r = await openOnline(tester, size: size, routed: true);
        await tester.tap(link('Audius'));
        await tester.pumpAndSettle();
        expect(r.h.pushed.last, ('/settings/plugins/p/inst-1', null));
        await r.h.opened;
      });

      testWidgets('a local song link carries no name', (tester) async {
        final r = await openOnline(
          tester,
          size: size,
          routed: true,
          details: fullDetails(id: 7),
        );
        await tester.tap(link('Ballad'));
        await tester.pumpAndSettle();
        expect(r.h.pushed.single.$2, isNull);
        await r.h.opened;
      });
    });

    group('focus, $shell', () {
      testWidgets('opened with the mouse or touch: nothing is focused', (
        tester,
      ) async {
        await openOnline(tester, size: size);
        expect(focusName(), anyOf('none', 'other'));
      });

      testWidgets('a click on a button leaves nothing focused', (tester) async {
        await openOnline(tester, size: size);
        await click(tester, byIconButton('Copy link'));
        await tester.pump();
        expect(focusName(), anyOf('none', 'other'));
      });

      testWidgets('opened with the keyboard: header first, then body order', (
        tester,
      ) async {
        await openOnline(tester, size: size, viaKeyboard: true);
        final seen = <String>[focusName()];
        // A button of the header, not the body.
        expect(seen.single, isNot(anyOf('none', 'other', startsWith('link'))));
        for (var i = 0; i < 14; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          seen.add(focusName());
        }
        expect(seen, contains('More options'));
        final from = seen.indexOf('link The Weeknd');
        expect(from, greaterThan(0));
        expect(seen.sublist(from, from + 6), [
          'link The Weeknd',
          'link Doja Cat',
          'link After Hours',
          'link Audius',
          'Copy link',
          'Open on Audius',
        ]);
      });
    });

    group('semantics, $shell', () {
      testWidgets('rows read "label: value", links read as links', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await openOnline(
          tester,
          size: size,
          facts: linkedFacts(artists: false, album: false),
        );
        expect(find.bySemanticsLabel('Track ID: D7KyD'), findsOneWidget);
        expect(find.bySemanticsLabel('Album: After Hours'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Artist: The Weeknd, Doja Cat'),
          findsOneWidget,
        );
        final plugin = find.bySemanticsLabel('Open plugin page Audius');
        expect(plugin, findsOneWidget);
        expect(
          tester.getSemantics(plugin),
          isSemantics(
            label: 'Open plugin page Audius',
            isLink: true,
            hasTapAction: true,
          ),
        );
        semantics.dispose();
      });

      testWidgets('linked artists and album are separate links', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await openOnline(tester, size: size);
        for (final (_, label) in [
          ('The Weeknd', 'Open artist page The Weeknd'),
          ('Doja Cat', 'Open artist page Doja Cat'),
          ('After Hours', 'Open album page After Hours'),
        ]) {
          final node = find.bySemanticsLabel(label);
          expect(node, findsOneWidget, reason: label);
          expect(
            tester.getSemantics(node),
            isSemantics(label: label, isLink: true, hasTapAction: true),
          );
        }
        // The plain ", " is not read out.
        expect(find.bySemanticsLabel(', '), findsNothing);
        semantics.dispose();
      });
    });
  }
}
