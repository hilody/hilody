import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'k_folder_picker_support.dart';

Finder get _body => find.byType(KFolderPickerBody);

void main() {
  group('height', () {
    testWidgets('the sheet is as tall as its level, not the maximum', (
      t,
    ) async {
      final result = await openSheet(t, SyncSource());
      final top = t.getSize(_body).height;
      expect(top, lessThan(800 * 0.5));
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      expect(t.getSize(_body).height, lessThan(top));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('a long level stops at 85 % of the window', (t) async {
      final long = KFolderLevel(
        id: 'long',
        title: 'Long',
        entries: [for (var i = 0; i < 100; i++) folder('f$i', 'Folder $i')],
      );
      final result = await openSheet(t, FnSource((_) => long));
      // The sheet also holds the grip and the bottom gap.
      expect(t.getSize(_body).height, lessThanOrEqualTo(800 * 0.85));
      expect(t.getSize(_body).height, greaterThan(800 * 0.6));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('old rows keep the height while the next level loads', (
      t,
    ) async {
      final source = AsyncSource();
      useWindow(t, const Size(400, 800));
      late BuildContext ctx;
      await t.pumpWidget(
        host(
          Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final result = showKFolderPicker(
        ctx,
        source: source,
        texts: folderTexts,
        primaryLabel: (l) => 'Use ${l.title}',
        primaryEnabled: (l) => true,
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      source.answer(0);
      await t.pumpAndSettle();
      final before = t.getSize(_body).height;
      await t.tap(tapRow('Music'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Loading folders…'), findsOneWidget);
      expect(t.getSize(_body).height, before);
      source.answer(1);
      await t.pumpAndSettle();
      expect(find.text('Pop'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  group('empty level and banner', () {
    Future<double> textStart(WidgetTester t, String id, String text) async {
      await t.pumpWidget(const SizedBox());
      await pumpBody(t, SyncSource(), openAt: id);
      return t.getTopLeft(find.text(text)).dx;
    }

    testWidgets('the empty sentence starts where the row text starts', (
      t,
    ) async {
      final rows = await textStart(t, 'pop', 'The Weeknd');
      final empty = await textStart(t, 'weeknd', 'No sub-folders.');
      expect(empty, rows);
    });

    testWidgets('a banner keeps clear of both sheet edges', (t) async {
      useWindow(t, const Size(400, 800));
      await t.pumpWidget(
        host(
          KFolderPickerBody(
            source: SyncSource(),
            texts: folderTexts,
            primaryLabel: (l) => 'Use ${l.title}',
            primaryEnabled: (l) => true,
            onChosen: (_) {},
            onDismiss: () {},
            banner: const SizedBox(key: Key('banner'), height: 40),
          ),
        ),
      );
      await t.pump();
      final box = find.byKey(const Key('banner'));
      expect(t.getTopLeft(box).dx, greaterThanOrEqualTo(KSpace.x2));
      expect(400 - t.getTopRight(box).dx, greaterThanOrEqualTo(KSpace.x2));
    });
  });

  group('errors of the write', () {
    testWidgets('one thrown by onChosen closes the sheet and reaches the '
        'caller once', (t) async {
      final result = await openSheet(
        t,
        SyncSource(),
        onChosen: (context, level) async => throw StateError('disk full'),
      );
      final seen = expectLater(result, throwsA(isA<StateError>()));
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      await seen;
      expect(_body, findsNothing);
    });
  });
}
