import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/playlists/dialogs/playlist_name_dialog.dart';
import 'package:hilody/src/screens/plugins/install/link_install_dialog.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(WidgetTester tester, Size size, {required bool link}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKDialog<Object>(
              context,
              builder: (_) => link
                  ? const LinkInstallDialog()
                  : PlaylistNameDialog(
                      title: 'New playlist',
                      confirmLabel: 'Create',
                      initialName: 'Songs',
                      submit: (_) async {},
                    ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder get _surface => find
    .descendant(of: find.byType(Dialog), matching: find.byType(Material))
    .first;

void main() {
  for (final link in [false, true]) {
    final title = link ? 'Install from link' : 'New playlist';
    testWidgets('keyboard keeps $title visible and interactive in landscape', (
      tester,
    ) async {
      await _open(tester, const Size(800, 392), link: link);
      final field = find.byType(TextField);
      final focus = tester
          .widget<EditableText>(find.byType(EditableText))
          .focusNode;
      await tester.enterText(field, 'Songs');
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(_surface), const Rect.fromLTWH(0, 0, 800, 162));
      expect(focus.hasFocus, isTrue);
      for (final target in [
        find.text(title),
        field,
        find.text('Cancel'),
        find.text(link ? 'Continue' : 'Create'),
      ]) {
        final rect = tester.getRect(target);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(162));
        expect(target.hitTestable(), findsOneWidget);
      }
      await tester.tap(field);
      await tester.enterText(field, 'Playlist');
      await tester.pump();
      await tester.tap(find.text(link ? 'Continue' : 'Create'));
      await tester.pumpAndSettle();
      if (link) {
        expect(find.text('Invalid URL'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(Dialog), findsNothing);
    });
  }

  testWidgets(
    'system padding counts towards the keyboard threshold on mobile only',
    (tester) async {
      for (final width in [800.0, 1300.0]) {
        await _open(tester, Size(width, 540), link: false);
        // 310 dp clears the card minimum. The top inset leaves only 278.
        tester.view.viewInsets = const FakeViewPadding(bottom: 230);
        await tester.pumpAndSettle();
        expect(tester.getSize(_surface).width, KLayout.dialog);
        tester.view.padding = const FakeViewPadding(top: 32);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(_surface).width,
          width == 800 ? 800 : KLayout.dialog,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        tester.view.resetPadding();
        tester.view.resetViewInsets();
      }
    },
  );

  testWidgets(
    'portrait input stays a card and restores it when keyboard hides',
    (tester) async {
      await _open(tester, const Size(400, 800), link: false);
      expect(tester.getSize(_surface).width, 320);
      tester.view.physicalSize = const Size(800, 392);
      tester.view.viewInsets = const FakeViewPadding(bottom: 230);
      await tester.pumpAndSettle();
      expect(tester.getSize(_surface).width, 800);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getSize(_surface).width, KLayout.dialog);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
    },
  );
}
