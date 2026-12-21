import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:hilody_ui/src/widgets/collections/k_folder_picker_rows.dart';

import '../support/host.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  final hi = x > y ? x : y;
  final lo = x > y ? y : x;
  return (hi + .05) / (lo + .05);
}

TextStyle? _paintedText(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text)).text.style;

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'disabled row ink keeps title and subtitle contrast ($brightness)',
      (tester) async {
        useWindow(tester, const Size(800, 900));
        await tester.pumpWidget(
          host(
            ListView(
              children: [
                const SelectionRow(
                  title: Text('Selection on'),
                  subtitle: Text('Selection detail'),
                  leading: Icon(KIcons.play),
                  selected: false,
                  enabled: true,
                ),
                const SelectionRow(
                  title: Text('Selection off'),
                  subtitle: Text('Selection reason'),
                  leading: Icon(KIcons.play),
                  selected: false,
                  enabled: false,
                ),
                KListRow(
                  title: const Text('List on'),
                  subtitle: const Text('List detail'),
                  leading: const Icon(KIcons.play),
                  onTap: () {},
                ),
                const KListRow(
                  title: Text('List off'),
                  subtitle: Text('List reason'),
                  leading: Icon(KIcons.play),
                  enabled: false,
                ),
                KMenuRowTile(
                  row: const KMenuRow(
                    title: 'Menu on',
                    subtitle: 'Menu detail',
                    icon: KIcons.play,
                  ),
                  onActivate: (_) {},
                ),
                KMenuRowTile(
                  row: const KMenuRow(
                    title: 'Menu danger',
                    subtitle: 'Menu reason',
                    icon: KIcons.delete,
                    enabled: false,
                    danger: true,
                  ),
                  onActivate: (_) {},
                ),
                SetupRowFrame(
                  title: const Text('Setup off'),
                  subtitle: const Text('Setup reason'),
                  leading: const Icon(KIcons.play),
                  enabled: false,
                ),
                KMediaCard(
                  title: 'Card off',
                  line2: 'Card reason',
                  dimmed: true,
                  leading: const SizedBox.square(dimension: 56),
                ),
                KFolderPickerRow(
                  entry: const KFolderEntry(
                    id: 'blocked',
                    name: 'Folder off',
                    blocked: 'Folder reason',
                  ),
                  onTap: () {},
                ),
              ],
            ),
            brightness: brightness,
          ),
        );
        final scheme = buildHilodyTheme(brightness: brightness).colorScheme;
        final surface = scheme.surfaceContainerLow;
        final pairs = <(String, String, Color, Color)>[
          (
            'Selection on',
            'Selection detail',
            scheme.onSurface,
            scheme.onSurfaceVariant,
          ),
          (
            'Selection off',
            'Selection reason',
            KRowColors.disabledTitle(scheme, brightness),
            KRowColors.disabledSubtitle(scheme, brightness),
          ),
          ('List on', 'List detail', scheme.onSurface, scheme.onSurfaceVariant),
          (
            'List off',
            'List reason',
            KRowColors.disabledTitle(scheme, brightness),
            KRowColors.disabledSubtitle(scheme, brightness),
          ),
          ('Menu on', 'Menu detail', scheme.onSurface, scheme.onSurfaceVariant),
          (
            'Menu danger',
            'Menu reason',
            KRowColors.disabledTitle(scheme, brightness, danger: true),
            KRowColors.disabledSubtitle(scheme, brightness, danger: true),
          ),
          (
            'Setup off',
            'Setup reason',
            KRowColors.disabledTitle(scheme, brightness),
            KRowColors.disabledSubtitle(scheme, brightness),
          ),
          (
            'Card off',
            'Card reason',
            KRowColors.disabledTitle(scheme, brightness),
            KRowColors.disabledSubtitle(scheme, brightness),
          ),
          (
            'Folder off',
            'Folder reason',
            KRowColors.disabledTitle(scheme, brightness),
            KRowColors.disabledSubtitle(scheme, brightness),
          ),
        ];
        for (final (title, subtitle, _, _) in pairs) {
          final actualTitle = _paintedText(tester, title)!.color;
          final actualSubtitle = _paintedText(tester, subtitle)!.color;
          expect(actualTitle, isNotNull, reason: title);
          expect(actualSubtitle, isNotNull, reason: subtitle);
          expect(
            _contrast(actualTitle!, surface),
            greaterThanOrEqualTo(4.5),
            reason: title,
          );
          expect(
            _contrast(actualSubtitle!, surface),
            greaterThanOrEqualTo(3),
            reason: subtitle,
          );
          expect(
            _contrast(actualTitle, surface) /
                _contrast(actualSubtitle, surface),
            greaterThanOrEqualTo(1.25),
            reason: title,
          );
        }
        expect(
          _paintedText(tester, 'Selection off')!.fontSize,
          _paintedText(tester, 'Selection on')!.fontSize,
        );
        expect(
          _paintedText(tester, 'List off')!.fontSize,
          _paintedText(tester, 'List on')!.fontSize,
        );
        expect(
          _paintedText(tester, 'Card off')!.fontSize,
          _paintedText(tester, 'Card off')!.fontSize,
        );
        final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
        expect(
          icons.any(
            (i) => i.color == KRowColors.disabledIcon(scheme, brightness),
          ),
          isTrue,
        );
      },
    );
  }
}
