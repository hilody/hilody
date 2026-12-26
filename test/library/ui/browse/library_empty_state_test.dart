import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/domain/scan_status.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/library/ui/browse/library_empty_state.dart';
import 'package:hilody/src/library/ui/browse/scan_banner.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _localFolder = MusicFolder(
  sourceId: 1,
  sourceUid: 'local-1',
  root: '/storage/emulated/0/Music',
  volume: StorageVolume(
    root: '/storage/emulated/0',
    kind: StorageVolumeKind.internal,
  ),
  name: 'Music',
);

void main() {
  testWidgets('landscape with a dock: the button scrolls clear of it', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(873, 320);
    // The mobile shell reports the dock (and the system bar) as bottom padding.
    const dock = 150.0;
    tester.view.padding = const FakeViewPadding(bottom: dock);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(extendBody: true, body: LibraryEmptyState()),
        ),
      ),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final button = tester.getRect(find.byType(FilledButton));
    expect(button.bottom, lessThanOrEqualTo(320 - dock));
    final fill = tester.widget<Material>(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(Material),
      ),
    );
    final theme = Theme.of(tester.element(find.byType(FilledButton)));
    expect(fill.color, theme.colorScheme.primary);
  });

  testWidgets('empty Library button uses mockup Vietnamese wording', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('vi'),
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: LibraryEmptyState()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chọn thư mục nhạc'), findsOneWidget);
    expect(find.text('Thêm thư mục nhạc'), findsNothing);
  });

  testWidgets(
    'ScanBanner hides permission banner when there are no local music folders',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scanStatusProvider.overrideWith(
              (ref) => Stream.value(const ScanFailed('permission')),
            ),
            musicFoldersProvider.overrideWith(
              (ref) => Stream.value(const <MusicFolder>[]),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('vi'),
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ScanBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thiếu quyền đọc nhạc'), findsNothing);
    },
  );

  testWidgets(
    'ScanBanner shows permission banner when local music folders exist',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scanStatusProvider.overrideWith(
              (ref) => Stream.value(const ScanFailed('permission')),
            ),
            musicFoldersProvider.overrideWith(
              (ref) => Stream.value(const [_localFolder]),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('vi'),
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: ScanBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thiếu quyền đọc nhạc'), findsOneWidget);
    },
  );
}
