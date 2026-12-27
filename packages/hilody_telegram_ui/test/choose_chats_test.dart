/// Choosing what goes into the Library: paging, search, adding and failures.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_telegram_ui/hilody_telegram_ui.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

typedef Answer = Result<CloudFolderPage, SourceError>;

Answer chats(Iterable<String> names, {String? next}) => Ok(
  CloudFolderPage(
    folders: [for (final name in names) CloudFolder(id: name, name: name)],
    nextPageToken: next,
  ),
);

const Answer down = Err(SourceError(SourceErrorKind.unreachable));

void main() {
  late Map<String?, Answer> pages;
  late List<String?> asked;
  late ValueNotifier<Set<String>> added;
  late List<String> adds;
  late int done;
  CancelToken? token;
  Future<void> Function(String key)? adding;

  setUp(() {
    pages = {
      null: chats(['An', 'Bình', 'Cúc']),
    };
    asked = [];
    added = ValueNotifier({});
    adds = [];
    done = 0;
    token = null;
    adding = null;
  });

  Widget page({bool afterSignIn = false}) => ChooseChatsPage(
    accountName: 'Tài khoản mẫu',
    read: (from, cancel) async {
      asked.add(from);
      token = cancel;
      return pages[from]!;
    },
    added: added,
    add: (key, name) async {
      adds.add(key);
      await adding?.call(key);
    },
    row: (key) => (icon: KIcons.topic, detail: 'Kênh'),
    afterSignIn: afterSignIn,
    onDone: () => done++,
    now: () => TestWidgetsFlutterBinding.instance.clock.now(),
  );

  bool enabled(WidgetTester tester, String label) => tester
      .widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      )
      .enabled;

  for (final (shell, size) in [('phone', phone), ('desktop', desktop)]) {
    testWidgets('$shell: picks and adds, one after the other', (tester) async {
      await show(tester, page(), size: size);
      expect(find.text('Huỷ'), findsOneWidget);
      expect(find.text('Chọn tất cả'), findsNothing);
      expect(enabled(tester, 'Thêm'), isFalse);

      await tap(tester, 'Cúc');
      await tap(tester, 'An');
      expect(find.text('Đã chọn 2'), findsOneWidget);
      await tap(tester, 'Thêm 2 mục');

      expect(adds, ['An', 'Cúc']);
      expect(done, 1);
    });

    testWidgets('$shell: long names, dark, text at 200 %', (tester) async {
      pages[null] = chats(['Kênh ${'rất dài ' * 30}']);
      await show(
        tester,
        page(afterSignIn: true),
        size: size,
        text: 2,
        brightness: Brightness.dark,
      );
      expect(find.text('Bỏ qua'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('1000 chats: only what is near the screen is built', (
    tester,
  ) async {
    pages[null] = chats([for (var i = 0; i < 1000; i++) 'Kênh $i']);
    await show(tester, page());
    // Off the screen counts too: the default finder does not see those.
    final rows = find.byType(SelectionRow, skipOffstage: false).evaluate();
    expect(rows.length, inInclusiveRange(5, 30));
  });

  testWidgets('an empty page in the middle does not end the reading', (
    tester,
  ) async {
    pages = {
      null: chats(['An'], next: '1'),
      '1': chats([], next: '2'),
      '2': chats(['Bình']),
    };
    await show(tester, page());
    expect(asked, [null, '1', '2']);
    expect(find.text('Bình'), findsOneWidget);
  });

  testWidgets('a chat that two pages hold is shown once', (tester) async {
    pages = {
      null: chats(['An', 'Bình'], next: '1'),
      '1': chats(['Bình', 'Cúc']),
    };
    await show(tester, page());
    expect(asked, [null, '1']);
    expect(find.text('Bình'), findsOneWidget);
    expect(find.byType(SelectionRow), findsNWidgets(3));
  });

  testWidgets('a chat in the Library is ticked and cannot be picked', (
    tester,
  ) async {
    added.value = {'An'};
    await show(tester, page());
    expect(find.text('Đã trong Thư viện'), findsOneWidget);
    await tap(tester, 'An');
    expect(find.text('Chưa chọn'), findsOneWidget);
    final row = tester.widget<SelectionRow>(find.byType(SelectionRow).first);
    expect((row.selected, row.enabled), (true, false));
  });

  testWidgets('the search keeps what is picked and reads no further', (
    tester,
  ) async {
    // More rows than the screen: the second page waits for a scroll.
    pages = {
      null: chats([for (var i = 0; i < 40; i++) 'Kênh $i'], next: '1'),
      '1': chats(['Cuối']),
    };
    await show(tester, page());
    // Not [tap]: it scrolls the row to the top and the search field away.
    await tester.tap(find.text('Kênh 0'));
    await settle(tester);
    expect(asked, [null]);

    await tester.enterText(find.byType(TextField), 'kênh 39');
    await settle(tester);
    expect(find.byType(SelectionRow), findsOneWidget);
    expect(find.text('Chỉ tìm trong phần đã tải.'), findsOneWidget);
    expect(find.text('Đã chọn 1'), findsOneWidget);
    expect(asked, [null]);

    await tap(tester, 'Tải thêm');
    expect(asked, [null, '1']);
  });

  testWidgets('a second press adds nothing twice', (tester) async {
    final gate = Completer<void>();
    adding = (_) => gate.future;
    await show(tester, page());
    await tap(tester, 'An');
    await tester.tap(find.text('Thêm 1 mục'));
    await tester.tap(find.text('Thêm 1 mục'));
    await settle(tester);
    expect(adds, ['An']);
    gate.complete();
    await settle(tester);
    expect(done, 1);
  });

  testWidgets('the second one fails: the first is in, the rest stay picked', (
    tester,
  ) async {
    adding = (key) async {
      if (key == 'Bình') throw StateError('no');
    };
    // The message needs a scaffold, as the app's shell has.
    await show(tester, Scaffold(body: page()));
    for (final name in ['An', 'Bình', 'Cúc']) {
      await tap(tester, name);
    }
    await tap(tester, 'Thêm 3 mục');

    expect(adds, ['An', 'Bình']);
    expect(done, 0);
    expect(find.text('Đã trong Thư viện'), findsOneWidget);
    expect(find.text('Đã chọn 2'), findsOneWidget);
    expect(
      find.text('Mới thêm 1 trên 3 mục. Thử lại phần còn lại.'),
      findsOneWidget,
    );

    // The message goes, then the rest can be added.
    await tester.pump(const Duration(seconds: 10));
    await settle(tester);
    adding = null;
    await tap(tester, 'Thêm 2 mục');
    expect(adds, ['An', 'Bình', 'Bình', 'Cúc']);
    expect(done, 1);
  });

  testWidgets('one that came into the Library meanwhile is not added again', (
    tester,
  ) async {
    final gate = Completer<void>();
    adding = (_) => gate.future;
    await show(tester, page());
    for (final name in ['An', 'Bình', 'Cúc']) {
      await tap(tester, name);
    }
    await tester.tap(find.text('Thêm 3 mục'));
    await tester.pump();
    added.value = {'Bình'};
    await tester.pump();
    gate.complete();
    await settle(tester);
    expect(adds, ['An', 'Cúc']);
    expect(done, 1);
  });

  testWidgets('Back while adding: nothing new starts, nothing closes twice', (
    tester,
  ) async {
    final gate = Completer<void>();
    adding = (_) => gate.future;
    await show(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => page())),
          child: const Text('Mở'),
        ),
      ),
    );
    await tap(tester, 'Mở');
    await tap(tester, 'An');
    await tap(tester, 'Bình');
    await tester.tap(find.text('Thêm 2 mục'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    // Still on its way out.
    expect(find.byType(ChooseChatsPage), findsOneWidget);
    gate.complete();
    await settle(tester);
    expect(find.byType(ChooseChatsPage), findsNothing);
    expect(adds, ['An']);
    expect(done, 0);
  });

  testWidgets('leaving: the one being added ends, no other starts', (
    tester,
  ) async {
    final gate = Completer<void>();
    adding = (_) => gate.future;
    // onDone leaves the page shown, as during a route's way out.
    await show(tester, page());
    await tap(tester, 'An');
    await tap(tester, 'Bình');
    await tester.tap(find.text('Thêm 2 mục'));
    await tester.pump();
    await tap(tester, 'Huỷ');
    gate.complete();
    await settle(tester);
    expect(adds, ['An']);
    expect(done, 1);

    await tester.pumpWidget(const SizedBox());
    expect(token!.isCancelled, isTrue);
  });

  testWidgets('the first page fails, then works', (tester) async {
    pages[null] = down;
    await show(tester, page());
    expect(find.text('Không tải được danh sách trò chuyện.'), findsOneWidget);
    pages[null] = chats(['An']);
    await tap(tester, 'Thử lại');
    expect(find.text('An'), findsOneWidget);
  });

  testWidgets('reading throws: it can be tried again', (tester) async {
    pages = {};
    await show(tester, page());
    expect(find.text('Không tải được danh sách trò chuyện.'), findsOneWidget);
    pages[null] = chats(['An']);
    await tap(tester, 'Thử lại');
    expect(find.text('An'), findsOneWidget);
  });

  testWidgets('a later page fails: what is loaded stays', (tester) async {
    pages = {
      null: chats(['An'], next: '1'),
      '1': down,
    };
    await show(tester, page());
    expect(find.text('An'), findsOneWidget);
    expect(find.text('Không tải thêm được.'), findsOneWidget);
    expect(asked, [null, '1']);
    pages['1'] = chats(['Bình']);
    await tap(tester, 'Thử lại');
    expect(find.text('Bình'), findsOneWidget);
  });

  testWidgets('limited: counts down, then reads by itself', (tester) async {
    pages = {
      null: chats(['An'], next: '1'),
      '1': const Err(
        SourceError(
          SourceErrorKind.rateLimited,
          retryAfter: Duration(seconds: 30),
        ),
      ),
    };
    await show(tester, page());
    expect(find.text('Telegram tạm giới hạn tài khoản này'), findsOneWidget);
    expect(find.textContaining('Thử lại sau 0:'), findsOneWidget);
    // Waiting is no error: the strip is plain.
    final strip = tester.widget<KInlineNotice>(find.byType(KInlineNotice));
    expect(strip.tone, KInlineNoticeTone.normal);
    expect(asked, [null, '1']);
    pages['1'] = chats(['Bình']);
    await tester.pump(const Duration(seconds: 30));
    await settle(tester);
    expect(find.text('Bình'), findsOneWidget);
    expect(asked, [null, '1', '1']);
  });
}
