import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/detail/detail_page.dart';
import 'package:hilody/src/online/ui/results/ask_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/rows/online_card_tile.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../settings/ai/ai_skills_host.dart' show loadAppFont;
import 'search_source_support.dart';
import 'search_test_support.dart';

const _typed = 'ed sheeran perfect x';

Future<void> _enter(SearchHost h) async {
  // Mobile drops the focus after a send.
  await h.tester.showKeyboard(h.field);
  await h.tester.testTextInput.receiveAction(TextInputAction.search);
  await h.tester.pumpAndSettle();
}

KChip _chip(WidgetTester t, String label) =>
    t.widget<KChip>(find.widgetWithText(KChip, label));

void main() {
  setUpAll(loadAppFont);

  testWidgets('typing sends nothing; Enter sends once', (tester) async {
    final (h, runner) = await pumpSourceSearch(tester);
    for (var i = 1; i <= _typed.length; i++) {
      await h.type(_typed.substring(0, i));
    }
    expect(runner.calls, isEmpty);
    expect(find.text('Tìm “$_typed” trên YouTube'), findsOneWidget);
    expect(h.search.calls, isEmpty);

    await _enter(h);
    expect(runner.callsOf(youtube, 'music.search'), 1);
    expect(find.text('Shivers 0'), findsOneWidget);
    expect(find.byType(AskRow), findsNothing);
    expect(h.history, [_typed]);
    // No heading of the results page here.
    expect(find.textContaining('Kết quả cho'), findsNothing);

    // Another text: the old results give way, and nothing is sent.
    await h.type('$_typed y');
    expect(find.byType(AskRow), findsOneWidget);
    expect(find.text('Shivers 0'), findsNothing);
    await h.type(_typed);
    expect(find.byType(AskRow), findsOneWidget);
    expect(runner.calls, hasLength(1));

    // The row sends too.
    await h.type('galway girl');
    await tester.tap(find.byType(AskRow));
    await tester.pumpAndSettle();
    expect(runner.callsOf(youtube, 'music.search'), 2);
    await h.end();
  });

  testWidgets('Enter in an empty field sends nothing', (tester) async {
    final (h, runner) = await pumpSourceSearch(tester);
    expect(find.text('Tìm trên YouTube.'), findsOneWidget);
    await _enter(h);
    await h.type('  ');
    await _enter(h);
    expect(runner.calls, isEmpty);
    expect(h.history, isEmpty);
    await h.end();
  });

  testWidgets('a recent search is sent at once', (tester) async {
    final (h, runner) = await pumpSourceSearch(tester, songs: 0);
    await h.type('shivers');
    await _enter(h);
    await h.type('');
    await tester.tap(find.text('shivers'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineCardRow), findsWidgets);
    expect(runner.calls, hasLength(1));
    await h.end();
  });

  testWidgets('kinds the source lacks are dimmed; a chip keeps what was seen', (
    tester,
  ) async {
    final (h, runner) = await pumpSourceSearch(tester);
    await h.type('divide');
    await _enter(h);
    expect(_chip(tester, 'Bài hát').enabled, isTrue);
    expect(_chip(tester, 'Album').enabled, isTrue);
    expect(_chip(tester, 'Nghệ sĩ').enabled, isFalse);
    expect(_chip(tester, 'Playlist').enabled, isFalse);

    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    expect((runner.calls.last.input! as Map)['filter'], 'albums');
    expect(find.text('Divide 0'), findsOneWidget);
    expect(find.text('Shivers 0'), findsNothing);
    await h.end();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'the chips hold their line during the first wait, text x$scale',
      (tester) async {
        final semantics = tester.ensureSemantics();
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final held = Completer<RunOutcome>();
        final (h, runner) = await pumpSourceSearch(tester);
        runner.on(youtube, 'music.search', (_, _) => held.future);
        await h.type('song');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pump();
        await tester.pump();

        final all = find.widgetWithText(KChip, 'Tất cả');
        expect(_chip(tester, 'Tất cả').selected, isTrue);
        expect(_chip(tester, 'Album').enabled, isFalse);
        expect(find.bySemanticsLabel('Album'), findsNothing);
        final album = find.widgetWithText(KChip, 'Album');
        expect(album.hitTestable(), findsNothing);
        final chips = tester.getRect(all);
        final results = tester.getTopLeft(find.byType(CustomScrollView)).dy;

        held.complete(sourceAnswer());
        await tester.pumpAndSettle();
        expect(tester.getRect(all), chips);
        expect(tester.getTopLeft(find.byType(CustomScrollView)).dy, results);
        expect(_chip(tester, 'Album').enabled, isTrue);
        expect(album.hitTestable(), findsOneWidget);
        semantics.dispose();
        await h.end();
      },
    );
  }

  testWidgets('offline and nothing found point back to the places', (
    tester,
  ) async {
    final (h, runner) = await pumpSourceSearch(
      tester,
      answer: const RunScriptError(
        RunErrorKind.network,
        'm',
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    await h.type('shivers');
    await _enter(h);
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(find.text('Chọn Thư viện để tìm nhạc trong máy.'), findsOneWidget);

    runner.answer(youtube, 'music.search', const RunOk('{"items": []}'));
    // Enter on the same text tries the failed search again.
    await _enter(h);
    expect(find.text('Không tìm thấy “shivers” trên YouTube.'), findsOneWidget);
    // One message is the whole page.
    expect(find.text('Có kết quả'), findsNothing);
    expect(
      find.text('Thử từ khoá khác, hoặc chọn nơi tìm khác.'),
      findsOneWidget,
    );
    await h.end();
  });

  testWidgets('Back from an album keeps the scroll, the chip and no keyboard', (
    tester,
  ) async {
    final (h, runner) = await pumpSourceSearch(
      tester,
      answer: sourceAnswer(albums: 30),
    );
    await h.type('shivers');
    await _enter(h);
    await tester.tap(find.widgetWithText(KChip, 'Album'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Divide 0'), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Divide 0').hitTestable(), findsNothing);
    final album = find.byType(OnlineCardTile).hitTestable().first;
    final title = tester.widget<OnlineCardTile>(album).card.title;
    final top = tester.getTopLeft(find.text(title)).dy;
    final runs = runner.calls.length;

    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineDetailPage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(OnlineDetailPage), findsNothing);
    expect(tester.getTopLeft(find.text(title)).dy, top);
    expect(_chip(tester, 'Album').selected, isTrue);
    expect(h.fieldFocus.hasFocus, isFalse);
    expect(
      runner.calls.skip(runs).where((c) => c.script == 'music.search'),
      isEmpty,
    );
    await h.end();
  });

  testWidgets('a late answer never shows under another place', (tester) async {
    final held = Completer<RunOutcome>();
    final (h, runner) = await pumpSourceSearch(tester);
    runner.on(youtube, 'music.search', (_, _) => held.future);
    await h.type('song');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    // The grey frame of a search under way never settles.
    await tester.pump();

    await tester.tap(byIconButton('Nơi tìm: YouTube'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(SelectionRow, 'Thư viện'));
    await tester.pumpAndSettle();
    held.complete(sourceAnswer());
    await tester.pumpAndSettle();
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Shivers 0'), findsNothing);
    await h.end();
  });

  testWidgets('desktop: ↓ reaches a source row or card, ↑ returns', (
    tester,
  ) async {
    final (h, _) = await pumpSourceSearch(
      tester,
      width: 1280,
      answer: sourceAnswer(rows: 30),
    );
    await h.type('shivers');
    await _enter(h);
    // The chips start where the results do, not in the middle of the page.
    expect(
      tester.getTopLeft(find.widgetWithText(KChip, 'Tất cả')).dx,
      tester.getTopLeft(find.byType(OnlineCardRow).first).dx,
    );
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    String? row() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<OnlineCardRow>()
        ?.card
        .title;
    await key(LogicalKeyboardKey.arrowDown);
    expect(row(), 'Shivers 0');
    await key(LogicalKeyboardKey.arrowDown);
    expect(row(), 'Shivers 1');
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.arrowUp);
    expect(h.fieldFocus.hasFocus, isTrue);
    await h.end();
  });

  testWidgets('a failed source keeps its line, without "Có kết quả" and '
      'whatever every place chose', (tester) async {
    final settings = await storedPlace('plugin:$youtube');
    await settings.write('search.onlyResults', true);
    final (h, runner) = await pumpSourceSearch(
      tester,
      settings: settings,
      answer: const RunScriptError(RunErrorKind.server, 'm'),
    );
    await h.type('shivers');
    await _enter(h);
    expect(find.text('Không trả lời'), findsOneWidget);
    expect(find.text('Có kết quả'), findsNothing);
    expect(find.text('Đã ghim'), findsNothing);
    expect(runner.calls, hasLength(1));

    runner.answer(youtube, 'music.search', sourceAnswer());
    await tester.tap(byIconButton('Thử lại YouTube'));
    await tester.pumpAndSettle();
    expect(find.text('Không trả lời'), findsNothing);
    expect(find.text('Shivers 0'), findsOneWidget);
    expect(find.text('Có kết quả'), findsNothing);
    expect(runner.calls, hasLength(2));
    await h.end();
  });

  const refused =
      'YouTube không nhận đăng nhập hoặc khoá đã lưu. Mở trang plugin để sửa.';
  for (final (name, answer, line, retries, action)
      in <(String, RunOutcome, String, bool, String?)>[
        ('busy', const RunBusy(), 'YouTube đang bận.', true, null),
        (
          'insecure',
          const RunScriptError(
            RunErrorKind.network,
            'm',
            fetchFailure: FetchFailureInfo(kind: FetchFailureKind.tls),
          ),
          'Không tạo được kết nối bảo mật tới YouTube.',
          true,
          null,
        ),
        (
          'refused sign-in',
          const RunScriptError(RunErrorKind.auth, 'm'),
          refused,
          false,
          null,
        ),
        (
          'unreadable data',
          const RunUnavailable(RunUnavailableReason.noScript),
          'YouTube trả về dữ liệu không đọc được',
          false,
          'Kiểm tra cập nhật',
        ),
      ]) {
    testWidgets('a failed source says why: $name', (tester) async {
      final semantics = tester.ensureSemantics();
      final (h, _) = await pumpSourceSearch(tester, answer: answer);
      await h.type('shivers');
      await _enter(h);
      expect(find.text(line), findsOneWidget);
      expect(find.text('Không trả lời'), findsNothing);
      expect(
        byIconButton('Thử lại YouTube'),
        retries ? findsOneWidget : findsNothing,
      );
      if (action != null) expect(find.text(action), findsOneWidget);
      // A screen reader hears the line when it appears.
      expect(
        tester.getSemantics(find.text('YouTube').last),
        isSemantics(isLiveRegion: true),
      );
      semantics.dispose();
      await h.end();
    });
  }

  testWidgets('sent again, no row of a list scrolled away moves', (
    tester,
  ) async {
    final (h, runner) = await pumpSourceSearch(tester, place: 'all');
    runner.answer(
      youtube,
      'music.search',
      const RunScriptError(RunErrorKind.server, 'm'),
    );
    tester.view.physicalSize = const Size(412, 500);
    await h.type('song');
    await _enter(h);
    final list = find.byType(CustomScrollView).last;
    final position = tester.widget<CustomScrollView>(list).controller!;
    await tester.drag(list, const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(position.offset, greaterThan(0));
    final top = tester.getTopLeft(find.text('Song 1')).dy;

    runner.answer(youtube, 'music.search', sourceAnswer());
    await _enter(h);
    // The line of the failed source above it has gone.
    expect(find.text('Không trả lời'), findsNothing);
    expect(tester.getTopLeft(find.text('Song 1')).dy, top);
    await h.end();
  });

  testWidgets('the library alone has no "Có kết quả"', (tester) async {
    final (h, _) = await pumpSourceSearch(tester, place: 'library');
    await h.type('song');
    await _enter(h);
    expect(find.text('Song 1'), findsOneWidget);
    expect(find.text('Có kết quả'), findsNothing);
    await h.end();
  });
}
