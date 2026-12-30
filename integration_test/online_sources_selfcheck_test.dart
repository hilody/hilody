import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/ui/online_page.dart';
import 'package:hilody/src/online/ui/sheet/sources_sheet_header.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/online/ui/online_ui_support.dart';
import '../test/screens/plugins/support/page_fixtures.dart';
import '../test/support/cloud_kinds.dart';
import '../test/support/icon_button_finders.dart';
import '../test/support/memory_settings_store.dart';
import 'support/online_search_shots.dart';

/// Self-check of the Trực tuyến tab and its sources sheet: the real
/// `OnlinePage` under the online routes, with fake plugins and a fake
/// license. It checks the behaviour (no source, Free, Pro, lapsed Pro, cloud
/// chip, filter, keys, Back) and takes screenshots for comparing with
/// `mockups/mobile|desktop/10-online.html` and `00-online-parts.html`.
///
/// Environment (or `--dart-define=NAME=value`):
/// - `SHOT_DIR`: folder that gets
///   `{mobile,desktop}/STATE-PCT-MODE.png` (PCT 100 or 200, MODE light or dark). Without it every
///   PNG is printed as `KSHOT` lines.
///
/// Run through the device runner: `it-prepare.sh REF linux
/// online_sources_selfcheck_test.dart`, then `it-run.sh ARTIFACT_DIR`.

class _Src {
  const _Src(this.id, this.name);

  final String id;
  final String name;
}

const _audius = _Src(sourceId, 'Audius');
const _youtube = _Src('id-youtube', 'YouTube');
const _soundcloud = _Src('id-soundcloud', 'SoundCloud');
const _bandcamp = _Src('id-bandcamp', 'Bandcamp');
const _zing = _Src('id-zingmp3', 'ZingMP3');
const _radio = _Src('id-radio', 'Radio Browser');

const _four = [_audius, _youtube, _soundcloud, _bandcamp];
const _six = [..._four, _zing, _radio];

PluginRow _row(_Src s) =>
    pageRow(name: s.name, kind: 'streaming').copyWith(installId: s.id);

const _slotKey = 'plugins.streamingSlot';

/// The online tab (`OnlinePage`) over [sources]; [settings] is shared by
/// several scopes to check that a choice survives a restart.
Future<OnlineHarness> _pump(
  WidgetTester tester, {
  required List<_Src> sources,
  bool unlocked = false,
  _Src? current,
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  MemorySettingsStore? settings,
}) async {
  final h = await pumpOnline(
    tester,
    location: '/online',
    width: width,
    textScale: textScale,
    brightness: brightness,
    extraRoutes: pluginPageRoutes(),
    rootBody: (_) => const OnlinePage(),
    installed: Stream.value([for (final s in sources) _row(s)]),
    unlocked: unlocked,
    store: {
      if (current != null) _slotKey: [current.id],
    },
    settings: settings,
    overrides: [
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      for (final s in sources)
        if (s.id != sourceId)
          onlineCapabilitiesProvider(s.id)
              .overrideWith((ref) => ref.watch(testCapabilities)),
    ],
  );
  return h;
}

/// Drops the widget tree of [h] before a test pumps another one: a scope left
/// alive keeps its timers pending when the test ends.
Future<void> _drop(WidgetTester tester, OnlineHarness h) async {
  // The container is disposed by the teardown `pumpOnline` registered.
  await tester.pumpWidget(const SizedBox.shrink());
}

Future<void> _fit(WidgetTester tester, ShotShell shell) =>
    fitWindow(tester, shell);

/// The sources button: the current source's avatar, or the puzzle piece with
/// no source. Both are named "Plugin: ...".
Finder get _sourcesButton => find
    .byWidgetPredicate(
      (w) => w is KIconButton && w.tooltip.startsWith('Plugin'),
    )
    .first;

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(_sourcesButton);
  await tester.pumpAndSettle();
  expect(find.byType(SourcesSheetHeader), findsOneWidget);
}

/// The sheet row titled [name].
SelectionRow _sheetRow(String name) =>
    find
            .byWidgetPredicate((w) => w is SelectionRow && _titleOf(w) == name)
            .evaluate()
            .single
            .widget
        as SelectionRow;

String? _titleOf(SelectionRow row) {
  final title = row.title;
  return title is Text ? title.data : null;
}

String? _focusedRow() {
  final row = FocusManager.instance.primaryFocus?.context
      ?.findAncestorWidgetOfExactType<SelectionRow>();
  final title = row?.title;
  return title is Text ? title.data : null;
}

bool _sourcesButtonFocused(WidgetTester tester) =>
    tester.widget<KIconButton>(_sourcesButton).focusNode!.hasFocus;

String? _slot(OnlineHarness h) =>
    h.container.read(streamingSlotPreferenceProvider).firstOrNull;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      testWidgets('screenshots, ${shell.name} ${modeName(b)}', (tester) async {
        await _shots(tester, shell, b);
      });
    }
  }

  testWidgets('no source: the page, and the sheet empty state', (tester) async {
    await _pump(tester, sources: const []);
    expect(find.text('Chưa có nguồn trực tuyến nào.'), findsOneWidget);
    expect(iconButton(KIcons.search), findsNothing);
    await _openSheet(tester);
    expect(find.text('Chưa có nguồn nhạc nào.'), findsOneWidget);
  });

  testWidgets('Free with one source: in use, no pin', (tester) async {
    await _pump(tester, sources: [_audius], current: _audius);
    await _openSheet(tester);
    expect(find.text('Đang dùng'), findsOneWidget);
    expect(byIconButton('Ghim lên đầu'), findsNothing);
  });

  testWidgets('Pro with four sources: pin, switch, kept after a restart', (
    tester,
  ) async {
    final settings = MemorySettingsStore();
    var h = await _pump(
      tester,
      sources: _four,
      unlocked: true,
      current: _audius,
      settings: settings,
    );
    await _openSheet(tester);
    expect(byIconButton('Ghim lên đầu'), findsWidgets);
    await tester.tap(byIconButton('Ghim lên đầu').first);
    await tester.pumpAndSettle();
    expect(byIconButton('Bỏ ghim'), findsOneWidget);

    await tester.tap(find.text('YouTube'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(_slot(h), _youtube.id);

    await _drop(tester, h);
    // A new scope over the same settings: the source is still YouTube.
    h = await _pump(tester, sources: _four, unlocked: true, settings: settings);
    expect(_slot(h), _youtube.id);
    expect(_sourcesButton, findsOneWidget);
    expect(find.text('YouTube'), findsWidgets);
  });

  testWidgets('lapsed Pro: locked rows, a locked tap toasts in the sheet', (
    tester,
  ) async {
    final h = await _pump(tester, sources: _four, current: _youtube);
    await _openSheet(tester);
    for (final locked in [_soundcloud, _bandcamp]) {
      expect(_sheetRow(locked.name).proLabel, isNotNull, reason: locked.name);
    }
    expect(_sheetRow(_youtube.name).proLabel, isNull);
    expect(byIconButton('Ghim lên đầu'), findsNothing);
    await tester.tap(find.text('SoundCloud'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final snack = find.byType(SnackBar);
    expect(snack, findsOneWidget);
    // The toast is drawn by a Scaffold that also holds the sheet's header:
    // the sheet's own messenger, not the page's.
    final sheetScaffold = find.ancestor(
      of: find.byType(SourcesSheetHeader),
      matching: find.byType(Scaffold),
    );
    expect(
      find.descendant(of: sheetScaffold.first, matching: snack),
      findsOneWidget,
    );
    expect(find.byType(SourcesSheetHeader), findsOneWidget);
    expect(_slot(h), _youtube.id);
  });

  testWidgets('the row settings button closes the sheet and opens the plugin', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      sources: _four,
      unlocked: true,
      current: _audius,
    );
    await _openSheet(tester);
    // The source in use: the phone layout has ⚙ on no other ready row.
    await tester.tap(byIconButton('Cài đặt Audius'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(
      h.locationWithQuery,
      '/settings/plugins/p/${_audius.id}?section=config',
    );
  });

  testWidgets('the store button closes the sheet and opens the store', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      sources: _four,
      unlocked: true,
      current: _audius,
    );
    await _openSheet(tester);
    await tester.tap(byIconButton('Mở kho plugin'));
    await tester.pumpAndSettle();
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(h.location, '/settings/plugins');
  });

  testWidgets('the Đám mây chip lists the announced services', (tester) async {
    await _pump(tester, sources: _four, unlocked: true, current: _audius);
    await _openSheet(tester);
    await tester.tap(find.text('Đám mây'));
    await tester.pumpAndSettle();
    expect(find.text('Subsonic / Navidrome'), findsOneWidget);
    expect(find.text('OneDrive'), findsOneWidget);
  });

  testWidgets('six sources show the filter', (tester) async {
    await _pump(tester, sources: _six, unlocked: true, current: _audius);
    await _openSheet(tester);
    expect(find.byType(KFilterField), findsOneWidget);
    expect(find.text('YouTube'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byType(KFilterField),
        matching: find.byType(EditableText),
      ),
      'sound',
    );
    await tester.pumpAndSettle();
    expect(find.text('SoundCloud'), findsOneWidget);
    expect(find.text('YouTube'), findsNothing);
  });

  testWidgets('desktop keys: arrows, Enter, Esc, focus returns', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      sources: _four,
      unlocked: true,
      current: _audius,
      width: 1280,
    );
    await _fit(tester, desktopShell);
    await _openSheet(tester);
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedRow(), 'Audius');
    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedRow(), 'YouTube');
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedRow(), 'Audius');
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(_slot(h), _youtube.id);
    expect(_sourcesButtonFocused(tester), isTrue);

    await _openSheet(tester);
    await key(tester, LogicalKeyboardKey.escape);
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(_sourcesButtonFocused(tester), isTrue);
  });

  testWidgets('mobile: Back closes the sheet first', (tester) async {
    final h = await _pump(
      tester,
      sources: _four,
      unlocked: true,
      current: _audius,
    );
    await _openSheet(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SourcesSheetHeader), findsNothing);
    expect(h.location, '/online');
    expect(_sourcesButton, findsOneWidget);
  });
}

/// Every state the mockups draw, at 100 % and 200 % text.
Future<void> _shots(WidgetTester tester, ShotShell shell, Brightness b) async {
  for (final scale in const [1.0, 2.0]) {
    final pct = '${(scale * 100).round()}';
    Future<void> snap(String state) =>
        saveShot(tester, shell, b, '$state-$pct');
    OnlineHarness? last;
    Future<void> open({
      required List<_Src> sources,
      bool unlocked = false,
      _Src? current,
    }) async {
      if (last != null) await _drop(tester, last!);
      last = await _pump(
        tester,
        sources: sources,
        unlocked: unlocked,
        current: current,
        width: shell.size.width,
        textScale: scale,
        brightness: b,
      );
      await _fit(tester, shell);
    }

    await open(sources: const []);
    await snap('no-source-page');
    await _openSheet(tester);
    await snap('sheet-empty');

    await open(sources: _four, unlocked: true, current: _audius);
    await snap('root');
    await _openSheet(tester);
    await snap('sheet-pro');
    await tester.tap(find.text('Đám mây'));
    await tester.pumpAndSettle();
    await snap('sheet-cloud');

    await open(sources: [_audius], current: _audius);
    await _openSheet(tester);
    await snap('sheet-free');

    await open(sources: _four, current: _youtube);
    await _openSheet(tester);
    await snap('sheet-lapsed');
    await tester.tap(find.text('SoundCloud'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await snap('sheet-lapsed-toast');
    await tester.pump(const Duration(seconds: 10));

    await open(sources: _six, unlocked: true, current: _audius);
    await _openSheet(tester);
    await snap('sheet-filter');
    await _drop(tester, last!);
    last = null;
  }
}
