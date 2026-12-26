import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Widget _empty({String? title, List<Widget> actions = const []}) => KEmpty(
  icon: KIcons.heart,
  title: title,
  message: 'Thêm bài hát vào danh sách phát để nghe lại sau, ở bất kỳ đâu.',
  actions: actions,
);

void main() {
  testWidgets('title above message, actions after it', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        _empty(
          title: 'Chưa có playlist',
          actions: [
            FilledButton(onPressed: () {}, child: const Text('Tạo playlist')),
            OutlinedButton(onPressed: () {}, child: const Text('Nhập tệp M3U')),
          ],
        ),
      ),
    );
    final title = tester.getTopLeft(find.text('Chưa có playlist')).dy;
    final message = tester.getTopLeft(find.textContaining('Thêm bài')).dy;
    final action = tester.getTopLeft(find.text('Tạo playlist')).dy;
    expect(title, lessThan(message));
    expect(message, lessThan(action));
    expect(find.text('Nhập tệp M3U'), findsOneWidget);
  });

  testWidgets("without title or actions it is today's empty state", (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_empty()));
    expect(find.byType(Wrap), findsNothing);
    expect(find.textContaining('Thêm bài'), findsOneWidget);
  });

  testWidgets('announce covers the title too', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(KEmpty(icon: KIcons.heart, title: 'Gone', announce: true)),
    );
    expect(
      tester.getSemantics(find.text('Gone')),
      isSemantics(isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('the single action still shows', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        KEmpty(
          icon: KIcons.heart,
          message: 'm',
          action: FilledButton(onPressed: () {}, child: const Text('Go')),
        ),
      ),
    );
    expect(find.text('Go'), findsOneWidget);
  });

  testWidgets('long text at 200 % on a 360 px phone does not overflow', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 640));
    await tester.pumpWidget(
      host(
        textScale: 2,
        _empty(
          title: 'Chưa có playlist nào trong thư viện của bạn',
          actions: [
            FilledButton(
              onPressed: () {},
              child: const Text('Tạo playlist mới'),
            ),
            OutlinedButton(
              onPressed: () {},
              child: const Text('Nhập tệp M3U…'),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline icon replaces the token, themed, one spoken sentence', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        KEmpty(
          icon: KIcons.heart,
          message: 'Tap [icon] on a song.',
          messageIcon: KIcons.heartFilled,
          messageIconLabel: 'favorite',
        ),
      ),
    );
    final scheme = Theme.of(tester.element(find.byType(KEmpty))).colorScheme;
    final inline = find.descendant(
      of: find.byType(RichText),
      matching: find.byIcon(KIcons.heartFilled),
    );
    expect(inline, findsOneWidget);
    expect(tester.widget<Icon>(inline).color, scheme.primary);
    expect(find.textContaining('Tap ', findRichText: true), findsOneWidget);
    expect(find.textContaining('[icon]', findRichText: true), findsNothing);
    expect(find.bySemanticsLabel('Tap favorite on a song.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('announce makes the message a live region', (tester) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(KEmpty(icon: KIcons.heart, message: 'Cannot load.', announce: true)),
    );
    expect(
      tester.getSemantics(find.text('Cannot load.')),
      isSemantics(label: 'Cannot load.', isLiveRegion: true),
    );
    await tester.pumpWidget(
      host(KEmpty(icon: KIcons.heart, message: 'Cannot load.')),
    );
    expect(
      tester.getSemantics(find.text('Cannot load.')),
      isSemantics(label: 'Cannot load.', isLiveRegion: false),
    );
    handle.dispose();
  });

  group('above the dock', () {
    const dock = 80.0;

    Future<void> pad(WidgetTester tester, double bottom) async {
      tester.view.padding = FakeViewPadding(bottom: bottom);
      tester.view.viewPadding = FakeViewPadding(bottom: bottom);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pump();
    }

    testWidgets('a page state centres in the room above the bottom padding', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          const KEmptyPage(
            title: 'Search',
            icon: KIcons.search,
            message: 'Nothing.',
          ),
        ),
      );
      final plain = tester.getCenter(find.byIcon(KIcons.search)).dy;
      await pad(tester, 144);
      expect(tester.getCenter(find.byIcon(KIcons.search)).dy, plain - 72);
    });

    testWidgets('no bottom padding (desktop): nothing moves', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(KEmpty(aboveDock: true, icon: KIcons.heart, message: 'Nothing.')),
      );
      final before = tester.getCenter(find.byIcon(KIcons.heart));
      await tester.pumpWidget(
        host(KEmpty(icon: KIcons.heart, message: 'Nothing.')),
      );
      expect(tester.getCenter(find.byIcon(KIcons.heart)), before);
    });

    testWidgets('without the flag the state does not move', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(KEmpty(icon: KIcons.heart, message: 'Nothing.')),
      );
      final before = tester.getCenter(find.byIcon(KIcons.heart));
      await pad(tester, 144);
      expect(tester.getCenter(find.byIcon(KIcons.heart)), before);
    });

    testWidgets('a page state in a sliver centres above the dock', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      Widget page() => host(
        CustomScrollView(
          slivers: [
            SliverLayoutBuilder(
              builder: (context, sliver) => SliverToBoxAdapter(
                child: SizedBox(
                  height: sliver.remainingPaintExtent,
                  child: KEmpty(
                    aboveDock: true,
                    icon: KIcons.heart,
                    message: 'Nothing.',
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpWidget(page());
      final plain = tester.getCenter(find.byIcon(KIcons.heart)).dy;
      await pad(tester, 144);
      expect(tester.getCenter(find.byIcon(KIcons.heart)).dy, plain - 72);
    });

    testWidgets('873 x 393, 200 % text: the button scrolls clear of the dock', (
      tester,
    ) async {
      useWindow(tester, const Size(873, 393));
      await tester.pumpWidget(
        host(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(873, 393),
              textScaler: TextScaler.linear(2),
              padding: EdgeInsets.only(bottom: dock),
            ),
            child: KEmpty(
              aboveDock: true,
              icon: KIcons.heart,
              title: 'Chưa có playlist',
              message: 'Thêm bài hát vào danh sách phát để nghe lại sau.',
              actions: [
                FilledButton(onPressed: () {}, child: const Text('Tạo')),
              ],
            ),
          ),
        ),
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Tạo')).bottom,
        lessThanOrEqualTo(393 - dock),
      );
    });
  });
}
