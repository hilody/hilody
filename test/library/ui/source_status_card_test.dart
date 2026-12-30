import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/ui/source_status_card.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

SourceStatus _source(
  int i, {
  String? name,
  VoidCallback? onRetry,
  bool retrying = false,
  DateTime? retryAt,
}) => SourceStatus(
  key: i,
  mark: const SizedBox.square(dimension: 32),
  name: name ?? 'S$i',
  line: 'Không trả lời',
  failed: true,
  lineIsError: true,
  onRetry: onRetry,
  retrying: retrying,
  retryAt: retryAt,
);

Future<void> _pump(
  WidgetTester tester,
  SourceStatusCard Function(Color color) card, {
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      locale: const Locale('vi'),
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(child: card(const Color(0xFFEEEEEE))),
      ),
    ),
  );
}

void main() {
  testWidgets('three lines, then the rest behind one line that keeps focus', (
    tester,
  ) async {
    await _pump(
      tester,
      (color) => SourceStatusCard(
        color: color,
        lines: [for (var i = 1; i <= 5; i++) _source(i)],
      ),
    );
    expect(find.text('S3'), findsOneWidget);
    expect(find.text('S4'), findsNothing);
    await tester.tap(find.text('Xem thêm 2 nguồn'));
    await tester.pumpAndSettle();
    expect(find.text('S5'), findsOneWidget);
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.debugLabel, 'first revealed search place');
    final focused = focus.context!;
    expect(
      find.descendant(
        of: find.byElementPredicate((e) => e == focused),
        matching: find.text('S4'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('every waiting source is shown', (tester) async {
    await _pump(
      tester,
      (color) => SourceStatusCard(
        color: color,
        waiting: [for (var i = 1; i <= 5; i++) _source(i)],
      ),
    );
    expect(find.text('S5'), findsOneWidget);
    expect(find.textContaining('Xem thêm'), findsNothing);
  });

  testWidgets('the retry button comes when its time does', (tester) async {
    var now = DateTime(2030);
    final due = now.add(const Duration(seconds: 30));
    await _pump(
      tester,
      (color) => SourceStatusCard(
        color: color,
        now: () => now,
        lines: [_source(1, onRetry: () {}, retryAt: due)],
      ),
    );
    expect(find.byType(KIconButton), findsNothing);
    now = due;
    await tester.pump(const Duration(seconds: 30));
    expect(find.byType(KIconButton), findsOneWidget);
  });

  testWidgets('a card that leaves takes its timer with it', (tester) async {
    final now = DateTime(2030);
    await _pump(
      tester,
      (color) => SourceStatusCard(
        color: color,
        now: () => now,
        lines: [
          _source(
            1,
            onRetry: () {},
            retryAt: now.add(const Duration(seconds: 30)),
          ),
        ],
      ),
    );
    // The test itself fails when a timer outlives the tree.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a retry time given to a shown card is waited for too', (
    tester,
  ) async {
    var now = DateTime(2030);
    final due = now.add(const Duration(seconds: 30));
    SourceStatusCard card(Color color, {DateTime? retryAt}) => SourceStatusCard(
      color: color,
      now: () => now,
      lines: [_source(1, onRetry: () {}, retryAt: retryAt)],
    );
    await _pump(tester, (color) => card(color));
    expect(find.byType(KIconButton), findsOneWidget);
    await _pump(tester, (color) => card(color, retryAt: due));
    expect(find.byType(KIconButton), findsNothing);
    now = due;
    await tester.pump(const Duration(seconds: 30));
    expect(find.byType(KIconButton), findsOneWidget);
  });

  testWidgets('a source asked again spins and is not asked twice', (
    tester,
  ) async {
    var asked = 0;
    SourceStatusCard card(Color color, {required bool retrying}) =>
        SourceStatusCard(
          color: color,
          lines: [_source(1, onRetry: () => asked++, retrying: retrying)],
        );
    await _pump(tester, (color) => card(color, retrying: false));
    await tester.tap(find.byType(KIconButton));
    expect(asked, 1);
    expect(find.byType(KSpinner), findsNothing);
    await _pump(tester, (color) => card(color, retrying: true));
    await tester.pump();
    expect(find.byType(KSpinner), findsOneWidget);
    await tester.tap(find.byType(KIconButton));
    expect(asked, 1);
    expect(
      card(Colors.white, retrying: true).content,
      isNot(card(Colors.white, retrying: false).content),
    );
  });

  testWidgets('200 % text on a narrow phone fits', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(
      tester,
      (color) => SourceStatusCard(
        color: color,
        lines: [
          for (var i = 1; i <= 5; i++)
            _source(
              i,
              name: 'A source with a very long name indeed $i',
              onRetry: () {},
            ),
        ],
      ),
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
