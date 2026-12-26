import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_folder_picker_rows.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

double _contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

/// The two-line rows, each built on or off: title 'T', second line 'S'.
final _rows = <String, Widget Function(bool on)>{
  'SelectionRow': (on) => SelectionRow(
    title: const Text('T'),
    subtitle: const Text('S'),
    leading: const Icon(KIcons.play),
    selected: false,
    enabled: on,
    onTap: () {},
  ),
  'SelectionRow selected': (on) => SelectionRow(
    title: const Text('T'),
    subtitle: const Text('S'),
    leading: const Icon(KIcons.play),
    selected: true,
    enabled: on,
    onTap: () {},
  ),
  for (final dense in [false, true])
    'KListRow dense $dense': (on) => KListRow(
      title: const Text('T'),
      subtitle: const Text('S'),
      leading: const Icon(KIcons.play),
      dense: dense,
      enabled: on,
      onTap: () {},
    ),
  for (final danger in [false, true])
    'KMenuRow danger $danger': (on) => KMenuRowTile(
      row: KMenuRow(
        title: 'T',
        subtitle: 'S',
        icon: KIcons.play,
        danger: danger,
        enabled: on,
        onTap: () {},
      ),
      onActivate: (_) {},
    ),
  'SetupRowFrame': (on) => SetupRowFrame(
    title: const Text('T'),
    subtitle: const Text('S'),
    leading: const Icon(KIcons.play),
    enabled: on,
    onTap: () {},
  ),
  'SetupRowFrame coming soon': (on) => SetupRowFrame(
    title: const Text('T'),
    subtitle: const Text('S'),
    leading: const Icon(KIcons.play),
    comingSoon: !on,
    soonLabel: 'Soon',
    onTap: () {},
  ),
  'SelectionRow.action': (on) => SelectionRow.action(
    title: const Text('T'),
    subtitle: const Text('S'),
    disabledReason: on ? null : 'S',
    leading: const Icon(KIcons.play),
    onTap: () {},
  ),
  for (final selected in [false, true])
    'KMediaCard selected $selected': (on) => KMediaCard(
      title: 'T',
      line2: 'S',
      selected: selected,
      selecting: selected,
      dimmed: !on,
      leading: const Icon(KIcons.play),
    ),
  'KFolderPickerRow': (on) => KFolderPickerRow(
    entry: KFolderEntry(id: 'f', name: 'T', blocked: on ? null : 'S'),
    onTap: () {},
  ),
};

void main() {
  /// Ink as painted, over [ground] (an ink may be translucent).
  (Color, double) ink(WidgetTester tester, Finder text, Color ground) {
    final style = tester.renderObject<RenderParagraph>(text).text.style!;
    return (Color.alphaBlend(style.color!, ground), style.fontSize!);
  }

  for (final brightness in Brightness.values) {
    for (final seed in const [
      hilodySeed,
      Color(0xFFB3261E),
      Color(0xFF3366CC),
    ]) {
      testWidgets('a disabled row reads and looks off ($brightness, $seed)', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 800));
        final theme = buildHilodyTheme(brightness: brightness, seed: seed);
        final scheme = theme.colorScheme;
        Future<void> show(Widget row) async {
          await tester.pumpWidget(
            host(
              Theme(
                data: theme,
                child: ListView(children: [row]),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        for (final MapEntry(key: name, value: build) in _rows.entries) {
          final grounds = switch (name) {
            'KMediaCard selected true' => [
              KRowColors.selected(scheme, brightness),
            ],
            'SelectionRow selected' => [scheme.secondaryContainer],
            _ => [
              scheme.surfaceContainerLow,
              scheme.surfaceContainerHigh,
              scheme.surfaceContainerLowest,
            ],
          };
          for (final ground in grounds) {
            await show(build(true));
            final onTitle = ink(tester, find.text('T'), ground);
            // An allowed folder has no second line.
            final onSub = find.text('S').evaluate().isEmpty
                ? null
                : ink(tester, find.text('S'), ground);
            await show(build(false));
            final title = ink(tester, find.text('T'), ground);
            final sub = ink(tester, find.text('S'), ground);
            final t = _contrast(title.$1, ground);
            final s = _contrast(sub.$1, ground);
            expect(t, greaterThanOrEqualTo(4.5), reason: '$name title');
            expect(s, greaterThanOrEqualTo(3), reason: '$name line 2');
            expect(t / s, greaterThanOrEqualTo(1.25), reason: name);
            expect(title.$2, onTitle.$2, reason: '$name title size');
            if (!name.contains('danger true')) {
              expect(
                t,
                lessThan(_contrast(onTitle.$1, ground) * .85),
                reason: '$name title looks off',
              );
            } else {
              expect(title.$1, isNot(onTitle.$1), reason: name);
            }
            if (onSub != null) {
              expect(sub.$2, onSub.$2, reason: '$name line 2 size');
              if (!name.contains('danger true')) {
                expect(
                  s,
                  lessThan(_contrast(onSub.$1, ground) * .85),
                  reason: '$name line 2 looks off',
                );
              }
            }
          }
        }
      });
    }

    testWidgets('icon and picture of a disabled row are off ($brightness)', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      Future<(Color?, double)> look(Widget row) async {
        await tester.pumpWidget(
          host(ListView(children: [row]), brightness: brightness),
        );
        await tester.pumpAndSettle();
        final icon = find.byType(Icon).first;
        final glyph = find.descendant(
          of: icon,
          matching: find.byType(RichText),
        );
        var opacity = 1.0;
        for (final e
            in find
                .ancestor(of: icon, matching: find.byType(Opacity))
                .evaluate()) {
          opacity *= (e.widget as Opacity).opacity;
        }
        for (final e
            in find
                .ancestor(of: icon, matching: find.byType(AnimatedOpacity))
                .evaluate()) {
          opacity *= (e.widget as AnimatedOpacity).opacity;
        }
        return (tester.widget<RichText>(glyph).text.style?.color, opacity);
      }

      for (final MapEntry(key: name, value: build) in _rows.entries) {
        final on = await look(build(true));
        final off = await look(build(false));
        expect(off, isNot(on), reason: name);
      }
    });
  }

  for (final (size, title) in [
    (const Size(400, 800), 16.0),
    (const Size(1300, 800), 14.0),
  ]) {
    testWidgets('menu row at $size: title $title, line 2 is 12 and softer', (
      tester,
    ) async {
      useWindow(tester, size);
      await tester.pumpWidget(host(_rows['KMenuRow danger false']!(true)));
      final scheme = Theme.of(tester.element(find.text('T'))).colorScheme;
      expect(ink(tester, find.text('T'), scheme.surface), (
        scheme.onSurface,
        title,
      ));
      expect(ink(tester, find.text('S'), scheme.surface), (
        scheme.onSurfaceVariant,
        12.0,
      ));
    });
  }

  testWidgets('the end icon of a disabled row changes ink and does not fade', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        ListView(
          children: const [
            SetupRowFrame(
              title: Text('T'),
              trailing: Icon(KIcons.chevronRight),
              enabled: false,
            ),
          ],
        ),
      ),
    );
    final icon = find.byIcon(KIcons.chevronRight);
    final theme = Theme.of(tester.element(icon));
    final glyph = tester.widget<RichText>(
      find.descendant(of: icon, matching: find.byType(RichText)),
    );
    expect(
      glyph.text.style?.color,
      KRowColors.disabledIcon(theme.colorScheme, theme.brightness),
    );
    for (final e
        in find.ancestor(of: icon, matching: find.byType(Opacity)).evaluate()) {
      expect((e.widget as Opacity).opacity, 1);
    }
  });

  testWidgets('pictures, badges, marks and controls fade once and keep their '
      'state when the row turns off', (tester) async {
    useWindow(tester, const Size(400, 800));
    double fadeOf(Finder f) {
      var o = 1.0;
      for (final e
          in find.ancestor(of: f, matching: find.byType(Opacity)).evaluate()) {
        o *= (e.widget as Opacity).opacity;
      }
      for (final e
          in find
              .ancestor(of: f, matching: find.byType(AnimatedOpacity))
              .evaluate()) {
        o *= (e.widget as AnimatedOpacity).opacity;
      }
      return o;
    }

    const picture = _Probe(key: Key('picture'));
    const end = _Probe(key: Key('end'));
    final rows = <String, (Widget Function(bool on), List<Finder>)>{
      'SelectionRow': (
        (on) => SelectionRow(
          title: const Text('T'),
          leading: picture,
          selected: true,
          multi: true,
          enabled: on,
          proLabel: 'Pro',
          onTap: () {},
        ),
        [find.byWidget(picture), find.text('Pro'), find.byType(KCheckMark)],
      ),
      for (final dense in [false, true])
        'KListRow dense $dense': (
          (on) => KListRow(
            title: const Text('T'),
            leading: picture,
            trailing: end,
            dense: dense,
            enabled: on,
            onTap: () {},
          ),
          [find.byWidget(picture), find.byWidget(end)],
        ),
      'KMenuRow': (
        (on) => KMenuRowTile(
          row: KMenuRow(
            title: 'T',
            leading: picture,
            proLabel: 'Pro',
            enabled: on,
            onTap: () {},
          ),
          onActivate: (_) {},
        ),
        [find.byWidget(picture), find.text('Pro')],
      ),
      'SetupRowFrame': (
        (on) => SetupRowFrame(
          title: const Text('T'),
          leading: picture,
          trailing: end,
          enabled: on,
        ),
        [find.byWidget(picture), find.byWidget(end)],
      ),
      'KMediaCard': (
        (on) => KMediaCard(
          title: 'T',
          leading: picture,
          trailing: end,
          dimmed: !on,
        ),
        [find.byWidget(picture), find.byWidget(end)],
      ),
    };
    for (final MapEntry(key: name, value: (build, parts)) in rows.entries) {
      List<double>? on;
      State? state;
      for (final enabled in [true, false]) {
        await tester.pumpWidget(host(ListView(children: [build(enabled)])));
        await tester.pumpAndSettle();
        final seen = [for (final p in parts) fadeOf(p)];
        final now = tester.state(find.byWidget(picture));
        if (enabled) {
          on = seen;
          state = now;
        } else {
          // SelectionRow with a Pro lock already halves its picture when on.
          expect(seen, everyElement(0.5), reason: '$name $on');
          if (name != 'SelectionRow') expect(on, everyElement(1), reason: name);
          // An active setup row sits in a Material of its own, so it remounts.
          if (name != 'SetupRowFrame') {
            expect(now, same(state), reason: '$name restarted its picture');
          }
        }
      }
    }
  });
}

class _Probe extends StatefulWidget {
  const _Probe({super.key});

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 24);
}
