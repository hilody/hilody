import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';

import '../../state/browse/browse_fixtures.dart' show failed;

import 'package:kanaru/src/online/ui/source/refresh_keys.dart';
import 'package:material_ui/material_ui.dart' show Text;

import 'more_page_support.dart';

void main() {
  testWidgets('F5 on the more page does not refresh the page below', (
    tester,
  ) async {
    var below = 0;
    final env = await openMore(
      tester,
      width: 1280,
      rootBody: (_) =>
          RefreshKeys(onRefresh: () => below++, child: const Text('below')),
    );
    await answerMore(tester, env, songsPage(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pump();
    expect(env.client.pages, hasLength(2));
    expect(below, 0);
  });

  group('refresh', () {
    testWidgets('F5 reads page 1 again; rows stay; Ctrl+R does not', (
      tester,
    ) async {
      final env = await openMore(tester, width: 1280);
      await answerMore(tester, env, songsPage(3));
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(env.client.pages, hasLength(2));
      expect(env.client.pages[1].next, isNull);
      expect(find.byType(OnlineCardRow), findsNWidgets(3));
      // A second one while it runs joins it.
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      expect(env.client.pages, hasLength(2));
      await answerMore(tester, env, songsPage(2), call: 1);
      expect(find.byType(OnlineCardRow), findsNWidgets(2));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(env.client.pages, hasLength(2));
    });

    testWidgets('pull to refresh asks once', (tester) async {
      final env = await openMore(tester);
      await answerMore(tester, env, songsPage(5));
      await tester.fling(
        find.byType(OnlineCardRow).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(env.client.pages, hasLength(2));
    });

    testWidgets('a failed refresh keeps rows and shows the band', (
      tester,
    ) async {
      final env = await openMore(tester, width: 1280);
      await answerMore(tester, env, songsPage(3));
      await tester.sendKeyEvent(LogicalKeyboardKey.f5);
      await tester.pump();
      env.client.pages[1].answer(failed(OnlineFailureKind.network));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineCardRow), findsNWidgets(3));
      expect(find.text('Không làm mới được “Top Songs”.'), findsOneWidget);
    });
  });
}
