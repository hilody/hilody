import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/plugins/data/install/update_downloads.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/state/store_filter.dart';
import 'package:hilody/src/plugins/state/store_ops.dart';
import 'package:hilody/src/plugins/state/store_view_models.dart';
import 'package:hilody/src/plugins/state/update_downloads_provider.dart';
import 'package:hilody/src/plugins/state/updates_provider.dart';
import 'package:hilody/src/screens/plugins/store/store_actions.dart';
import 'package:hilody/src/screens/plugins/store/store_rows.dart';
import 'package:hilody/src/screens/plugins/updates/update_failures.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';

StoreRowView _row(String id, String name, {bool needsReview = false}) =>
    StoreRowView(
      installId: id,
      name: name,
      author: 'hilody',
      kind: PluginKind.lyrics,
      state: StoreItemState.updateAvailable,
      needsReview: needsReview,
    );

class _Failures extends UpdateFailures {
  _Failures(this.lines);

  final Map<String, String> lines;

  @override
  Map<String, String> build() => lines;
}

class _Downloads extends UpdateDownloads {
  final cancelled = <String>[];

  @override
  void cancel(String id) => cancelled.add(id);
}

Future<void> _pumpRows(
  WidgetTester tester, {
  required List<Override> overrides,
  required List<String> tapped,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...overrides,
        pluginIconProvider.overrideWith((ref, id) async => null),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              for (final (id, name) in [('a', 'First'), ('b', 'Second')])
                UpdateRow(
                  row: _row(id, name),
                  actions: StoreActions(
                    onUpdate: (_, row) => tapped.add(row.installId),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('a downloading row shows the share and cancels its own id', (
    tester,
  ) async {
    final tapped = <String>[];
    final downloads = _Downloads();
    addTearDown(downloads.dispose);
    await _pumpRows(
      tester,
      tapped: tapped,
      overrides: [
        updatingIdsProvider.overrideWithValue({'a'}),
        updateDownloadsProvider.overrideWithValue(downloads),
        updateProgressProvider.overrideWith(
          (_) => Stream.value({
            'a': const DownloadProgress.downloading(512, 1024),
          }),
        ),
      ],
    );
    expect(find.textContaining('50'), findsOneWidget);
    await tester.tap(byIconButton('Cancel download of First'));
    await tester.tap(byIconButton('Update Second'));
    await tester.pump();
    expect(downloads.cancelled, ['a']);
    expect(tapped, ['b']);
  });

  testWidgets('a row that needs review keeps the eye over a kept error', (
    tester,
  ) async {
    final reviewed = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          updateFailuresProvider.overrideWith(() => _Failures({'a': 'broke'})),
          pluginIconProvider.overrideWith((ref, id) async => null),
        ],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: UpdateRow(
              row: _row('a', 'First', needsReview: true),
              actions: StoreActions(
                onReview: (_, row) => reviewed.add(row.installId),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byIcon(KIcons.refresh), findsNothing);
    await tester.tap(byIconButton('Review the update of First'));
    expect(reviewed, ['a']);
  });

  testWidgets('a retry shows its status in place of the old red line', (
    tester,
  ) async {
    final downloads = _Downloads();
    addTearDown(downloads.dispose);
    await _pumpRows(
      tester,
      tapped: [],
      overrides: [
        updatingIdsProvider.overrideWithValue({'a'}),
        updateDownloadsProvider.overrideWithValue(downloads),
        updateFailuresProvider.overrideWith(() => _Failures({'a': 'broke'})),
      ],
    );
    expect(find.text('broke'), findsNothing);
    expect(find.text('Installing…'), findsOneWidget);
  });

  testWidgets('a running row is as tall as an idle one', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.reset);
    await _pumpRows(
      tester,
      tapped: [],
      overrides: [
        updatingIdsProvider.overrideWithValue({'a'}),
      ],
    );
    final rows = find.byType(UpdateRow);
    expect(find.text('Installing…'), findsOneWidget);
    expect(tester.getSize(rows.at(0)), tester.getSize(rows.at(1)));
  });

  testWidgets('a row only marked as updating cannot be cancelled', (
    tester,
  ) async {
    final downloads = _Downloads();
    addTearDown(downloads.dispose);
    await _pumpRows(
      tester,
      tapped: [],
      overrides: [
        updatingIdsProvider.overrideWithValue({'a'}),
        updateDownloadsProvider.overrideWithValue(downloads),
      ],
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(KIcons.close), findsNothing);
    await tester.tap(
      find.bySemanticsLabel('Installing First'),
      warnIfMissed: false,
    );
    expect(downloads.cancelled, isEmpty);
  });
}
