import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/info/unreadable_file.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/scan/display_volumes_provider.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/state/unreadable_files_provider.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_scan_commands.dart';
import 'support/settings_host.dart';

class _State {
  final files = StreamController<List<UnreadableFile>>.broadcast();
  final status = StreamController<ScanStatus>.broadcast();
  final scans = FakeScanCommands();
  ScanProblems problems = noScanProblems;
}

List<UnreadableFile> _broken(int count) => [
  for (var i = 0; i < count; i++)
    (path: '/music/album/$i.mp3', reason: UnreadableReason.broken),
];

Future<SettingsHarness> _open(
  WidgetTester tester,
  _State state,
  List<UnreadableFile> files, {
  Size size = const Size(400, 6000),
  double scale = 1,
  Locale locale = const Locale('en'),
}) async {
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.unreadable,
    size: size,
    textScale: scale,
    locale: locale,
    overrides: [
      unreadableFilesProvider.overrideWith((ref) => state.files.stream),
      scanStatusProvider.overrideWith((ref) => state.status.stream),
      scanProblemsProvider.overrideWith((ref) => state.problems),
      libraryScanCommandsProvider.overrideWithValue(state.scans),
      displayVolumesProvider.overrideWith(
        (ref) => Completer<StorageVolumes>().future,
      ),
    ],
  );
  state.files.add(files);
  await tester.pumpAndSettle();
  return h;
}

void main() {
  testWidgets('no file: says so and offers nothing', (tester) async {
    await _open(tester, _State(), const []);
    expect(find.text('Every music file could be read.'), findsOneWidget);
    expect(find.text('Scan again'), findsNothing);
  });

  testWidgets('a failed scan claims nothing and offers another', (
    tester,
  ) async {
    final state = _State();
    await _open(tester, state, const []);
    state.status.add(const ScanFailed('io'));
    await tester.pumpAndSettle();
    expect(find.text('Every music file could be read.'), findsNothing);
    expect(find.text('Scan again'), findsOneWidget);
  });

  testWidgets('a running scan claims nothing about an empty list', (
    tester,
  ) async {
    final state = _State();
    await _open(tester, state, const []);
    state.status.add(
      const ScanRunning(phase: ScanPhase.tags, done: 0, total: 2),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Scanning again'), findsOneWidget);
    expect(find.text('Every music file could be read.'), findsNothing);
  });

  testWidgets('one file shows its name and folder', (tester) async {
    await _open(tester, _State(), _broken(1));
    expect(find.text('Damaged or not fully copied · 1'), findsOneWidget);
    expect(find.text('0.mp3'), findsOneWidget);
    expect(find.text('/music/album'), findsOneWidget);
    expect(find.textContaining('This file is still'), findsOneWidget);
  });

  testWidgets('twelve files are all listed, by reason', (tester) async {
    await _open(tester, _State(), [
      ..._broken(10),
      (path: '/music/c.mp3', reason: UnreadableReason.cover),
      (path: '/music/t.mp3', reason: UnreadableReason.transient),
    ]);
    expect(find.text('Damaged or not fully copied · 10'), findsOneWidget);
    expect(find.text('Cover could not be read · 1'), findsOneWidget);
    expect(find.text('Passing errors in the last scan · 1'), findsOneWidget);
    expect(find.text('9.mp3'), findsOneWidget);
    expect(find.textContaining('Show'), findsNothing);
  });

  testWidgets('a thousand files show fifty more at a time', (tester) async {
    await _open(tester, _State(), _broken(1000));
    expect(find.text('49.mp3'), findsOneWidget);
    expect(find.text('50.mp3'), findsNothing);
    await tester.tap(find.text('Show more (950 left)'));
    await tester.pumpAndSettle();
    expect(find.text('50.mp3'), findsOneWidget);
  });

  testWidgets('folders and skipped files of the last scan have groups', (
    tester,
  ) async {
    final state = _State()..problems = (unreachable: ['/mnt/card'], skipped: 3);
    await _open(tester, state, const []);
    expect(find.text('Folders that cannot be opened · 1'), findsOneWidget);
    expect(find.text('card'), findsOneWidget);
    expect(find.text('/mnt/card'), findsOneWidget);
    expect(find.text('Passing errors in the last scan · 3'), findsOneWidget);
    expect(find.textContaining('3 more files'), findsOneWidget);
  });

  testWidgets('scanning again updates the list', (tester) async {
    final state = _State();
    await _open(tester, state, _broken(2));
    await tester.tap(find.text('Scan again'));
    expect(state.scans.retries, 1);
    state.status.add(
      const ScanRunning(phase: ScanPhase.tags, done: 0, total: 2),
    );
    // The bar of a running scan never stops.
    await tester.pump();
    await tester.pump();
    expect(find.text('Scanning again'), findsOneWidget);
    expect(find.text('Scan again'), findsNothing);
    state.status.add(const ScanIdle());
    state.files.add(_broken(1));
    await tester.pumpAndSettle();
    expect(find.text('Damaged or not fully copied · 1'), findsOneWidget);
    expect(find.text('1.mp3'), findsNothing);
  });

  for (final locale in ['en', 'vi']) {
    testWidgets('a very long name fits at 200 % text in $locale', (
      tester,
    ) async {
      final state = _State()
        ..problems = (unreachable: ['/mnt/${'folder ' * 20}'], skipped: 2);
      await _open(
        tester,
        state,
        [
          (
            path: '/music/${'a very long name ' * 12}.mp3',
            reason: UnreadableReason.broken,
          ),
        ],
        size: const Size(360, 6000),
        scale: 2,
        locale: Locale(locale),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
