import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/data/lyrics_parse_jobs.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/ui/picker/picker_lyrics_text.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// Jobs sent off the UI isolate, finished by the test.
  late List<void Function()> jobs;

  Future<R> fake<R>(FutureOr<R> Function() job) {
    final done = Completer<R>();
    jobs.add(() => done.complete(job()));
    return done.future;
  }

  setUp(() => jobs = []);

  /// Ends job [i] and draws what came of it: the answer arrives in a
  /// microtask, which schedules the frame only after it ran.
  Future<void> finish(WidgetTester tester, int i) async {
    jobs[i]();
    await tester.idle();
    await tester.pump();
  }

  Future<void> show(WidgetTester tester, String plain, {IsolateRunner? run}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: PickerLyricsText(
              body: LyricsBody(plain: plain),
              compact: false,
              run: run ?? fake,
            ),
          ),
        ),
      );

  String long(String word) => '$word\n' * 4000;

  testWidgets('a short text is parsed at once', (tester) async {
    await show(tester, 'short');
    expect(jobs, isEmpty);
    expect(find.text('short'), findsOneWidget);
  });

  testWidgets('a long text is parsed off the UI isolate and a late result of '
      'another body is dropped', (tester) async {
    await show(tester, long('first'));
    expect(jobs, hasLength(1));
    expect(find.text('first'), findsNothing);
    await show(tester, long('second'));
    await finish(tester, 1);
    expect(find.text('second'), findsWidgets);
    await finish(tester, 0);
    expect(find.text('first'), findsNothing);
    expect(find.text('second'), findsWidgets);
  });

  testWidgets('a failed worker leaves the text to the UI isolate', (
    tester,
  ) async {
    Future<R> failing<R>(FutureOr<R> Function() job) =>
        Future.error(StateError('no worker'));
    await show(tester, long('first'), run: failing);
    await tester.idle();
    await tester.pump();
    expect(find.text('first'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
