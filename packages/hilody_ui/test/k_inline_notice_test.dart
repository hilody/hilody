import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_inline_notice_row.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _msg = 'Đang tắt ghi lịch sử nghe. Những gì đã ghi vẫn còn.';

Widget _notice({
  String? title,
  String message = _msg,
  KInlineNoticeTone tone = KInlineNoticeTone.normal,
  String? action,
  VoidCallback? onAction,
  String? actionSemantics,
}) => KInlineNotice(
  icon: KIcons.info,
  title: title,
  message: message,
  tone: tone,
  actionLabel: action,
  onAction: onAction,
  actionSemanticsLabel: actionSemantics,
);

Color _iconColor(WidgetTester tester) =>
    tester.widget<Icon>(find.byIcon(KIcons.info)).color!;

void main() {
  testWidgets('icon, text and action share the first line', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_notice(message: 'Đã tắt ghi.', action: 'Bật', onAction: () {})),
    );
    expect(find.text('Đã tắt ghi.'), findsOneWidget);
    expect(find.text('Bật'), findsOneWidget);
    final line = tester.getRect(find.text('Đã tắt ghi.'));
    final button = tester.getRect(find.byType(TextButton));
    expect((button.center.dy - line.center.dy).abs(), lessThan(6));
    expect(button.left, greaterThan(line.right - 1));
  });

  for (final width in [400.0, 1280.0]) {
    for (final tone in [
      KInlineNoticeTone.normal,
      KInlineNoticeTone.errorFilled,
    ]) {
      testWidgets('icon, text and action share one middle, $tone at $width', (
        tester,
      ) async {
        useWindow(tester, Size(width, 800));
        await tester.pumpWidget(
          host(
            _notice(
              message: 'Đã tắt ghi.',
              tone: tone,
              action: 'Bật',
              onAction: () {},
            ),
          ),
        );
        final line = tester.getCenter(find.text('Đã tắt ghi.')).dy;
        expect(tester.getCenter(find.text('Bật')).dy, closeTo(line, 1));
        expect(tester.getCenter(find.byIcon(KIcons.info)).dy, closeTo(line, 1));
      });
    }
  }

  for (final (width, height) in [(400.0, 40.0), (1280.0, 32.0)]) {
    testWidgets('the main action has the shell button height at $width', (
      tester,
    ) async {
      useWindow(tester, Size(width, 800));
      await tester.pumpWidget(
        host(
          KInlineNotice(
            icon: KIcons.info,
            message: _msg,
            actionLabel: 'Bật',
            onAction: () {},
            prominentAction: true,
          ),
        ),
      );
      // The painted shape; the button's own box also holds the tap target.
      final shape = find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(Material),
      );
      expect(tester.getSize(shape).height, height);
    });
  }

  testWidgets('text only has no button', (tester) async {
    await tester.pumpWidget(host(_notice()));
    expect(find.byType(TextButton), findsNothing);
    expect(find.text(_msg), findsOneWidget);
  });

  testWidgets('title sits above the message', (tester) async {
    await tester.pumpWidget(host(_notice(title: 'Tệp này thiếu thẻ')));
    expect(
      tester.getTopLeft(find.text('Tệp này thiếu thẻ')).dy,
      lessThan(tester.getTopLeft(find.text(_msg)).dy),
    );
  });

  testWidgets('error tone recolours only the icon', (tester) async {
    await tester.pumpWidget(host(_notice()));
    final scheme = Theme.of(tester.element(find.byType(KInlineNotice)))
        .colorScheme;
    expect(_iconColor(tester), scheme.primary);
    await tester.pumpWidget(host(_notice(tone: KInlineNoticeTone.error)));
    expect(_iconColor(tester), scheme.error);
    final box = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(KInlineNotice),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      (box.decoration as BoxDecoration).color,
      scheme.surfaceContainerHigh,
    );
  });

  testWidgets('long Vietnamese text wraps without overflow', (tester) async {
    useWindow(tester, const Size(300, 800));
    final long = List.filled(3, _msg).join(' ');
    await tester.pumpWidget(
      host(_notice(message: long, action: 'Bật', onAction: () {})),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text(long)).height, greaterThan(60));
  });

  testWidgets('200 % text puts the button under the text, right aligned', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_notice(action: 'Bật', onAction: () {}), textScale: 2.0),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.byType(TextButton)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text(_msg)).dy),
    );
    expect(
      tester.getRect(find.byType(TextButton)).right,
      greaterThan(tester.getRect(find.byType(KInlineNotice)).right - 24),
    );
  });

  for (final (name, brightness, _) in hostVariants) {
    testWidgets('renders in $name', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          _notice(action: 'Bật', onAction: () {}),
          brightness: brightness,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text(_msg), findsOneWidget);
    });
  }

  for (final scale in [1.0, 1.5, 2.0]) {
    for (final (name, message, title) in [
      ('one line', 'Ngắn', null),
      ('wrapped', _msg, null),
      ('with a title', _msg, 'Tiêu đề'),
    ]) {
      testWidgets('the icon is centred on the first line, $name at $scale', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(
          host(
            _notice(message: message, title: title),
            textScale: scale,
          ),
        );
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(title ?? message),
            matching: find.byType(RichText),
          ),
        );
        // The first line's box, not the whole wrapped paragraph.
        final box = paragraph
            .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 1),
              boxHeightStyle: BoxHeightStyle.max,
            )
            .first;
        final line =
            paragraph.localToGlobal(Offset(0, box.top)).dy +
            (box.bottom - box.top) / 2;
        expect(
          tester.getCenter(find.byIcon(KIcons.info)).dy,
          moreOrLessEquals(line, epsilon: 0.5),
        );
      });
    }
  }

  testWidgets('tap runs the action; label for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      host(
        _notice(
          action: 'Bật',
          onAction: () => taps++,
          actionSemantics: 'Bật ghi lịch sử nghe',
        ),
      ),
    );
    expect(find.bySemanticsLabel('Bật ghi lịch sử nghe'), findsOneWidget);
    await tester.tap(find.text('Bật'));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('action label doubles as semantics label by default', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_notice(action: 'Bật', onAction: () {})));
    expect(find.bySemanticsLabel('Bật'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('is a polite live region', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_notice()));
    final node = tester.getSemantics(find.text(_msg));
    expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });

  testWidgets('screen reader can activate the action', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      host(
        _notice(
          action: 'Bật',
          onAction: () => taps++,
          actionSemantics: 'Bật ghi lịch sử nghe',
        ),
      ),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Bật ghi lịch sử nghe')),
      isSemantics(
        label: 'Bật ghi lịch sử nghe',
        isButton: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('Bật ghi lịch sử nghe'));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('stacks the button from 1.5x, not below', (tester) async {
    useWindow(tester, const Size(400, 800));
    Future<bool> stacked(double scale) async {
      await tester.pumpWidget(
        host(
          _notice(message: 'Đã tắt.', action: 'Bật', onAction: () {}),
          textScale: scale,
        ),
      );
      return tester.getTopLeft(find.byType(TextButton)).dy >=
          tester.getBottomLeft(find.text('Đã tắt.')).dy;
    }

    expect(await stacked(1.49), isFalse);
    expect(await stacked(1.5), isTrue);
  });

  group('action placement follows the measure', () {
    const short = 'Đã tắt ghi.';
    const longMsg =
        'Đang tắt ghi lịch sử nghe. Những gì đã ghi vẫn còn và có thể xem lại '
        'bất cứ lúc nào trong phần lịch sử của ứng dụng.';
    // The test font is 14 px per glyph, so widths are wide on purpose.
    const longAction = 'Dùng màu này';

    Future<void> pump(
      WidgetTester tester,
      double width, {
      String message = short,
      String action = 'Bật',
      String? title,
      double scale = 1.0,
      TextDirection dir = TextDirection.ltr,
    }) async {
      useWindow(tester, Size(width, 800));
      await tester.pumpWidget(
        host(
          Directionality(
            textDirection: dir,
            child: _notice(
              message: message,
              title: title,
              action: action,
              onAction: () {},
            ),
          ),
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
    }

    bool isStacked(WidgetTester tester, String message) =>
        tester.getTopLeft(find.byType(TextButton)).dy >=
        tester.getBottomLeft(find.text(message)).dy - 0.5;

    for (final width in [380.0, 600.0]) {
      testWidgets('short message and short action stay inline at $width', (
        tester,
      ) async {
        await pump(tester, width);
        expect(isStacked(tester, short), isFalse);
      });
    }

    for (final width in [380.0, 600.0]) {
      testWidgets('a message that wraps stacks, action at the end at $width', (
        tester,
      ) async {
        // 380 wraps for sure; at 600 the line plus button may fit, so the
        // test widens the text until it cannot.
        await pump(tester, width, message: longMsg * 2);
        expect(isStacked(tester, longMsg * 2), isTrue);
        final strip = tester.getRect(find.byType(KInlineNotice));
        final button = tester.getRect(find.byType(TextButton));
        expect(button.right, closeTo(strip.right - 8, 0.5));
      });
    }

    testWidgets('short message with a long action: stacked at 380', (
      tester,
    ) async {
      await pump(tester, 380, action: longAction);
      expect(isStacked(tester, short), isTrue);
    });

    testWidgets('short message with a long action: inline at 600', (
      tester,
    ) async {
      await pump(tester, 600, action: longAction);
      expect(isStacked(tester, short), isFalse);
    });

    testWidgets('200 % text stacks', (tester) async {
      await pump(tester, 600, scale: 2.0);
      expect(isStacked(tester, short), isTrue);
    });

    testWidgets('a title stacks the action under the message', (tester) async {
      await pump(tester, 600, title: 'Tệp thiếu thẻ');
      expect(isStacked(tester, short), isTrue);
    });

    for (final stacked in [false, true]) {
      testWidgets('dry layout equals laid-out size (stacked: $stacked)', (
        tester,
      ) async {
        await pump(tester, 600, title: stacked ? 'Tệp thiếu thẻ' : null);
        final box = tester.renderObject<RenderBox>(
          find.byType(KInlineNoticeRow),
        );
        expect(box.getDryLayout(box.constraints), box.size);
      });
    }

    testWidgets('RTL: the stacked action aligns to the end (left)', (
      tester,
    ) async {
      await pump(tester, 380, message: longMsg, dir: TextDirection.rtl);
      expect(isStacked(tester, longMsg), isTrue);
      final strip = tester.getRect(find.byType(KInlineNotice));
      final button = tester.getRect(find.byType(TextButton));
      expect(button.left, closeTo(strip.left + 8, 0.5));
    });

    testWidgets('works under an intrinsic-sizing parent', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Center(
            child: IntrinsicWidth(
              child: _notice(message: short, action: 'Bật', onAction: () {}),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('action label without handler is rejected', (tester) async {
    expect(
      () => KInlineNotice(icon: KIcons.info, message: _msg, actionLabel: 'Bật'),
      throwsAssertionError,
    );
  });

  testWidgets('filled tones tint the strip and keep the action', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      host(
        _notice(
          tone: KInlineNoticeTone.errorFilled,
          action: 'Thử lại',
          onAction: () => tapped = true,
        ),
      ),
    );
    final scheme = Theme.of(tester.element(find.byType(KInlineNotice)))
        .colorScheme;
    Color? fill() {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(KInlineNotice),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color;
    }

    expect(fill(), scheme.errorContainer);
    expect(_iconColor(tester), scheme.onErrorContainer);
    await tester.tap(find.text('Thử lại'));
    expect(tapped, isTrue);
    await tester.pumpWidget(
      host(_notice(tone: KInlineNoticeTone.primaryFilled)),
    );
    expect(fill(), scheme.primaryContainer);
    await tester.pumpWidget(host(_notice(tone: KInlineNoticeTone.error)));
    expect(fill(), scheme.surfaceContainerHigh);
    expect(_iconColor(tester), scheme.error);
  });

  testWidgets('a busy action is a spinner that cannot be pressed again', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(
        KInlineNotice(
          icon: KIcons.info,
          message: 'Có bản mới.',
          actionLabel: 'Cập nhật',
          onAction: () => taps++,
          actionBusy: true,
          actionBusyLabel: 'Đang xử lý',
        ),
      ),
    );
    expect(find.text('Cập nhật').hitTestable(), findsNothing);
    expect(find.bySemanticsLabel('Đang xử lý'), findsOneWidget);
    await tester.tap(find.byType(TextButton), warnIfMissed: false);
    expect(taps, 0);
  });

  for (final prominent in [false, true]) {
    testWidgets('a working action keeps its width (prominent: $prominent)', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      Widget strip(bool busy) => host(
        KInlineNotice(
          icon: KIcons.info,
          message: 'm',
          actionLabel: 'Cập nhật',
          onAction: () {},
          actionBusy: busy,
          prominentAction: prominent,
        ),
        reduceMotion: true,
      );
      final button = find.byType(prominent ? FilledButton : TextButton);
      await tester.pumpWidget(strip(false));
      final width = tester.getSize(button).width;
      await tester.pumpWidget(strip(true));
      await tester.pumpAndSettle();
      expect(tester.getSize(button).width, width);
    });
  }

  testWidgets('prominentAction draws a filled button that still presses', (
    tester,
  ) async {
    var pressed = 0;
    await tester.pumpWidget(
      host(
        KInlineNotice(
          icon: KIcons.download,
          message: 'Bản mới',
          tone: KInlineNoticeTone.primaryFilled,
          actionLabel: 'Cập nhật',
          onAction: () => pressed++,
          prominentAction: true,
        ),
      ),
    );
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
    await tester.tap(find.bySemanticsLabel('Cập nhật'));
    expect(pressed, 1);
  });

  testWidgets('a prominent action that is busy cannot be pressed', (
    tester,
  ) async {
    var pressed = 0;
    await tester.pumpWidget(
      host(
        KInlineNotice(
          icon: KIcons.download,
          message: 'Bản mới',
          actionLabel: 'Cập nhật',
          onAction: () => pressed++,
          actionBusy: true,
          prominentAction: true,
        ),
      ),
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(pressed, 0);
  });

  group('two actions, dismiss', () {
    Widget strip({
      KInlineNoticeTone tone = KInlineNoticeTone.normal,
      String? action = 'Mở cài đặt',
      String? second,
      VoidCallback? onDismiss,
    }) => host(
      KInlineNotice(
        icon: KIcons.info,
        message: _msg,
        tone: tone,
        actionLabel: action,
        onAction: action == null ? null : () {},
        secondaryActionLabel: second,
        onSecondaryAction: second == null ? null : () {},
        onDismiss: onDismiss,
        dismissLabel: onDismiss == null ? null : 'Đóng thông báo',
      ),
    );

    testWidgets('two buttons: the first is left of the second', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(strip(second: 'Cài đặt AI'));
      expect(
        tester.getRect(find.text('Mở cài đặt')).right,
        lessThan(tester.getRect(find.text('Cài đặt AI')).left),
      );
    });

    testWidgets('two long buttons wrap onto two rows without overflow', (
      tester,
    ) async {
      useWindow(tester, const Size(300, 800));
      await tester.pumpWidget(
        strip(
          action: 'Gửi bản rút gọn: 50 bài quanh bài đang phát',
          second: 'Huỷ',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text('Huỷ')).dy,
        greaterThan(
          tester
              .getTopLeft(
                find.text('Gửi bản rút gọn: 50 bài quanh bài đang phát'),
              )
              .dy,
        ),
      );
    });

    for (final (name, rtl, scale) in [
      ('LTR', false, 1.0),
      ('RTL', true, 1.0),
      ('200 %', false, 2.0),
    ]) {
      testWidgets('buttons sit at the end edge of the strip, $name', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(
          host(
            Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: KInlineNotice(
                icon: KIcons.info,
                message: _msg,
                actionLabel: 'Mở cài đặt',
                onAction: () {},
                secondaryActionLabel: 'Huỷ',
                onSecondaryAction: () {},
                onDismiss: () {},
                dismissLabel: 'Đóng',
              ),
            ),
            textScale: scale,
          ),
        );
        final strip = tester.getRect(find.byType(KInlineNotice));
        final first = tester.getRect(find.byType(TextButton).first);
        final last = tester.getRect(find.byType(TextButton).last);
        // The strip's end padding is 8.
        if (rtl) {
          expect(last.left, moreOrLessEquals(strip.left + 8));
          expect(first.left, greaterThan(last.left));
        } else {
          expect(last.right, moreOrLessEquals(strip.right - 8));
          if (scale == 1) expect(first.right, lessThan(last.left));
        }
      });
    }

    testWidgets('the second button runs its own callback', (tester) async {
      useWindow(tester, const Size(400, 800));
      var first = 0, second = 0;
      await tester.pumpWidget(
        host(
          KInlineNotice(
            icon: KIcons.info,
            message: _msg,
            actionLabel: 'A',
            onAction: () => first++,
            secondaryActionLabel: 'B',
            onSecondaryAction: () => second++,
          ),
        ),
      );
      await tester.tap(find.text('B'));
      expect((first, second), (0, 1));
    });

    testWidgets('dismiss shows a labelled button at the top right', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      var closed = 0;
      await tester.pumpWidget(
        strip(second: 'Cài đặt AI', onDismiss: () => closed++),
      );
      final x = find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Đóng thông báo',
      );
      expect(x, findsOneWidget);
      final strip0 = tester.getRect(find.byType(KInlineNotice));
      expect(tester.getRect(x).right, greaterThan(strip0.right - 24));
      expect(tester.getRect(x).top, lessThan(strip0.top + 24));
      await tester.tap(x);
      expect(closed, 1);
    });

    testWidgets('dismiss alone (no button) works', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(strip(action: null, onDismiss: () {}));
      expect(find.byType(TextButton), findsNothing);
      expect(find.byType(KIconButton), findsOneWidget);
    });

    testWidgets('a plain tone with no new option renders as before', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(_notice(message: 'Đã tắt ghi.', action: 'Bật', onAction: () {})),
      );
      final line = tester.getRect(find.text('Đã tắt ghi.'));
      expect(
        (tester.getRect(find.byType(TextButton)).center.dy - line.center.dy)
            .abs(),
        lessThan(6),
      );
    });

    testWidgets('200 % text: no overflow with two buttons and a dismiss', (
      tester,
    ) async {
      useWindow(tester, const Size(360, 900));
      await tester.pumpWidget(
        host(
          KInlineNotice(
            icon: KIcons.info,
            message: _msg,
            actionLabel: 'Huỷ',
            onAction: () {},
            secondaryActionLabel: 'Gửi bản rút gọn',
            onSecondaryAction: () {},
            onDismiss: () {},
            dismissLabel: 'Đóng thông báo',
          ),
          textScale: 2.0,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    test('asserts pairs and the dismiss label', () {
      expect(
        () => KInlineNotice(
          icon: KIcons.info,
          message: 'm',
          actionLabel: 'A',
          onAction: () {},
          secondaryActionLabel: 'B',
        ),
        throwsAssertionError,
      );
      expect(
        () => KInlineNotice(
          icon: KIcons.info,
          message: 'm',
          secondaryActionLabel: 'B',
          onSecondaryAction: () {},
        ),
        throwsAssertionError,
      );
      expect(
        () => KInlineNotice(icon: KIcons.info, message: 'm', onDismiss: () {}),
        throwsAssertionError,
      );
    });
  });

  final copyButton = find.byWidgetPredicate(
    (w) => w is KIconButton && w.tooltip == 'Sao chép lỗi',
  );

  group('icon action', () {
    Widget withIcon({VoidCallback? onPressed}) => KInlineNotice(
      icon: KIcons.info,
      message: 'Đã sao chép',
      iconAction: KInlineNoticeIconAction(
        icon: KIcons.copy,
        label: 'Sao chép lỗi',
        onPressed: onPressed ?? () {},
      ),
    );

    testWidgets('has semantics label, tooltip and taps', (tester) async {
      var taps = 0;
      await tester.pumpWidget(host(withIcon(onPressed: () => taps++)));
      expect(find.bySemanticsLabel('Sao chép lỗi'), findsWidgets);
      expect(copyButton, findsOneWidget);
      expect(tester.widget<KIconButton>(copyButton).tooltip, 'Sao chép lỗi');
      expect(find.byType(TextButton), findsNothing);
      await tester.tap(copyButton);
      expect(taps, 1);
    });

    testWidgets('stays on the first line at 200 % text', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(host(withIcon(), textScale: 2.0));
      final text = tester.getRect(find.text('Đã sao chép'));
      final button = tester.getRect(copyButton);
      expect(button.left, greaterThanOrEqualTo(text.right - 1));
      expect(button.top, lessThan(text.bottom));
      expect(tester.takeException(), isNull);
    });

    test('asserts with a text action', () {
      expect(
        () => KInlineNotice(
          icon: KIcons.info,
          message: 'm',
          actionLabel: 'A',
          onAction: () {},
          iconAction: KInlineNoticeIconAction(
            icon: KIcons.copy,
            label: 'c',
            onPressed: () {},
          ),
        ),
        throwsAssertionError,
      );
    });
  });

  group('retryAt countdown', () {
    final t0 = DateTime(2026, 11, 28, 10);
    var now = t0;
    String words(Duration d) {
      final s = d.inSeconds;
      return 'Thử lại sau ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    Widget band(VoidCallback onAction, {double scale = 1.0}) => host(
      KInlineNotice(
        icon: KIcons.info,
        message: 'Quá nhiều yêu cầu',
        actionLabel: 'Thử lại',
        onAction: onAction,
        retryAt: t0.add(const Duration(seconds: 48)),
        retryLabelOf: words,
        readyAnnouncement: 'Có thể thử lại',
        retryNow: () => now,
      ),
      textScale: scale,
    );

    Future<void> advance(WidgetTester tester, Duration d) async {
      now = now.add(d);
      await tester.pump(d);
    }

    testWidgets('disabled with time left, enabled after, one announcement', (
      tester,
    ) async {
      now = t0;
      var taps = 0;
      final messages = <Object?>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            m,
          ) async {
            messages.add(m);
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      await tester.pumpWidget(band(() => taps++));
      expect(find.text('Thử lại sau 0:48'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Thử lại sau 0:48')),
        isSemantics(isButton: true, isEnabled: false),
      );
      await tester.tap(find.byType(TextButton), warnIfMissed: false);
      expect(taps, 0);

      await advance(tester, const Duration(seconds: 1));
      expect(find.text('Thử lại sau 0:47'), findsOneWidget);
      await advance(tester, const Duration(seconds: 47));
      expect(find.text('Thử lại'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Thử lại')),
        isSemantics(isButton: true, isEnabled: true),
      );
      final said = messages.where((m) => '$m'.contains('Có thể thử lại'));
      expect(said.length, 1);
      await advance(tester, const Duration(seconds: 5));
      expect(messages.where((m) => '$m'.contains('Có thể thử lại')).length, 1);
      await tester.tap(find.byType(TextButton));
      expect(taps, 1);
    });

    testWidgets('short message stays stacked after the countdown ends', (
      tester,
    ) async {
      now = t0;
      useWindow(tester, const Size(600, 800));
      await tester.pumpWidget(band(() {}));
      bool stacked() =>
          tester.getTopLeft(find.byType(TextButton)).dy >=
          tester.getBottomLeft(find.text('Quá nhiều yêu cầu')).dy - 0.5;
      expect(stacked(), isTrue);
      await advance(tester, const Duration(seconds: 48));
      expect(find.text('Thử lại'), findsOneWidget);
      expect(stacked(), isTrue);
    });

    testWidgets('disposed mid-count leaves no timer', (tester) async {
      now = t0;
      await tester.pumpWidget(band(() {}));
      await advance(tester, const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
      // The binding fails the test at its end if a timer is pending.
    });

    testWidgets('narrow: action sits like other text actions at 200 %', (
      tester,
    ) async {
      now = t0;
      useWindow(tester, const Size(300, 800));
      await tester.pumpWidget(band(() {}, scale: 2.0));
      final text = tester.getRect(find.text('Quá nhiều yêu cầu'));
      final button = tester.getRect(find.byType(TextButton));
      expect(button.top, greaterThanOrEqualTo(text.bottom - 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('rounds the time left up: 0.4 s reads 0:01', (tester) async {
      now = t0.add(const Duration(milliseconds: 47600));
      await tester.pumpWidget(band(() {}));
      expect(find.text('Thử lại sau 0:01'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    Widget bandAt(DateTime at) => host(
      KInlineNotice(
        icon: KIcons.info,
        message: 'm',
        actionLabel: 'Thử lại',
        onAction: () {},
        retryAt: at,
        retryLabelOf: words,
        readyAnnouncement: 'Có thể thử lại',
        retryNow: () => now,
      ),
    );

    testWidgets('a later retryAt extends the running countdown', (
      tester,
    ) async {
      now = t0;
      await tester.pumpWidget(bandAt(t0.add(const Duration(seconds: 10))));
      await advance(tester, const Duration(seconds: 2));
      expect(find.text('Thử lại sau 0:08'), findsOneWidget);
      await tester.pumpWidget(bandAt(t0.add(const Duration(seconds: 30))));
      expect(find.text('Thử lại sau 0:28'), findsOneWidget);
      await advance(tester, const Duration(seconds: 1));
      expect(find.text('Thử lại sau 0:27'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a retryAt in the past is enabled, no announcement', (
      tester,
    ) async {
      now = t0;
      final messages = <Object?>[];
      tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<dynamic>(SystemChannels.accessibility, (
            m,
          ) async {
            messages.add(m);
            return null;
          });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockDecodedMessageHandler<dynamic>(
              SystemChannels.accessibility,
              null,
            ),
      );
      await tester.pumpWidget(bandAt(t0.add(const Duration(seconds: 10))));
      await tester.pumpWidget(bandAt(t0.subtract(const Duration(seconds: 1))));
      expect(find.text('Thử lại'), findsOneWidget);
      expect(
        tester.widget<TextButton>(find.byType(TextButton)).onPressed,
        isNotNull,
      );
      await advance(tester, const Duration(seconds: 5));
      expect(messages.where((m) => '$m'.contains('Có thể thử lại')), isEmpty);
    });

    test('asserts without a text action', () {
      expect(
        () => KInlineNotice(
          icon: KIcons.info,
          message: 'm',
          retryAt: DateTime(2030),
        ),
        throwsAssertionError,
      );
    });
  });

  testWidgets('secondaryFilled is a live region with its action', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    var pressed = 0;
    // Distinct container roles, so a mixed-up tone cannot hide.
    const scheme = ColorScheme.light(
      primaryContainer: Color(0xFF111111),
      onPrimaryContainer: Color(0xFF222222),
      secondaryContainer: Color(0xFF333333),
      onSecondaryContainer: Color(0xFF444444),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light)
            .copyWith(colorScheme: scheme),
        home: Scaffold(
          body: _notice(
            message: 'Found 12 songs.',
            tone: KInlineNoticeTone.secondaryFilled,
            action: 'Retry',
            onAction: () => pressed++,
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('Found 12 songs.')),
      matchesSemantics(label: 'Found 12 songs.', isLiveRegion: true),
    );
    await tester.tap(find.text('Retry'));
    expect(pressed, 1);
    // The tone reads from the secondary container roles.
    final strip = tester.widget<DecoratedBox>(
      find
          .ancestor(
            of: find.text('Found 12 songs.'),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    expect(
      (strip.decoration as BoxDecoration).color,
      scheme.secondaryContainer,
    );
    final text = tester.widget<Text>(find.text('Found 12 songs.'));
    expect(text.style?.color, scheme.onSecondaryContainer);
    handle.dispose();
  });

  group('emphasis', () {
    /// The bold runs of the notice's message, in order.
    List<String> boldRuns(WidgetTester tester, String message) {
      final text = tester.widget<Text>(find.text(message));
      final runs = <String>[];
      text.textSpan!.visitChildren((span) {
        if (span is TextSpan &&
            span.style?.fontWeight == FontWeight.w700 &&
            span.text != null) {
          runs.add(span.text!);
        }
        return true;
      });
      return runs;
    }

    Widget emphasised(String message, String? emphasis) => host(
      KInlineNotice(icon: KIcons.info, message: message, emphasis: emphasis),
    );

    testWidgets('the named part is bold, the rest plain', (tester) async {
      const message = 'Neon has its own colours.';
      await tester.pumpWidget(emphasised(message, 'Neon'));
      expect(boldRuns(tester, message), ['Neon']);
      // Read as one sentence.
      expect(find.text(message), findsOneWidget);
    });

    testWidgets('every occurrence is bold', (tester) async {
      const message = 'Use Neon for Neon.';
      await tester.pumpWidget(emphasised(message, 'Neon'));
      expect(boldRuns(tester, message), ['Neon', 'Neon']);
    });

    testWidgets(
      'no emphasis, empty emphasis or one the message lacks is plain',
      (tester) async {
        const message = 'Neon has its own colours.';
        for (final emphasis in <String?>[null, '', 'Vinyl']) {
          await tester.pumpWidget(emphasised(message, emphasis));
          expect(boldRuns(tester, message), isEmpty, reason: '$emphasis');
        }
      },
    );

    testWidgets('only whole words are bold', (tester) async {
      const message = 'Neon and Neo: Neon is not Neo\'s.';
      await tester.pumpWidget(emphasised(message, 'Neo'));
      expect(boldRuns(tester, message), ['Neo', 'Neo']);
      const vi = 'Của Neon, của a, a.';
      await tester.pumpWidget(emphasised(vi, 'a'));
      expect(boldRuns(tester, vi), ['a', 'a']);
    });

    testWidgets('the whole message can be the emphasis', (tester) async {
      await tester.pumpWidget(emphasised('Neon', 'Neon'));
      expect(boldRuns(tester, 'Neon'), ['Neon']);
    });
  });

  group('action look by tone', () {
    Color? fill(WidgetTester tester) => tester
        .widget<Material>(
          find
              .descendant(
                of: find.byType(KErrorAction),
                matching: find.byType(Material),
              )
              .first,
        )
        .color;

    for (final tone in [
      KInlineNoticeTone.error,
      KInlineNoticeTone.errorFilled,
    ]) {
      testWidgets('$tone: the action is the tonal error button', (
        tester,
      ) async {
        var taps = 0;
        await tester.pumpWidget(
          host(_notice(tone: tone, action: 'Thử lại', onAction: () => taps++)),
        );
        expect(find.byType(KErrorAction), findsOneWidget);
        expect(find.byType(TextButton), findsNothing);
        await tester.tap(find.text('Thử lại'));
        expect(taps, 1);
      });
    }

    testWidgets('error: fill is secondaryContainer', (tester) async {
      await tester.pumpWidget(
        host(
          _notice(
            tone: KInlineNoticeTone.error,
            action: 'Thử lại',
            onAction: () {},
          ),
        ),
      );
      final scheme = Theme.of(tester.element(find.text('Thử lại'))).colorScheme;
      expect(fill(tester), scheme.secondaryContainer);
    });

    testWidgets('errorFilled: fill is the band text colour at 12 %', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          _notice(
            tone: KInlineNoticeTone.errorFilled,
            action: 'Thử lại',
            onAction: () {},
          ),
        ),
      );
      final scheme = Theme.of(tester.element(find.text('Thử lại'))).colorScheme;
      expect(fill(tester), scheme.onErrorContainer.withValues(alpha: 0.12));
    });

    testWidgets('busy error action: spinner, locked, same semantics', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(
        host(
          KInlineNotice(
            icon: KIcons.info,
            message: 'x',
            tone: KInlineNoticeTone.error,
            actionLabel: 'Thử lại',
            onAction: () => taps++,
            actionBusy: true,
            actionBusyLabel: 'Đang thử lại',
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(KErrorAction), warnIfMissed: false);
      expect(taps, 0);
      expect(find.bySemanticsLabel('Đang thử lại'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('other tones keep the text action', (tester) async {
      await tester.pumpWidget(
        host(
          _notice(
            tone: KInlineNoticeTone.primaryFilled,
            action: 'Bật',
            onAction: () {},
          ),
        ),
      );
      expect(find.byType(TextButton), findsOneWidget);
      expect(find.byType(KErrorAction), findsNothing);
    });

    testWidgets('a long message at 200 % text still lays out with it', (
      tester,
    ) async {
      useWindow(tester, const Size(320, 640));
      await tester.pumpWidget(
        host(
          _notice(
            tone: KInlineNoticeTone.error,
            action: 'Thử lại',
            onAction: () {},
          ),
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
