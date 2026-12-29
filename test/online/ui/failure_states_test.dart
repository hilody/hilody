import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';
import 'online_ui_support.dart';

const _offline = 'Không có mạng.';
const _serverDown = 'Không kết nối được Audius.';
const _invalid = 'Audius trả về dữ liệu không đọc được';
const _rate429 = 'Máy chủ báo quá nhiều yêu cầu (429)';
const _more = 'Đang tải thêm…';

void main() {
  group('first page', () {
    testWidgets('no results: one message, title only in the header', (
      tester,
    ) async {
      await openResults(tester, const SearchEmpty());
      expect(
        find.text('Audius không có kết quả cho “the weeknd”.'),
        findsOneWidget,
      );
      expect(
        find.text('Thử từ khoá khác, hoặc tìm trên nguồn khác.'),
        findsOneWidget,
      );
      // The content heading is hidden; the header shows the title once.
      expect(find.text(resultsTitle), findsOneWidget);
      expect(find.byType(KGridHeading), findsNothing);
    });

    testWidgets('offline: message and Thử lại, title only in the header', (
      tester,
    ) async {
      final (_, search) = await openResults(
        tester,
        failed(OnlineFailureKind.network),
      );
      expect(find.text(_offline), findsOneWidget);
      expect(
        find.text(
          'Trực tuyến cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.',
        ),
        findsOneWidget,
      );
      // The content heading is hidden; the header shows the title once.
      expect(find.text(resultsTitle), findsOneWidget);
      expect(find.byType(KGridHeading), findsNothing);
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    for (final kind in [
      OnlineFailureKind.server,
      OnlineFailureKind.timeout,
      OnlineFailureKind.gone,
      OnlineFailureKind.unsupported,
      OnlineFailureKind.pluginChanged,
    ]) {
      testWidgets('${kind.name}: server not answering, heading kept', (
        tester,
      ) async {
        final (_, search) = await openResults(tester, failed(kind));
        expect(find.text(_serverDown), findsOneWidget);
        expect(
          find.text('Máy chủ của nguồn không trả lời. Thử lại sau ít phút.'),
          findsOneWidget,
        );
        expect(find.text(resultsTitle), findsOneWidget);
        await tester.tap(find.text('Thử lại'));
        expect(search.retries, 1);
      });
    }

    testWidgets('busy: says so, does not blame the server', (tester) async {
      final (_, search) = await openResults(
        tester,
        failed(OnlineFailureKind.busy),
      );
      expect(find.textContaining('đang bận.'), findsOneWidget);
      expect(
        find.text('Nguồn đang làm việc khác, ví dụ mở bài hát. Thử lại.'),
        findsOneWidget,
      );
      expect(find.text(_serverDown), findsNothing);
      expect(find.text(resultsTitle), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    semanticsTest('429 with an end: countdown, then Thử lại', (tester) async {
      final clock = TestClock();
      final (_, search) = await openResults(
        tester,
        failed(
          OnlineFailureKind.rateLimited,
          retryAt: clock.now.add(const Duration(minutes: 1)),
          span: const Duration(minutes: 1),
        ),
        clock: clock,
      );
      expect(
        find.text('Tạm dừng 1 phút: máy chủ báo quá nhiều yêu cầu (429)'),
        findsOneWidget,
      );
      // G4: no "Đang hiện nội dung đã tải trước đó." without content.
      expect(find.text('Đang hiện nội dung đã tải trước đó.'), findsNothing);
      expect(find.text(resultsTitle), findsOneWidget);
      await clock.advance(tester, const Duration(seconds: 12));
      expectAction(tester, 'Thử lại sau 0:48', enabled: false);
      await tester.tap(find.text('Thử lại sau 0:48'));
      expect(search.retries, 0);
      await clock.advance(tester, const Duration(seconds: 48));
      expect(find.text('Thử lại sau 0:48'), findsNothing);
      expectAction(tester, 'Thử lại', enabled: true);
      // The title keeps the length it appeared with.
      expect(
        find.text('Tạm dừng 1 phút: máy chủ báo quá nhiều yêu cầu (429)'),
        findsOneWidget,
      );
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    testWidgets('429 shorter than a minute is told in seconds', (tester) async {
      final clock = TestClock();
      await openResults(
        tester,
        failed(
          OnlineFailureKind.paused,
          retryAt: clock.now.add(const Duration(seconds: 45)),
          span: const Duration(seconds: 45),
        ),
        clock: clock,
      );
      expect(
        find.text('Tạm dừng 45 giây: máy chủ báo quá nhiều yêu cầu (429)'),
        findsOneWidget,
      );
    });

    testWidgets('429 without an end: no countdown, retry enabled', (
      tester,
    ) async {
      final (_, search) = await openResults(
        tester,
        failed(OnlineFailureKind.rateLimited),
      );
      expect(find.text(_rate429), findsOneWidget);
      expectAction(tester, 'Thử lại', enabled: true);
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    testWidgets('the title keeps its length after the page was covered', (
      tester,
    ) async {
      final clock = TestClock();
      final (h, _) = await openResults(
        tester,
        failed(
          OnlineFailureKind.rateLimited,
          retryAt: clock.now.add(const Duration(minutes: 1)),
          span: const Duration(minutes: 1),
        ),
        clock: clock,
      );
      await clock.advance(tester, const Duration(seconds: 30));
      unawaited(h.router.push('/settings/plugins'));
      await tester.pumpAndSettle();
      h.router.pop();
      await tester.pumpAndSettle();
      expect(
        find.text('Tạm dừng 1 phút: máy chủ báo quá nhiều yêu cầu (429)'),
        findsOneWidget,
      );
      expect(find.text('Thử lại sau 0:30'), findsOneWidget);
    });

    semanticsTest('needs config: fields, ⧉ opens the plugin page', (
      tester,
    ) async {
      final (h, _) = await openResults(
        tester,
        failed(OnlineFailureKind.needsConfig, fields: ['API key']),
      );
      expect(find.text('Cần cấu hình: API key'), findsOneWidget);
      expect(
        find.text('Audius cần ô này trước khi tải được nội dung.'),
        findsOneWidget,
      );
      expect(find.text(resultsTitle), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      await tester.tap(pluginSettings);
      await tester.pumpAndSettle();
      expect(h.locationWithQuery, '/settings/plugins/p/id-demo?section=config');
    });

    for (final kind in [
      OnlineFailureKind.authRequired,
      OnlineFailureKind.authFailed,
    ]) {
      semanticsTest('${kind.name} without fields names the plugin', (
        tester,
      ) async {
        await openResults(tester, failed(kind));
        expect(find.text('Audius cần được cấu hình'), findsOneWidget);
        expect(
          find.text(
            'Audius không nhận đăng nhập hoặc khoá đã lưu. '
            'Mở trang plugin để sửa.',
          ),
          findsOneWidget,
        );
        expect(pluginSettings, findsOneWidget);
      });
    }

    semanticsTest('allowed to sign in: the plugin page opens at the top', (
      tester,
    ) async {
      final (h, _) = await openResults(
        tester,
        failed(OnlineFailureKind.authFailed),
      );
      await ProviderScope.containerOf(tester.element(pluginSettings))
          .read(webSessionProvider.notifier)
          .allow('id-demo', (installedAt: 1, host: 'x.example.com'));
      await tester.tap(pluginSettings);
      await tester.pumpAndSettle();
      expect(h.locationWithQuery, '/settings/plugins/p/id-demo');
    });

    for (final kind in [
      OnlineFailureKind.invalidOutput,
      OnlineFailureKind.blockedHost,
      OnlineFailureKind.noScript,
      OnlineFailureKind.internal,
    ]) {
      testWidgets('${kind.name}: unreadable data band', (tester) async {
        final (h, _) = await openResults(tester, failed(kind));
        expect(find.text(_invalid), findsOneWidget);
        expect(
          find.text(
            'Trang của nguồn có thể đã đổi. Bản cập nhật plugin thường sửa được.',
          ),
          findsOneWidget,
        );
        expect(find.text(resultsTitle), findsOneWidget);
        await tester.tap(find.text('Kiểm tra cập nhật'));
        await tester.pumpAndSettle();
        expect(h.location, '/settings/plugins');
      });
    }

    testWidgets('a plugin that is gone sends the user to the online root', (
      tester,
    ) async {
      final (h, _) = await openResults(
        tester,
        failed(OnlineFailureKind.pluginMissing),
      );
      await tester.pumpAndSettle();
      expect(h.location, '/online');
      expect(find.text(stubText), findsOneWidget);
    });
  });

  group('while paging (rows kept)', () {
    testWidgets('server down: footer with Thử lại', (tester) async {
      final (_, search) = await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.server)),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Starboy 2'), findsOneWidget);
      expect(find.text(_serverDown), findsOneWidget);
      expect(find.text(_more), findsNothing);
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    testWidgets('busy: footer says so', (tester) async {
      await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.busy)),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.textContaining('đang bận.'), findsOneWidget);
      expect(find.text(_serverDown), findsNothing);
    });

    testWidgets('offline: footer says Không có mạng.', (tester) async {
      await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.network)),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text(_offline), findsOneWidget);
      // One line: the long offline sentence stays on the whole-page state.
      expect(
        find.text(
          'Trực tuyến cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.',
        ),
        findsNothing,
      );
    });

    semanticsTest('429: the strip goes on top of the kept rows', (
      tester,
    ) async {
      final clock = TestClock();
      await openResults(
        tester,
        resultsWithFailedPage(
          pagingFailed(
            OnlineFailureKind.rateLimited,
            retryAt: clock.now.add(const Duration(seconds: 48)),
            span: const Duration(seconds: 48),
          ),
        ),
        clock: clock,
      );
      const title = 'Tạm dừng 48 giây: máy chủ báo quá nhiều yêu cầu (429)';
      expect(find.text(title), findsOneWidget);
      expect(find.text('Đang hiện nội dung đã tải trước đó.'), findsOneWidget);
      expectAction(tester, 'Thử lại sau 0:48', enabled: false);
      expect(find.text('Blinding Lights'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(title)).dy,
        lessThan(tester.getTopLeft(find.text('Blinding Lights')).dy),
      );
      // At the end of the list the footer repeats the countdown (the strip
      // on top has scrolled out of the built range): same title, same end.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Đang hiện nội dung đã tải trước đó.'), findsNothing);
      expect(find.text(title), findsOneWidget);
      expectAction(tester, 'Thử lại sau 0:48', enabled: false);
      expect(find.text(_more), findsNothing);
      var live = false;
      for (
        SemanticsNode? n = tester.getSemantics(find.text(title));
        n != null;
        n = n.parent
      ) {
        live = live || n.flagsCollection.isLiveRegion;
      }
      expect(live, isTrue, reason: 'the footer is a live region');
    });

    testWidgets('429 without an end while paging: strip with Thử lại', (
      tester,
    ) async {
      final (_, search) = await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.rateLimited)),
      );
      expect(find.text(_rate429), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      expect(search.retries, 1);
    });

    testWidgets('a plugin that is gone while paging leaves the page', (
      tester,
    ) async {
      final (h, _) = await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.pluginMissing)),
      );
      await tester.pumpAndSettle();
      expect(h.location, '/online');
      expect(find.text(_serverDown), findsNothing);
    });

    semanticsTest('needs config footer has ⧉', (tester) async {
      await openResults(
        tester,
        resultsWithFailedPage(
          pagingFailed(OnlineFailureKind.authFailed, fields: ['Token']),
        ),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Cần cấu hình: Token'), findsOneWidget);
      expect(pluginSettings, findsOneWidget);
      expect(
        find.text('Audius cần ô này trước khi tải được nội dung.'),
        findsNothing,
      );
    });

    testWidgets('unreadable data footer has Kiểm tra cập nhật', (tester) async {
      await openResults(
        tester,
        resultsWithFailedPage(pagingFailed(OnlineFailureKind.invalidOutput)),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text(_invalid), findsOneWidget);
      expect(find.text('Kiểm tra cập nhật'), findsOneWidget);
    });
  });

  group('screen readers are told', () {
    // The flag may sit on the node that holds the text or on one above it.
    bool live(WidgetTester tester, String text) {
      for (
        SemanticsNode? n = tester.getSemantics(find.text(text));
        n != null;
        n = n.parent
      ) {
        if (n.flagsCollection.isLiveRegion) return true;
      }
      return false;
    }

    semanticsTest('offline is a live region', (tester) async {
      await openResults(tester, failed(OnlineFailureKind.network));
      expect(live(tester, _offline), isTrue);
    });

    semanticsTest('server down is a live region', (tester) async {
      await openResults(tester, failed(OnlineFailureKind.server));
      expect(live(tester, _serverDown), isTrue);
    });

    semanticsTest('the unreadable-data strip is a live region', (tester) async {
      await openResults(tester, failed(OnlineFailureKind.invalidOutput));
      expect(live(tester, _invalid), isTrue);
    });

    semanticsTest('the 429 strip is a live region', (tester) async {
      await openResults(tester, failed(OnlineFailureKind.rateLimited));
      expect(live(tester, _rate429), isTrue);
    });

    semanticsTest('a screen that is not a failure is not one', (tester) async {
      await openResults(tester, const SearchEmpty());
      expect(
        live(tester, 'Thử từ khoá khác, hoặc tìm trên nguồn khác.'),
        isFalse,
      );
    });
  });
}
