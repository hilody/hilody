import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'k_folder_picker_support.dart';

Finder get _body => find.byType(KFolderPickerBody);

/// Opens the picker on [source] with its first level answered at once.
Future<Future<String?>> _openAsync(
  WidgetTester t,
  AsyncSource source, {
  Size size = const Size(400, 800),
  double textScale = 1,
  String? openAt,
  Future<bool> Function(BuildContext, KFolderLevel)? onChosen,
}) async {
  useWindow(t, size);
  late BuildContext ctx;
  await t.pumpWidget(
    host(
      Builder(
        builder: (c) {
          ctx = c;
          return const SizedBox();
        },
      ),
      textScale: textScale,
    ),
  );
  final result = showKFolderPicker(
    ctx,
    source: source,
    texts: folderTexts,
    primaryLabel: (l) => 'Use ${l.title}',
    primaryEnabled: (l) => true,
    onChosen: onChosen,
    openAt: openAt,
  );
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  source.answer(0);
  await t.pumpAndSettle();
  return result;
}

Future<void> _close(WidgetTester t, Future<String?> result) async {
  await t.tap(find.text('Cancel'));
  await t.pumpAndSettle();
  expect(await result, isNull);
}

void main() {
  group('height', () {
    testWidgets('shorter levels keep the initial height and footer position', (
      t,
    ) async {
      final result = await openSheet(t, SyncSource());
      final top = t.getSize(_body).height;
      expect(top, lessThan(800 * 0.5));
      final footer = t.getRect(find.text('Cancel'));
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      expect(t.getSize(_body).height, top);
      expect(t.getRect(find.text('Cancel')).bottom, footer.bottom);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('a long level opens at 75 % of the window', (t) async {
      final long = KFolderLevel(
        id: 'long',
        title: 'Long',
        entries: [for (var i = 0; i < 100; i++) folder('f$i', 'Folder $i')],
      );
      final result = await openSheet(t, FnSource((_) => long));
      // The sheet also holds the grip and the bottom gap.
      expect(t.getSize(find.byType(BottomSheet)).height, 800 * 0.75);
      expect(t.getSize(_body).height, 800 * 0.75 - 24 - 8);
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

  group('height while loading', () {
    testWidgets('a short level keeps its height until the next one shows', (
      t,
    ) async {
      final source = AsyncSource();
      final result = await _openAsync(t, source, openAt: 'pop');
      final before = t.getSize(_body).height;
      await t.tap(tapRow('The Weeknd'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Loading folders…'), findsOneWidget);
      expect(t.getSize(_body).height, before);
      source.answer(1);
      await t.pumpAndSettle();
      expect(find.text('No sub-folders.'), findsOneWidget);
      await _close(t, result);
    });

    testWidgets('the first load at 200 % text shows its line unclipped', (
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
          textScale: 2,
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
      final line = find.text('Loading folders…');
      expect(line, findsOneWidget);
      expect(t.takeException(), isNull);
      final spinner = t.getRect(find.byType(CircularProgressIndicator));
      final text = t.getRect(line);
      final footer = t.getRect(find.byType(TextButton));
      expect(text.top, greaterThanOrEqualTo(spinner.bottom));
      expect(text.bottom, lessThanOrEqualTo(footer.top));
      expect(spinner.top, greaterThanOrEqualTo(t.getRect(_body).top));
      source.answer(0);
      await t.pumpAndSettle();
      await _close(t, result);
    });
  });

  group('frame sizes', () {
    testWidgets('a desktop dialog stops at 80 % of the window', (t) async {
      final long = KFolderLevel(
        id: 'long',
        title: 'Long',
        entries: [for (var i = 0; i < 100; i++) folder('f$i', 'Folder $i')],
      );
      final result = await openSheet(
        t,
        FnSource((_) => long),
        size: const Size(1300, 700),
      );
      expect(find.byType(Dialog), findsOneWidget);
      final height = t.getSize(_body).height;
      expect(height, lessThanOrEqualTo(700 * 0.8));
      expect(height, greaterThan(700 * 0.6));
      expect(t.getSize(_body).width, lessThan(1300));
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('at 200 % text the sheet fits the window', (t) async {
      final source = AsyncSource();
      final result = await _openAsync(t, source, textScale: 2);
      expect(t.takeException(), isNull);
      expect(t.getSize(_body).height, lessThanOrEqualTo(800 * 0.85));
      expect(find.text('Cancel'), findsOneWidget);
      await _close(t, result);
    });
  });

  group('messages over the sheet', () {
    Future<void> showSnack(
      WidgetTester t,
      BuildContext context, {
      VoidCallback? onAction,
    }) async {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Could not save'),
          action: onAction == null
              ? null
              : SnackBarAction(label: 'Retry', onPressed: onAction),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('an action of the message works and the sheet stays', (
      t,
    ) async {
      var retried = 0;
      late BuildContext sheet;
      final result = await openSheet(
        t,
        SyncSource(),
        onChosen: (context, level) async {
          sheet = context;
          return false;
        },
      );
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      await showSnack(t, sheet, onAction: () => retried++);
      await t.tap(find.text('Retry'));
      await t.pump();
      expect(retried, 1);
      expect(_body, findsOneWidget);
      await t.pumpAndSettle();
      await _close(t, result);
    });

    testWidgets('the message does not cover the footer, whose buttons and '
        'the rows still take touches', (t) async {
      late BuildContext sheet;
      final chosen = <String>[];
      final result = await openSheet(
        t,
        SyncSource(),
        onChosen: (context, level) async {
          sheet = context;
          chosen.add(level.title);
          return false;
        },
      );
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      await showSnack(t, sheet);
      final message = t.getRect(find.text('Could not save'));
      final footer = t.getRect(find.byType(TextButton));
      expect(message.bottom, lessThanOrEqualTo(footer.top));
      expect(footer.bottom, lessThanOrEqualTo(800));
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      expect(chosen, ['Music', 'Music']);
      await t.tap(tapRow('Pop'));
      await t.pumpAndSettle();
      expect(find.text('The Weeknd'), findsOneWidget);
      await _close(t, result);
    });

    testWidgets('the footer takes touches when no message is shown', (t) async {
      final result = await openSheet(t, SyncSource());
      await t.tap(tapRow('Music'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use Music'));
      await t.pumpAndSettle();
      expect(await result, 'music');
    });
  });
}
