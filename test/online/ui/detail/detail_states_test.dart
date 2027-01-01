import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'detail_support.dart';

final _l10n = lookupAppLocalizations(const Locale('vi'));

Future<DetailHarness> _first(
  WidgetTester tester,
  OnlineResult<DetailRead> answer, {
  String? hint = 'After Hours',
  bool configMissing = false,
}) async {
  final h = await pumpDetail(
    tester,
    nameHint: hint,
    configMissing: configMissing,
  );
  await h.answer(tester, answer);
  return h;
}

void main() {
  for (final (kind, numbered) in [
    (OnlineCardKind.album, true),
    (OnlineCardKind.playlist, true),
    (OnlineCardKind.artist, false),
  ]) {
    testWidgets('the ${kind.name} skeleton rows are numbered: $numbered', (
      tester,
    ) async {
      await pumpDetail(tester, kind: kind, nameHint: 'Dawn FM');
      final skeleton = tester.widget<KMediaCardSkeletonList>(
        find.byType(KMediaCardSkeletonList),
      );
      expect(skeleton.numbered, numbered);
    });
  }

  testWidgets('an answer with nothing in it is one sentence under the header', (
    tester,
  ) async {
    await _first(tester, answerWith());
    expect(find.text(_l10n.onlineDetailEmpty), findsOneWidget);
    expect(find.byType(KDetailHero), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    // The page has no name in its content: the header keeps it.
    expect(
      find.descendant(
        of: find.byType(PageHeader),
        matching: find.text('After Hours'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('gone: its own title and Thử lại, no second line', (
    tester,
  ) async {
    final h = await _first(tester, failedWith(OnlineFailureKind.gone));
    expect(find.text('“After Hours” không còn trên Audius.'), findsOneWidget);
    expect(find.text(_l10n.onlineServerDownMessage), findsNothing);
    expect(find.byType(KDetailHero), findsNothing);
    await tester.tap(find.text(_l10n.onlineRetry));
    await tester.pump();
    expect(h.client.details, hasLength(2));
  });

  testWidgets('gone from a link names the kind instead', (tester) async {
    await _first(tester, failedWith(OnlineFailureKind.gone), hint: null);
    expect(find.text('“Album” không còn trên Audius.'), findsOneWidget);
  });

  for (final (kind, title, hint) in [
    (
      OnlineFailureKind.restricted,
      'Audius không cho bạn mở “After Hours”.',
      'Có thể do vùng hoặc gói trả phí.',
    ),
    (
      OnlineFailureKind.live,
      '“After Hours” đang phát trực tiếp.',
      'Hilody chưa phát được nội dung trực tiếp.',
    ),
  ]) {
    testWidgets('${kind.name}: its own two lines and Thử lại', (tester) async {
      final h = await _first(tester, failedWith(kind));
      expect(find.text(title), findsOneWidget);
      expect(find.text(hint), findsOneWidget);
      await tester.tap(find.text(_l10n.onlineRetry));
      await tester.pump();
      expect(h.client.details, hasLength(2));
    });
  }

  testWidgets('offline, server down and busy have their own views', (
    tester,
  ) async {
    await _first(tester, failedWith(OnlineFailureKind.network));
    expect(find.text(_l10n.onlineOfflineTitle), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _first(tester, failedWith(OnlineFailureKind.server));
    expect(find.text(_l10n.onlineServerDownTitle('Audius')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _first(tester, failedWith(OnlineFailureKind.busy));
    expect(
      find.text(_l10n.onlineTabFailedTitle('After Hours')),
      findsOneWidget,
    );
  });

  testWidgets('a missing setting shows the strip and runs nothing', (
    tester,
  ) async {
    final h = await pumpDetail(tester, configMissing: true);
    expect(h.client.details, isEmpty);
    expect(find.textContaining('API key'), findsWidgets);
  });

  testWidgets('a bad id leaves after the frame', (tester) async {
    final h = await pumpDetail(tester, id: 'https://evil.example/a');
    await tester.pumpAndSettle();
    expect(h.location, '/online');
    expect(h.client.details, isEmpty);
  });

  testWidgets('a removed plugin sends the user to the online root', (
    tester,
  ) async {
    final h = await pumpDetail(tester, plugin: const AsyncData(null));
    await tester.pumpAndSettle();
    expect(h.location, '/online');
    expect(h.client.details, isEmpty);
  });

  testWidgets('a failed later page keeps the rows and offers a retry', (
    tester,
  ) async {
    final h = await _first(
      tester,
      answerWith(
        head: const DetailHeader(title: 'After Hours'),
        tracks: [albumSong(0), albumSong(1)],
        next: 'n1',
      ),
    );
    h.client.details.last.answer(failedWith(OnlineFailureKind.server));
    await tester.pump();
    await tester.pump();
    expect(find.text('Alone Again'), findsOneWidget);
    expect(find.text(_l10n.onlineNextPageFailed), findsOneWidget);
    expect(find.text(_l10n.onlineRetry), findsOneWidget);
    await tester.tap(find.text(_l10n.onlineRetry));
    await tester.pump();
    expect(h.client.details, hasLength(3));
    expect(h.client.details.last.next, 'n1');
  });

  testWidgets('500 rows, dark theme and no animations draw without errors', (
    tester,
  ) async {
    final h = await pumpDetail(
      tester,
      brightness: Brightness.dark,
      disableAnimations: true,
    );
    await h.answer(
      tester,
      answerWith(
        head: const DetailHeader(title: 'After Hours'),
        tracks: [for (var i = 0; i < 500; i++) albumSong(i)],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(KMediaCard), findsWidgets);
  });

  testWidgets('one row loaded draws the page', (tester) async {
    await _first(
      tester,
      answerWith(
        head: const DetailHeader(title: 'After Hours'),
        tracks: [albumSong(0)],
      ),
    );
    expect(find.byType(KMediaCard), findsOneWidget);
    expect(find.text('Album · Audius · 1 bài · 3 phút'), findsOneWidget);
  });
}
