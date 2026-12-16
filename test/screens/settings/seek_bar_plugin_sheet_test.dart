import 'dart:ui' show Size;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../playback/support/seek_style_fixtures.dart';
import '../../support/icon_button_finders.dart';
import '../plugins/support/install_fixtures.dart';
import 'support/settings_host.dart';

const _tall = Size(400, 2400);

String _key(String slug) => 'plugin:${sampleId(slug)}';

/// Opens the sheet of the plugin [slug] (the style in use) from the page.
Future<SettingsHarness> _open(
  WidgetTester tester,
  String slug, {
  UnreadableReason? unreadable,
  List<Override> overrides = const [],
  bool star = false,
  double textScale = 1,
  // The "Customise" button opens the style in use, which is Bars while the
  // plugin cannot be read: that plugin's own sheet opens from its card.
  bool fromCard = false,
  FakeInstalledSeekStyles? fake,
}) async {
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.seekBar,
    size: _tall,
    textScale: textScale,
    reduceMotion: true,
    scaffold: true,
    overrides: [
      FakeInstalledSeekStyles([sampleStyle(slug, unreadable: unreadable)])
          .asOverride,
      seekSkinNever,
      mainStyleIs(slug),
      if (star) starIs(slug),
      ...overrides,
    ],
  );
  await tester.tap(
    fromCard ? find.text(sampleStyle(slug).name) : find.text('Customise').first,
  );
  await tester.pumpAndSettle();
  return h;
}

/// Whether the header ↺ is enabled (it dims while the style is at its origin).
bool _resetEnabled(WidgetTester tester) =>
    tester
        .widget<KIconButton>(byIconButton('Reset Neon to the plugin\'s'))
        .onPressed !=
    null;

Map<String, dynamic>? _tuning(SettingsHarness h, String slug) {
  final all = h.store.read('playback.seek_bar_tuning');
  return all is Map ? (all[_key(slug)] as Map?)?.cast<String, dynamic>() : null;
}

void main() {
  group('colour row', () {
    testWidgets('a plugin with colours: own or mine, with its dots', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      expect(find.text('Customise · Neon'), findsOneWidget);
      expect(find.text('Style from a plugin · based on Bars'), findsOneWidget);
      expect(find.text('The plugin\'s'), findsOneWidget);
      expect(find.text('My colour'), findsOneWidget);
      expect(
        find.text(
          'Keeps the colours the plugin sets. Changing the colour on the '
          'Seek bar page does not affect this style.',
        ),
        findsOneWidget,
      );
      // Nothing to reset yet: the header icon is dim, no text reset anywhere.
      expect(_resetEnabled(tester), isFalse);
      await tester.tap(find.text('My colour'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), {'colour': 'mine'});
      expect(_resetEnabled(tester), isTrue, reason: 'My colour differs');
      expect(find.text('Back to the plugin\'s'), findsNothing);
      await tester.tap(find.text('The plugin\'s'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), isNull);
      expect(_resetEnabled(tester), isFalse);
      await tester.tap(find.text('My colour'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The plugin\'s'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), isNull);
    });

    testWidgets('a plugin with theme roles only says where its colour is', (
      tester,
    ) async {
      await _open(tester, 'runner');
      expect(
        find.text(
          'This plugin sets no colours of its own, so it follows the Colour '
          'section of the Seek bar page.',
        ),
        findsOneWidget,
      );
      expect(find.text('My colour'), findsNothing);
    });
  });

  group('rows', () {
    testWidgets('a row the plugin fixes is locked with its reason', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      expect(find.byType(KLockedRow), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(
        find.text(
          'Always off with a plugin style: the effect belongs to the plugin.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), isNull);
    });

    testWidgets('an image thumb and the effect are locked on a flat base', (
      tester,
    ) async {
      await _open(tester, 'runner');
      expect(find.byType(KLockedRow), findsNWidgets(2));
      expect(find.text('Plugin image'), findsOneWidget);
      expect(find.text('The plugin uses its own image thumb.'), findsOneWidget);
    });

    testWidgets('a Lottie thumb says Lottie', (tester) async {
      await _open(tester, 'vinyl');
      expect(find.text('Plugin Lottie'), findsOneWidget);
    });

    testWidgets('a change is stored against the plugin origin, no row reset', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      // Neon starts at loose density.
      await tester.tap(find.text('Medium').first);
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), {'density': 'mid'});
      expect(find.textContaining('Back to the plugin'), findsNothing);
      expect(_resetEnabled(tester), isTrue);
    });

    testWidgets('reset puts every key and the colour back and says so', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      expect(_resetEnabled(tester), isFalse);
      await tester.tap(find.text('My colour'));
      await tester.tap(find.text('Medium').first);
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), {'colour': 'mine', 'density': 'mid'});
      await tester.tap(byIconButton('Reset Neon to the plugin\'s'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), isNull);
      expect(find.text('Neon set to the plugin\'s.'), findsOneWidget);
      expect(find.text('Reset all to the plugin\'s'), findsNothing);
      expect(_resetEnabled(tester), isFalse);
    });

    testWidgets('Undo restores the exact previous values, once', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      await tester.tap(find.text('My colour'));
      await tester.tap(find.text('Medium').first);
      await tester.pumpAndSettle();
      final before = _tuning(h, 'neon');
      await tester.tap(byIconButton('Reset Neon to the plugin\'s'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), isNull);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), before);
    });

    testWidgets('phone size: the toast and Undo are over the bottom sheet', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      await tester.tap(find.text('My colour'));
      await tester.pumpAndSettle();
      final before = _tuning(h, 'neon');
      await tester.tap(byIconButton('Reset Neon to the plugin\'s'));
      await tester.pumpAndSettle();
      final sheet = tester.getRect(find.byType(KCustomiseSheetFrame));
      final toast = tester.getRect(find.text('Neon set to the plugin\'s.'));
      expect(toast.top, greaterThanOrEqualTo(sheet.top));
      expect(toast.bottom, lessThanOrEqualTo(sheet.bottom));
      expect(find.text('Undo').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), before);
    });

    testWidgets('Undo is skipped after the user edited since the reset', (
      tester,
    ) async {
      final h = await _open(tester, 'neon');
      await tester.tap(find.text('My colour'));
      await tester.pumpAndSettle();
      await tester.tap(byIconButton('Reset Neon to the plugin\'s'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Medium').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(_tuning(h, 'neon'), {'density': 'mid'});
    });

    testWidgets('the remove button stays alone at the bottom', (tester) async {
      await _open(tester, 'neon');
      expect(byIconButton('Remove plugin'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(KCustomiseSheetFrame),
          matching: find.byType(KModalButton),
        ),
        findsNothing,
      );
    });
  });

  group('the ★ switch', () {
    testWidgets('only a flat or squiggle base has it, and it moves ★', (
      tester,
    ) async {
      final h = await _open(tester, 'rocket');
      await tester.ensureVisible(find.text('Fallback style ★'));
      await tester.tap(find.text('Fallback style ★'));
      await tester.pumpAndSettle();
      expect(h.store.read('playback.seek_bar_fallback'), _key('rocket'));
      // Held now: the style in use did not change.
      expect(h.store.read('playback.seek_bar_style'), isNull);
    });

    testWidgets('a wave base has none', (tester) async {
      await _open(tester, 'neon');
      expect(find.text('Fallback style ★'), findsNothing);
    });

    testWidgets('aligns horizontally with the segmented option rows', (
      tester,
    ) async {
      await _open(tester, 'rocket');
      final sheet = find.byType(KCustomiseSheetFrame);
      final sheetRect = tester.getRect(sheet);
      final optionTitle = tester.getRect(
        find.descendant(of: sheet, matching: find.text('Colour')),
      );
      final fallbackTitle = tester.getRect(
        find.descendant(of: sheet, matching: find.text('Fallback style ★')),
      );
      final switchRect = tester.getRect(
        find.descendant(of: sheet, matching: find.byType(KSwitch)),
      );
      expect(fallbackTitle.left, moreOrLessEquals(optionTitle.left, epsilon: 1));
      expect(
        switchRect.right,
        moreOrLessEquals(sheetRect.right - KSpace.x6, epsilon: 1),
      );
    });
  });

  group('an unreadable plugin', () {
    for (final (reason, text) in [
      (UnreadableReason.broken, 'plugin.json cannot be read.'),
      (
        UnreadableReason.packageMissing,
        'The plugin\'s package is no longer on this device. Install it again '
            'from the plugin store.',
      ),
      (
        UnreadableReason.reinstallFromFile,
        'The plugin\'s package is no longer on this device. Pick the package '
            'file again to install it.',
      ),
    ]) {
      testWidgets('${reason.name}: the reason, the kept choice, no reset', (
        tester,
      ) async {
        await _open(tester, 'neon', unreadable: reason, fromCard: true);
        expect(find.text('The plugin cannot be read.'), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(
          find.textContaining('Your choice of Neon is kept'),
          findsOneWidget,
        );
        expect(byIconButton('Reset Neon to the plugin\'s'), findsNothing);
        expect(byIconButton('Remove plugin'), findsOneWidget);
      });
    }

    testWidgets('not the choice: it cannot be used yet', (tester) async {
      final h = await pumpSettings(
        tester,
        location: SettingsPaths.seekBar,
        size: _tall,
        reduceMotion: true,
        overrides: [
          FakeInstalledSeekStyles([
            sampleStyle('neon', unreadable: UnreadableReason.broken),
          ]).asOverride,
          seekSkinNever,
        ],
      );
      await tester.tap(find.text('Neon'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This style cannot be used until the plugin can be read again.',
        ),
        findsOneWidget,
      );
      expect(h.store.read('playback.seek_bar_style'), isNull);
    });
  });

  group('removing', () {
    testWidgets('🗑 closes the sheet and asks on the page', (tester) async {
      final ops = FakeInstallOps()
        ..preview = RemovePreview(
          installId: sampleId('neon'),
          name: 'Neon',
          author: 'hilody',
          version: 1,
          kind: PluginKind.seekbar,
        );
      await _open(
        tester,
        'neon',
        overrides: [installOpsProvider.overrideWithValue(ops)],
      );
      await tester.ensureVisible(byIconButton('Remove plugin'));
      await tester.tap(byIconButton('Remove plugin'));
      await tester.pumpAndSettle();
      expect(find.text('Customise · Neon'), findsNothing);
      expect(find.text('Remove Neon?'), findsOneWidget);
      // Cancel changes nothing.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(ops.removed, isEmpty);
    });
  });

  testWidgets('200 % text: the plugin sheet has no overflow', (tester) async {
    await _open(tester, 'neon', textScale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet closes itself when its plugin disappears', (
    tester,
  ) async {
    final fake = FakeInstalledSeekStyles([sampleStyle('neon')]);
    final h = await _open(tester, 'neon', fake: fake);
    expect(find.text('Customise · Neon'), findsOneWidget);
    // Reached through the container: the notifier the page built.
    (h.container.read(
      installedSeekStylesProvider.notifier,
    ) as FakeInstalledSeekStyles).emit(const []);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Neon'), findsNothing);
  });

  RemovePreview previewOf(String slug, String name) => RemovePreview(
    installId: sampleId(slug),
    name: name,
    author: 'hilody',
    version: 1,
    kind: PluginKind.seekbar,
  );

  testWidgets('🗑, confirm: the toast and the page are on Thanh tua', (
    tester,
  ) async {
    final ops = FakeInstallOps()..preview = previewOf('neon', 'Neon');
    final h = await _open(
      tester,
      'neon',
      overrides: [installOpsProvider.overrideWithValue(ops)],
    );
    // The flow reads the raw store: the stored choice names the plugin.
    await h.store.write('playback.seek_bar_style', _key('neon'));
    await tester.ensureVisible(byIconButton('Remove plugin'));
    await tester.tap(byIconButton('Remove plugin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(ops.removed, [sampleId('neon')]);
    expect(find.textContaining('Removed Neon'), findsOneWidget);
    expect(find.text('Customise · Neon'), findsNothing);
    expect(find.text('Seek bar'), findsWidgets);
    expect(h.store.read('playback.seek_bar_style'), 'bars');
  });

  testWidgets('🗑 from a sheet opened over the full list closes both', (
    tester,
  ) async {
    final ops = FakeInstallOps()..preview = previewOf('neon', 'Neon');
    await pumpSettings(
      tester,
      location: SettingsPaths.seekBar,
      size: const Size(400, 900),
      reduceMotion: true,
      scaffold: true,
      overrides: [
        FakeInstalledSeekStyles([
          for (final s in [
            ...sampleSlugs().where((s) => s != 'neon').take(6),
            'neon',
          ])
            sampleStyle(s),
        ]).asOverride,
        seekSkinNever,
        mainStyleIs('neon'),
        installOpsProvider.overrideWithValue(ops),
      ],
    );
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(find.text('All styles from plugins (7)'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('All styles from plugins (7)'));
    await tester.pumpAndSettle();
    expect(find.text('Styles from plugins (7)'), findsOneWidget);
    // The chosen card again opens its own sheet over the list.
    await tester.tap(find.text('Neon').last);
    await tester.pumpAndSettle();
    expect(find.text('Customise · Neon'), findsOneWidget);
    await tester.ensureVisible(byIconButton('Remove plugin'));
    await tester.tap(byIconButton('Remove plugin'));
    await tester.pumpAndSettle();
    expect(find.text('Styles from plugins (7)'), findsNothing);
    expect(find.text('Customise · Neon'), findsNothing);
    expect(find.text('Remove Neon?'), findsOneWidget);
  });
}
