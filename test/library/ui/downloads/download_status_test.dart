import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/library/ui/downloads/download_status.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const mib = 1024 * 1024;

  test('megabytes with one decimal in the locale of the screen', () {
    final got = (4.4 * mib).round();
    final total = (10.4 * mib).round();
    expect(downloadedOf(got, total, 'vi'), '4,4 / 10,4 MB');
    expect(downloadedOf(got, total, 'en'), '4.4 / 10.4 MB');
  });

  test('whole kilobytes below a megabyte, never past the total', () {
    expect(downloadedOf(24 * 1024, 38 * 1024, 'en'), '24 / 38 KB');
    expect(downloadedOf(100, 38 * 1024, 'en'), '1 / 38 KB');
    expect(downloadedOf(0, 38 * 1024, 'en'), '0 / 38 KB');
    expect(downloadedOf(99 * 1024, 38 * 1024, 'en'), '38 / 38 KB');
    expect(downloadedOf(0, 18 * 1024 + 500, 'en'), '0 / 18 KB');
  });

  test('without a total only what arrived', () {
    expect(downloadedOf(24 * 1024, null, 'en'), '24 KB');
    expect(downloadedOf(2 * mib, null, 'en'), '2.0 MB');
  });

  testWidgets('a live region for stage changes, not for per cents', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Future<void> show(DownloadProgress p) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: DownloadStatusText(p)),
      ),
    );
    await show(const DownloadProgress.downloading(42, 100));
    expect(
      tester.getSemantics(find.textContaining('42 %')),
      isNot(isSemantics(isLiveRegion: true)),
    );
    await show(const DownloadProgress.installing());
    expect(
      tester.getSemantics(find.text('Installing…')),
      isSemantics(isLiveRegion: true),
    );
    semantics.dispose();
  });
}
