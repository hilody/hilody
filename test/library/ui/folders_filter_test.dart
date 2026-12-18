import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/browse/list_prefs_providers.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import '../browse/support/library_fixture.dart';
import 'support/library_harness.dart';
import 'support/ui_harness.dart';

const _home = StorageVolume(root: '/home/u', kind: StorageVolumeKind.home);

/// `Music` with `compactFoldersProvider` off:
///   Album A/01.flac, Album A/02.flac
///   V-Pop/Singles/Deep/a.flac, V-Pop/Singles/Deep/b.flac
///   loose.flac
Future<(LibraryHarness, MusicFolder)> _single(
  WidgetTester tester, {
  double width = 390,
  List<Override> overrides = const [],
}) async {
  final h = await pumpLibrary(
    tester,
    initial: '/library/folders',
    width: width,
    height: width > 1000 ? 800 : 844,
    overrides: overrides,
  );
  await h.container.read(compactFoldersProvider.notifier).set(false);
  final folder = await h.addFolder(
    'Music',
    volume: _home,
    root: '/home/u/Music',
  );
  for (final locator in [
    'Album A/01.flac',
    'Album A/02.flac',
    'V-Pop/Singles/Deep/a.flac',
    'V-Pop/Singles/Deep/b.flac',
    'loose.flac',
  ]) {
    await addLibraryTrack(
      h.db,
      source: folder.sourceId,
      locator: locator,
      title: locator.split('/').last,
    );
  }
  await h.settle(tester);
  return (h, folder);
}

Future<void> _filter(
  WidgetTester tester,
  LibraryHarness h,
  String text, {
  bool settle = true,
}) async {
  if (find.byType(TextField).evaluate().isEmpty) {
    await tester.tap(byIconButton('Filter'));
    await tester.pump();
  }
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(milliseconds: 300));
  if (settle) await h.settle(tester, rounds: 4);
}

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

void main() {
  testWidgets('a level move clears the filter, field stays open', (
    tester,
  ) async {
    final (h, _) = await _single(tester);
    await _filter(tester, h, 'album');
    expect(find.text('Album A'), findsOneWidget);

    await tester.tap(find.text('Album A'));
    await h.settle(tester, rounds: 4);
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), '');
    expect(h.songTitles(tester), ['01.flac', '02.flac']);
    expect(
      find.text('No folders or songs in this folder match.'),
      findsNothing,
    );

    await _filter(tester, h, '01');
    expect(h.songTitles(tester), ['01.flac']);
    await tester.tap(find.byType(KFolderHeader));
    await h.settle(tester, rounds: 4);
    expect(find.byType(TextField), findsOneWidget);
    expect(_fieldText(tester), '');
    await unmountApp(tester);
  });
}
