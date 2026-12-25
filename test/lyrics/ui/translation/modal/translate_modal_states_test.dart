import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_page_parts.dart';
import 'package:hilody/src/lyrics/state/reading/open_lyrics.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_credit_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/lyrics_spinner.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_service_row.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_retranslate.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_modal_host.dart';

const _map = {'Line 1': 'Dòng 1', 'Line 0': 'Dòng 0', 'Line 2': 'Dòng 2'};

TranslationView _ready({String? source = 'en', bool differ = false}) =>
    TranslationView(
      status: const TranslationStatus.ready(),
      map: _map,
      sourceLang: source,
      installId: 'google',
      settingsDiffer: differ,
    );

/// The ↻ of the service row.
final _again = find.descendant(
  of: find.byType(TranslateServiceRow),
  matching: find.byWidgetPredicate(
    (w) => w is KIconButton && w.tooltip == 'Translate again',
  ),
);

const _credit = TranslationCredit(plugin: 'Google Translate', target: 'vi');

void main() {
  for (final (shell, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', const Size(1400, 900)),
  ]) {
    group(shell, () {
      testWidgets('ready: preview with the translation, credit, service row', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready(source: 'ja'));
        host.setCredit(_credit);
        await host.open(tester, size: size);
        expect(find.text('Translate lyrics'), findsOneWidget);
        expect(find.text('Preview'), findsOneWidget);
        // The modal counts as open lyrics.
        expect(host.container.read(openLyricsProvider), {trackOne});
        // The sung line (index 1) with its translation under it.
        expect(find.text('Line 1'), findsOneWidget);
        expect(find.text('Dòng 1'), findsOneWidget);
        // Lyrics only in the preview; ↻ sits on the service row.
        expect(find.textContaining('Translated by'), findsNothing);
        expect(_again, findsOneWidget);
        expect(find.text('Japanese · detected'), findsOneWidget);
        expect(find.text('Google Translate'), findsOneWidget);
        expect(find.text('Default for every song'), findsOneWidget);
        // A plain service has no tuning; nothing is wrong, so no bar.
        expect(find.text('AI tuning'), findsNothing);
        expect(
          find.text('Settings differ from the translation shown'),
          findsNothing,
        );
        // The lyrics are Latin, whatever the plugin saw: no transliteration.
        expect(find.text('Transliteration'), findsNothing);
      });

      testWidgets('not Japanese, Chinese or Korean: no transliteration', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready());
        await host.open(tester, size: size);
        expect(find.text('Transliteration'), findsNothing);
        expect(find.text('English · detected'), findsOneWidget);
      });

      testWidgets('off: preview and the language row only', (tester) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        expect(find.text('Auto-detect'), findsOneWidget);
        expect(find.text('Line 1'), findsOneWidget);
        expect(find.text('Below line'), findsNothing);
        expect(find.text('Google Translate'), findsNothing);
        expect(find.text('Default for every song'), findsNothing);
      });

      testWidgets('AI service: tag, tuning row, credit with model and style', (
        tester,
      ) async {
        final host = TranslateHost(tune: tuneOf());
        host.setServices(
          const TranslateServices(all: [google, gemini], current: gemini),
        );
        await host.turnOn();
        host.setView(_ready().copyOf(installId: 'gemini'));
        host.setCredit(
          const TranslationCredit(
            plugin: 'Gemini Translate',
            target: 'vi',
            model: 'Model 0',
            style: 'Natural',
          ),
        );
        await host.open(tester, size: size);
        expect(find.text('AI'), findsOneWidget);
        expect(find.text('AI tuning'), findsOneWidget);
        expect(find.text('Model 0 · Natural'), findsOneWidget);
        expect(find.textContaining('Translated by'), findsNothing);
        expect(_again, findsOneWidget);
      });

      testWidgets('another plugin’s copy: only the bar offers a redo', (
        tester,
      ) async {
        final host = TranslateHost();
        host.setServices(
          const TranslateServices(all: [google, gemini], current: gemini),
        );
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.other('google'),
            map: _map,
            installId: 'google',
          ),
        );
        host.setCredit(
          const TranslationCredit(
            plugin: 'Google Translate',
            target: 'vi',
            other: true,
          ),
        );
        await host.open(tester, size: size);
        expect(
          find.text('Existing translation from Google Translate'),
          findsOneWidget,
        );
        expect(_again, findsNothing);
        expect(
          find.text('Translate again with Gemini Translate'),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(KModalButton, 'Translate again'));
        await host.settle(tester);
        expect(host.calls, ['retranslate']);
        // Nothing started a run: the wait for it ends by itself.
        await tester.pump(retranslateStartWait);
        // The modal stays open; the old translation stays.
        expect(find.text('Translate lyrics'), findsOneWidget);
      });

      testWidgets('settings differ: the bar names what changed', (
        tester,
      ) async {
        final host = TranslateHost(tune: tuneOf(modelValue: 'm1'));
        host.setServices(
          const TranslateServices(all: [google, gemini], current: gemini),
        );
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.ready(),
            map: _map,
            installId: 'gemini',
            settingsDiffer: true,
            settingsJson: '{"pluginVersion":1,"model":"m0","style":"natural","instructionHash":null}',
          ),
        );
        await host.open(tester, size: size);
        expect(
          find.text('Settings differ from the translation shown'),
          findsOneWidget,
        );
        expect(find.text('Model 0 → Model 1'), findsOneWidget);
      });

      testWidgets('no service chosen: red row, line with [Choose]', (
        tester,
      ) async {
        final host = TranslateHost(
          services: const TranslateServices(all: [google, gemini]),
        );
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(TranslationFailure.noService()),
          ),
        );
        await host.open(tester, size: size);
        expect(find.text('No service chosen'), findsOneWidget);
        expect(find.text('No translation service chosen'), findsOneWidget);
        expect(
          find.text('The lyrics are sent only after you choose'),
          findsOneWidget,
        );
        // No bar: nothing can be translated again.
        expect(find.text('Translate again'), findsNothing);
        await tester.tap(find.widgetWithText(KModalButton, 'Choose'));
        await tester.pumpAndSettle();
        expect(find.text('Translation service'), findsOneWidget);
      });

      testWidgets('the chosen plugin was removed', (tester) async {
        final host = TranslateHost(
          services: const TranslateServices(all: [google], gone: true),
        );
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(TranslationFailure.noService()),
          ),
        );
        await host.open(tester, size: size);
        expect(
          find.text('The default service was removed, choose another'),
          findsOneWidget,
        );
        expect(
          find.text('The translation service was removed'),
          findsOneWidget,
        );
        expect(
          find.text('Choose another service to keep translating'),
          findsOneWidget,
        );
      });

      testWidgets('no translate plugin: the card leads to the store', (
        tester,
      ) async {
        final host = TranslateHost(services: const TranslateServices(all: []));
        await host.turnOn();
        await host.open(tester, size: size);
        expect(find.text('No translation plugin yet'), findsOneWidget);
        expect(find.text('Default for every song'), findsNothing);
        await tester.ensureVisible(find.text('Open plugin store'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open plugin store'));
        await tester.pumpAndSettle();
        expect(host.location, '/settings/plugins?kind=translate');
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('same language: the line says so', (tester) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.same('vi'),
            sourceLang: 'vi',
            installId: 'google',
          ),
        );
        await host.open(tester, size: size);
        expect(
          find.text(
            'The lyrics already are in Vietnamese (per Google Translate)',
          ),
          findsOneWidget,
        );
        expect(find.text('Vietnamese · detected'), findsOneWidget);
      });

      testWidgets('running: counts, and Cancel only for a forced run', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.loading(1, 3),
            linesDone: 12,
            linesTotal: 24,
          ),
        );
        await host.open(tester, size: size);
        expect(find.text('Translating… 12/24 lines'), findsOneWidget);
        expect(find.text('Cancel'), findsNothing);
        host.setView(
          _ready().copyOf(
            status: const TranslationStatus.loading(1, 3, background: true),
            linesDone: 12,
            linesTotal: 24,
          ),
        );
        await tester.pump();
        expect(find.text('Translating again… 12/24 lines'), findsOneWidget);
        // A spinner where ↻ was; the status line carries the words.
        expect(
          find.descendant(
            of: find.byType(TranslateServiceRow),
            matching: find.byType(LyricsSpinner),
          ),
          findsOneWidget,
        );
        expect(_again, findsNothing);
        await tester.tap(find.widgetWithText(KModalButton, 'Cancel'));
        await tester.pump();
        expect(host.calls, ['cancel']);
      });

      testWidgets('↻ on the service row runs, the rest of the row opens', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready());
        host.setCredit(_credit);
        await host.open(tester, size: size);
        expect(tester.getSize(_again), const Size.square(40));
        expect(
          tester.getSemantics(_again),
          isSemantics(label: 'Translate again', isButton: true),
        );
        await tester.tap(_again);
        await host.settle(tester);
        expect(host.calls, ['retranslate']);
        expect(find.text('Translation service'), findsNothing);
        await tester.pump(retranslateStartWait);
        await tester.tap(find.text('Default for every song'));
        await host.settle(tester);
        expect(find.text('Translation service'), findsOneWidget);
      });

      testWidgets('half done: counts, the reason and [Try again]', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(TranslationFailure.network()),
            map: {'Line 0': 'Dòng 0'},
            installId: 'google',
            linesDone: 6,
            linesTotal: 16,
          ),
        );
        host.setCredit(
          const TranslationCredit(
            plugin: 'Google Translate',
            target: 'vi',
            linesDone: 6,
            linesTotal: 16,
          ),
        );
        await host.open(tester, size: size);
        expect(find.text('Only 6/16 lines translated'), findsOneWidget);
        expect(
          find.text('The rest failed: cannot reach Google Translate'),
          findsOneWidget,
        );
        expect(_again, findsNothing);
        await tester.tap(find.widgetWithText(KModalButton, 'Try again'));
        expect(host.calls, ['retry']);
      });

      for (final (name, failure, title, line, buttons) in [
        (
          'paused',
          TranslationFailure.rateLimited(DateTime(2026, 11, 24, 21, 5)),
          'Google Translate is paused',
          'The server reports too many requests (429) · Hilody translates again after 21:05',
          <String>[],
        ),
        (
          'network',
          const TranslationFailure.network(),
          'Cannot reach Google Translate',
          'Network error or timeout',
          ['Try again'],
        ),
        (
          'server',
          const TranslationFailure.server(),
          'Google Translate has an error',
          'The service\'s server returned an error',
          ['Try again'],
        ),
        (
          'quota',
          const TranslationFailure.quota(),
          'Google Translate is out of quota',
          'This API key has no translations left · wait for the next period or change service',
          ['Change service'],
        ),
        (
          'bad key',
          const TranslationFailure.badKey(),
          'Google Translate reports an error',
          'The API key is invalid or expired',
          ['Set up', 'Try again'],
        ),
        (
          'needs config',
          const TranslationFailure.needsConfig(['API key', 'Region']),
          'Google Translate needs to be set up',
          'Missing: API key, Region',
          ['Set up'],
        ),
        (
          'invalid',
          const TranslationFailure.invalidResponse(),
          'The translation has the wrong number of lines',
          'Google Translate returned a different number of lines than the lyrics',
          ['Try again', 'Change service'],
        ),
        (
          'too long',
          const TranslationFailure.tooLong(),
          'The lyrics are too long to translate',
          'The lyrics exceed what Google Translate translates in one run',
          ['Change service'],
        ),
        (
          'unsupported',
          const TranslationFailure.unsupportedLanguage('mi'),
          'Google Translate does not translate into Māori',
          'Choose another language or change service',
          ['Change service'],
        ),
      ]) {
        testWidgets('failure: $name', (tester) async {
          final host = TranslateHost();
          await host.turnOn();
          host.setView(
            TranslationView(status: TranslationStatus.failed(failure)),
          );
          await host.open(tester, size: size);
          expect(find.text(title), findsOneWidget);
          expect(find.text(line), findsOneWidget);
          for (final label in buttons) {
            expect(find.widgetWithText(KModalButton, label), findsOneWidget);
          }
          expect(find.byType(KModalButton), findsNWidgets(buttons.length));
        });
      }

      testWidgets('long names at 200 % text do not overflow', (tester) async {
        const long = TranslateService(
          installId: 'long',
          name: 'Dịch vụ dịch thuật trí tuệ nhân tạo có tên rất dài để thử cắt chữ',
          ai: true,
        );
        final host = TranslateHost(
          services: const TranslateServices(all: [long], current: long),
          tune: tuneOf(),
        );
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(TranslationFailure.badKey()),
          ),
        );
        await host.open(tester, size: size, textScale: 2);
        expect(tester.takeException(), isNull);
        expect(find.text('Set up'), findsOneWidget);
      });
    });
  }

  testWidgets('desktop keeps the dialog at 440 dp', (tester) async {
    final host = TranslateHost();
    await host.turnOn();
    await host.open(tester, size: const Size(1400, 900));
    expect(
      tester
          .getSize(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          )
          .width,
      KLayout.dialog,
    );
  });

  testWidgets('a service that cannot be saved says so on its page', (
    tester,
  ) async {
    final host = TranslateHost()..serviceOk = false;
    await host.turnOn();
    await host.open(tester);
    await tester.tap(find.text('Default for every song'));
    await tester.pumpAndSettle();
    expect(find.text('Translation service'), findsOneWidget);
    await tester.tap(find.text('Gemini Translate'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(TranslateCaption),
        matching: find.text(
          lookupAppLocalizations(const Locale('en')).lyricsTranslateWriteFailed,
        ),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Translation service'), findsOneWidget);
  });

  testWidgets('392 dp phone: both halves fit without an overflow', (
    tester,
  ) async {
    final host = TranslateHost();
    await host.turnOn();
    host.setView(_ready(source: 'ja'));
    await host.open(tester, size: const Size(392, 800));
    expect(tester.takeException(), isNull);
    // Equal halves: the target may ellipsize when it does not fit its half
    // (the test font is far wider than the real one).
    expect(find.text('Japanese · detected'), findsOneWidget);
    expect(find.text('Vietnamese'), findsOneWidget);
  });
}

extension on TranslationView {
  TranslationView copyOf({
    TranslationStatus? status,
    String? installId,
    int? linesDone,
    int? linesTotal,
  }) => TranslationView(
    status: status ?? this.status,
    map: map,
    sourceLang: sourceLang,
    installId: installId ?? this.installId,
    settingsDiffer: settingsDiffer,
    settingsJson: settingsJson,
    linesDone: linesDone ?? this.linesDone,
    linesTotal: linesTotal ?? this.linesTotal,
  );
}
