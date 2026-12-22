import 'dart:ui' show SemanticsFlags, Tristate;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/setup/k_color_source_previews.dart';
import 'package:hilody_ui/src/widgets/setup/k_seek_style_card_parts.dart'
    show SeekStyleOptionsMark;
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';
import '../support/scaled_host.dart';

const _labels = KColorSourceLabels(
  title: 'Màu',
  caption: 'Màu của nút, mục đang chọn và nền Now Playing.',
  sourceGroup: 'Nguồn màu',
  image: 'Theo ảnh',
  custom: 'Tự chọn',
  imageGroup: 'Lấy màu từ',
  cover: 'Ảnh bìa',
  wallpaper: 'Hình nền máy',
  imageNote: 'Chưa phát bài thì dùng màu mặc định của Hilody.',
  light: 'Sáng',
  dark: 'Tối',
  followsLight: 'Theo màu Sáng',
  separateDark: 'Màu riêng cho theme tối',
  customNote: 'Màu được chỉnh theo theme để luôn dễ đọc.',
);

const _green = Color(0xFF43A047);
const _violet = Color(0xFF8E24AA);
const _phone = Size(400, 800);
const _desktop = Size(1400, 900);

/// Holds the values the app would hold, and what was tapped.
class _State {
  KColorSource source = KColorSource.cover;
  Color? wallpaper = const Color(0xFF4F7FC4);
  String? wallpaperCaption = 'Màu Material You';
  Widget? cover;
  KColorSource imageSource = KColorSource.cover;
  bool separateDark = false;
  final log = <String>[];
}

Future<_State> _open(
  WidgetTester tester, {
  KColorSourceLabels labels = _labels,
  String coverCaption = 'Blinding Lights',
  Size size = _phone,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
  bool anchored = true,
  void Function(_State)? setup,
}) async {
  useWindow(tester, size);
  final s = _State();
  setup?.call(s);
  final anchor = GlobalKey();
  await tester.pumpWidget(
    scaledHost(
      brightness: brightness,
      textScale: textScale,
      reduceMotion: reduceMotion,
      Align(
        alignment: Alignment.topLeft,
        child: Builder(
          builder: (context) => TextButton(
            key: anchor,
            onPressed: () => showKColorSourcePicker(
              context,
              anchor: anchored ? anchor : null,
              builder: (_, {required compact}) => StatefulBuilder(
                builder: (_, setState) => KColorSourcePicker(
                  compact: compact,
                  labels: labels,
                  source: s.source,
                  onSource: (v) => setState(() {
                    s.log.add(v.name);
                    s.source = v;
                  }),
                  imageSource: s.imageSource,
                  cover: s.cover,
                  coverCaption: coverCaption,
                  coverSeed: hilodySeed,
                  wallpaperCaption: s.wallpaperCaption,
                  wallpaperSeed: s.wallpaper,
                  light: _green,
                  dark: _violet,
                  separateDark: s.separateDark,
                  onPickLight: () => s.log.add('light'),
                  onPickDark: () => s.log.add('dark'),
                  onSeparateDark: (v) => setState(() => s.separateDark = v),
                ),
              ),
            ),
            child: const Text('Mở'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Mở'));
  await tester.pumpAndSettle();
  return s;
}

/// The frame of the card titled [title].
ShapeDecoration _shape(WidgetTester tester, String title) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: find.text(title), matching: find.byType(DecoratedBox)),
    )
    .map((b) => b.decoration)
    .whereType<ShapeDecoration>()
    .first;

SemanticsFlags _flags(WidgetTester tester, Pattern label) =>
    tester.getSemantics(find.bySemanticsLabel(label)).flagsCollection;

/// The switch row merges its parts, so the state is on the merged data.
Tristate _toggled(WidgetTester tester) => tester
    .getSemantics(find.byType(KSwitchRow))
    .getSemanticsData()
    .flagsCollection
    .isToggled;

void main() {
  for (final (name, size, anchored) in [
    ('phone', _phone, true),
    ('tablet', const Size(900, 700), true),
    ('desktop', _desktop, true),
    ('small desktop', const Size(1280, 720), true),
    ('desktop, no anchor', _desktop, false),
  ]) {
    for (final source in KColorSource.values) {
      for (final brightness in Brightness.values) {
        testWidgets('$name, ${source.name}, ${brightness.name}: fits at 100 '
            'and 200 % text', (tester) async {
          for (final scale in [1.0, 2.0]) {
            await _open(
              tester,
              size: size,
              anchored: anchored,
              textScale: scale,
              brightness: brightness,
              setup: (s) => s
                ..source = source
                ..separateDark = true,
            );
            expect(tester.takeException(), isNull);
            final width = tester.getSize(find.byType(KColorSourcePicker)).width;
            final sheet = size.width < 1200;
            expect(
              width,
              sheet ? lessThanOrEqualTo(KLayout.sheet) : closeTo(400, 4),
            );
            await tester.pumpWidget(const SizedBox());
          }
        });
      }
    }
  }

  testWidgets('cover and wallpaper: one card chosen, a tap changes it', (
    tester,
  ) async {
    final s = await _open(tester);
    expect(_flags(tester, 'Ảnh bìa').isSelected, Tristate.isTrue);
    expect(_flags(tester, 'Hình nền máy').isSelected, Tristate.isFalse);
    expect(find.byType(SeekStyleOptionsMark), findsNothing);
    await tester.tap(find.text('Hình nền máy'));
    await tester.pumpAndSettle();
    expect(s.log, ['wallpaper']);
    expect(_flags(tester, 'Hình nền máy').isSelected, Tristate.isTrue);
  });

  testWidgets('a card that is not chosen keeps an edge and its own fill', (
    tester,
  ) async {
    await _open(tester);
    final other = _shape(tester, 'Hình nền máy');
    final scheme = Theme.of(tester.element(find.text('Ảnh bìa'))).colorScheme;
    final side = (other.shape as RoundedRectangleBorder).side;
    expect(other.color, scheme.surface);
    expect(side.color, scheme.outlineVariant);
    expect(side.width, 2);
    final chosen = _shape(tester, 'Ảnh bìa').shape as RoundedRectangleBorder;
    expect(chosen.side.color, scheme.primary);
  });

  testWidgets('the tab already shown keeps the wallpaper choice', (
    tester,
  ) async {
    final s = await _open(
      tester,
      setup: (s) => s.source = KColorSource.wallpaper,
    );
    await tester.tap(find.text('Theo ảnh'));
    expect(s.log, isEmpty);
    await tester.tap(find.text('Tự chọn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Theo ảnh'));
    expect(s.log, ['custom', 'cover']);
  });

  for (final (name, wallpaper, back) in [
    ('the wallpaper', const Color(0xFF4F7FC4), 'wallpaper'),
    ('the cover while the wallpaper is off', null, 'cover'),
  ]) {
    testWidgets('From an image goes back to $name, by tap and by keys', (
      tester,
    ) async {
      final s = await _open(
        tester,
        size: _desktop,
        setup: (s) => s
          ..source = KColorSource.custom
          ..imageSource = KColorSource.wallpaper
          ..wallpaper = wallpaper,
      );
      await tester.tap(find.text('Theo ảnh'));
      await tester.pumpAndSettle();
      expect(s.log, [back]);

      s.log.clear();
      await tester.tap(find.text('Tự chọn'));
      await tester.pumpAndSettle();
      Focus.of(tester.element(find.text('Tự chọn'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(s.log, ['custom', back]);
    });
  }

  testWidgets('no wallpaper colour: the card says why, is never chosen and '
      'takes no tap or focus', (tester) async {
    final s = await _open(
      tester,
      size: _desktop,
      setup: (s) => s
        ..source = KColorSource.wallpaper
        ..wallpaper = null
        ..wallpaperCaption = 'Cần Android 12 trở lên',
    );
    final node = tester.getSemantics(find.bySemanticsLabel('Hình nền máy'));
    expect(node.flagsCollection.isEnabled, Tristate.isFalse);
    expect(node.flagsCollection.isSelected, Tristate.isFalse);
    expect(node.hint, 'Cần Android 12 trở lên');
    await tester.tap(find.text('Hình nền máy'), warnIfMissed: false);
    expect(s.log, isEmpty);

    Focus.of(tester.element(find.text('Ảnh bìa'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(s.log, isEmpty);
    expect(Focus.of(tester.element(find.text('Ảnh bìa'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(s.log, ['cover']);
  });

  testWidgets('no wallpaper colour: Tab passes the card by, and its words and '
      'picture are dimmed', (tester) async {
    await _open(
      tester,
      size: _desktop,
      setup: (s) => s
        ..wallpaper = null
        ..wallpaperCaption = 'Cần Android 12 trở lên',
    );
    bool focused(String title) =>
        Focus.of(tester.element(find.text(title))).hasPrimaryFocus;
    var reachedCover = false;
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reachedCover = reachedCover || focused('Ảnh bìa');
      expect(focused('Hình nền máy'), isFalse);
    }
    expect(reachedCover, isTrue);

    TextStyle style(String words) =>
        tester.widget<Text>(find.text(words)).style!;
    // Opaque ink of its own for the words, the picture at half.
    expect(style('Ảnh bìa').color, isNot(style('Hình nền máy').color));
    expect(style('Hình nền máy').color!.a, 1);
    final reason = style('Cần Android 12 trở lên').color!;
    expect(reason, isNot(style('Blinding Lights').color));
    expect(reason.a, 1);
    double fade(Type picture) => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byType(picture),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(fade(KColorWallpaperPreview), 0.5);
    expect(fade(KColorCoverPreview), 1);
  });

  testWidgets('the cover fills its picture; without one the logo shows', (
    tester,
  ) async {
    await _open(
      tester,
      setup: (s) => s.cover = const SizedBox.square(
        key: ValueKey('cover'),
        dimension: 160,
      ),
    );
    final picture = tester.getSize(find.byType(KColorCoverPreview));
    final cover = tester.getRect(find.byKey(const ValueKey('cover')));
    expect(cover.width, greaterThanOrEqualTo(picture.width - 0.01));
    expect(cover.height, greaterThanOrEqualTo(picture.height - 0.01));
    expect(find.byType(HilodyLogo), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await _open(tester);
    expect(find.byType(HilodyLogo), findsOneWidget);
  });

  testWidgets('the boxes sit on surface, the same distance apart linked or '
      'not', (tester) async {
    await _open(
      tester,
      size: _desktop,
      setup: (s) => s.source = KColorSource.custom,
    );
    final fields = find.byType(KColorField);
    final scheme = Theme.of(tester.element(fields.first)).colorScheme;
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(of: fields.first, matching: find.byType(DecoratedBox))
          .first,
    );
    expect((box.decoration as ShapeDecoration).color, scheme.surface);
    double gap() =>
        tester.getRect(fields.last).left - tester.getRect(fields.first).right;
    final linked = gap();
    await tester.tap(find.text('Màu riêng cho theme tối'));
    await tester.pumpAndSettle();
    expect(gap(), linked);
  });

  testWidgets('the keyboard ring of the switch is rounded and keeps off its '
      'words in a panel', (tester) async {
    await _open(
      tester,
      size: _desktop,
      setup: (s) => s.source = KColorSource.custom,
    );
    final row = find.byType(KSwitchRow);
    final ring = find.descendant(of: row, matching: find.byType(KFocusRing));
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      if (tester.widget<KFocusRing>(ring.first).visible) break;
    }
    final drawn = tester.widget<KFocusRing>(ring.first);
    expect(drawn.visible, isTrue);
    expect(drawn.radius.topLeft.x, greaterThan(0));
    final words = tester.getRect(find.text('Màu riêng cho theme tối'));
    final note = tester.getRect(find.text(_labels.customNote));
    expect(words.left, note.left);
    expect(words.left - tester.getRect(row).left, 8);
  });

  testWidgets(
    'the tint of the switch row: edge to edge in a sheet, rounded and '
    'inset in a panel, off the boxes in both',
    (tester) async {
      for (final size in [_phone, _desktop]) {
        final sheet = size == _phone;
        await _open(
          tester,
          size: size,
          setup: (s) => s.source = KColorSource.custom,
        );
        final row = tester.getRect(find.byType(KSwitchRow));
        final host = tester.getRect(find.byType(KColorSourcePicker));
        expect(row.left - host.left, sheet ? 0 : 8);
        expect(host.right - row.right, sheet ? 0 : 8);
        expect(
          row.top - tester.getRect(find.byType(KColorFieldPair)).bottom,
          8,
        );
        final words = tester.getRect(find.text('Màu riêng cho theme tối'));
        expect(words.left, tester.getRect(find.text(_labels.customNote)).left);
        final rounded = find.ancestor(
          of: find.byType(KSwitchRow),
          matching: find.byWidgetPredicate(
            (w) => w is ClipRRect && w.borderRadius == KRadius.lg,
          ),
        );
        expect(
          rounded.evaluate().any((e) => e.size == row.size),
          !sheet,
          reason: '$size',
        );
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('with no track the colour dots keep off the logo', (
    tester,
  ) async {
    for (final size in [const Size(360, 800), _desktop]) {
      await _open(tester, size: size);
      final dots = tester.getRect(
        find.descendant(
          of: find.byType(KColorCoverPreview),
          matching: find.byType(Row),
        ),
      );
      final logo = tester.getRect(find.byType(HilodyLogo));
      expect(logo.overlaps(dots.inflate(KSpace.x1)), isFalse, reason: '$size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('custom: linked boxes open the one colour, separate ones their '
      'own', (tester) async {
    final s = await _open(tester, setup: (s) => s.source = KColorSource.custom);
    expect(find.byIcon(KIcons.colorLink), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Sáng, #43A047'));
    await tester.tap(find.bySemanticsLabel('Tối, Theo màu Sáng'));
    expect(s.log, ['light', 'light']);

    expect(_toggled(tester), Tristate.isFalse);
    await tester.tap(find.text('Màu riêng cho theme tối'));
    await tester.pumpAndSettle();
    expect(_toggled(tester), Tristate.isTrue);
    expect(find.byIcon(KIcons.colorLink), findsNothing);
    await tester.tap(find.bySemanticsLabel('Tối, #8E24AA'));
    expect(s.log.last, 'dark');
  });

  testWidgets('the boxes show the colour toned for their theme', (
    tester,
  ) async {
    await _open(tester, setup: (s) => s.source = KColorSource.custom);
    final fields = tester.widgetList<KColorField>(find.byType(KColorField));
    expect(
      [for (final f in fields) f.shown],
      [
        hilodyColorScheme(_green, Brightness.light).primary,
        hilodyColorScheme(_green, Brightness.dark).primary,
      ],
    );
  });

  testWidgets('desktop: the track of the tabs stands out from the panel; '
      'Esc closes', (tester) async {
    await _open(tester, size: _desktop, reduceMotion: true);
    final tabs = find.byType(KSegmented<bool>);
    final scheme = Theme.of(tester.element(tabs)).colorScheme;
    expect(
      tester.widget<KSegmented<bool>>(tabs).trackColor,
      scheme.surfaceContainerHighest,
    );
    // And the control draws it.
    expect(
      tester
          .widgetList<Container>(
            find.descendant(of: tabs, matching: find.byType(Container)),
          )
          .map((c) => c.decoration)
          .whereType<ShapeDecoration>()
          .first
          .color,
      scheme.surfaceContainerHighest,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(KColorSourcePicker), findsNothing);
  });

  testWidgets('a close button only in the desktop dialog', (tester) async {
    for (final (size, anchored, buttons) in [
      (_phone, true, 0),
      (_desktop, true, 0),
      (_desktop, false, 1),
    ]) {
      await _open(tester, size: size, anchored: anchored);
      expect(find.byIcon(KIcons.close), findsNWidgets(buttons));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a settings row shows the swatch before its chevron', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        SetupValueRow(
          title: const Text('Màu'),
          value: const Text('Tự chọn'),
          trailing: const KColorSwatch.split(_green, _violet),
          onTap: () {},
        ),
      ),
    );
    expect(tester.getSize(find.byType(KColorSwatch)), const Size(24, 24));
    expect(
      tester.getCenter(find.byType(KColorSwatch)).dx,
      lessThan(tester.getCenter(find.byIcon(KIcons.chevronRight)).dx),
    );
  });

  group('card words with the real font', () {
    setUpAll(loadBundledNunito);

    const en = KColorSourceLabels(
      title: 'Color',
      caption: 'Color of buttons, selection and Now Playing.',
      sourceGroup: 'Color source',
      image: 'From an image',
      custom: 'Custom',
      imageGroup: 'Take the color from',
      cover: 'Cover art',
      wallpaper: 'Device wallpaper',
      imageNote: 'The default color is used when nothing plays.',
      light: 'Light',
      dark: 'Dark',
      followsLight: 'Follows Light',
      separateDark: 'Separate color for the dark theme',
      customNote: 'The color is adjusted for the theme.',
    );

    for (final (language, labels, noTrack, reasons) in [
      (
        'vi',
        _labels,
        'Chưa phát bài · màu mặc định',
        ['Cần Android 12 trở lên', 'Hệ thống không cung cấp màu'],
      ),
      (
        'en',
        en,
        'Nothing playing · default color',
        ['Needs Android 12 or later', 'The system gives no color'],
      ),
    ]) {
      for (final (name, size) in [
        ('360 dp', const Size(360, 800)),
        ('412 dp', const Size(412, 900)),
        ('400 dp panel', _desktop),
      ]) {
        testWidgets('$language, $name: nothing is cut up to 200 %', (
          tester,
        ) async {
          for (final scale in [1.0, 1.3, 1.5, 1.8, 2.0]) {
            for (final reason in reasons) {
              await _open(
                tester,
                size: size,
                textScale: scale,
                labels: labels,
                coverCaption: noTrack,
                setup: (s) => s
                  ..wallpaper = null
                  ..wallpaperCaption = reason,
              );
              expect(tester.takeException(), isNull);
              for (final words in [
                labels.cover,
                labels.wallpaper,
                noTrack,
                reason,
              ]) {
                final p = tester.renderObject<RenderParagraph>(
                  find.text(words),
                );
                final why = '"$words" at $scale';
                expect(p.didExceedMaxLines, isFalse, reason: why);
                // No word is broken in the middle either.
                expect(
                  p.getMinIntrinsicWidth(double.infinity),
                  lessThanOrEqualTo(p.size.width + 0.5),
                  reason: why,
                );
              }
              await tester.pumpWidget(const SizedBox());
            }
          }
        });
      }
    }

    testWidgets('360 dp at 100 %: the names stay on one line, 16 dp in', (
      tester,
    ) async {
      await _open(tester, size: const Size(360, 800), labels: en);
      for (final words in [en.cover, en.wallpaper]) {
        expect(tester.getSize(find.text(words)).height, 20, reason: words);
      }
      expect(tester.getTopLeft(find.byType(KColorCoverPreview)).dx, 16 + 12);
    });
  });
}
