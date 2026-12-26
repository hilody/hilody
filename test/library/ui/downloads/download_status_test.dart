import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/library/ui/downloads/download_status.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
