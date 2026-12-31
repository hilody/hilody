import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_credit_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_settings.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_retranslate.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ConstrainedBox, Expanded;

import '../../../../support/modal_size.dart';
import 'translate_modal_host.dart';

const _map = {'Line 1': 'Dòng 1'};
const _ready = TranslationView(
  status: TranslationStatus.ready(),
  map: _map,
  installId: 'google',
);
final _remade = TranslationView(
  status: _ready.status,
  map: _ready.map,
  installId: _ready.installId,
  // Written after any tap of a test.
  madeAt: DateTime(2100).millisecondsSinceEpoch,
);

Finder _button(String tooltip) => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == tooltip,
  description: 'icon button $tooltip',
);

void main() {
  testModalSizes(
    'translate',
    desktop: const Size(440, 240),
    portraitHeight: 272,
    landscapeHeight: 272,
    open: (tester, size) async {
      await TranslateHost().open(tester, size: size);
    },
  );

  for (final (shell, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', const Size(1400, 900)),
  ]) {
    group(shell, () {
      testWidgets('the song changing closes the modal and its pages', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        await host.open(tester, size: size, followsPlaying: true);
        await tester.tap(find.text('Default for every song'));
        await host.settle(tester);
        expect(find.text('Translation service'), findsOneWidget);
        host.play(const TrackId(2));
        await host.settle(tester);
        expect(find.text('Translation service'), findsNothing);
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('playback stopping closes it too', (tester) async {
        final host = TranslateHost();
        await host.open(tester, size: size, followsPlaying: true);
        host.play(null);
        await host.settle(tester);
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('a song menu’s modal stays on its song', (tester) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        host.play(const TrackId(2));
        await host.settle(tester);
        expect(find.text('Translate lyrics'), findsOneWidget);
      });

      testWidgets('Esc closes the page first, then the modal', (tester) async {
        final host = TranslateHost();
        await host.turnOn();
        await host.open(tester, size: size);
        await tester.tap(find.text('Default for every song'));
        await host.settle(tester);
        await host.esc(tester);
        expect(find.text('Translation service'), findsNothing);
        expect(find.text('Translate lyrics'), findsOneWidget);
        await host.esc(tester);
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('Back follows the same order', (tester) async {
        final host = TranslateHost();
        await host.turnOn();
        await host.open(tester, size: size);
        await tester.tap(find.text('Default for every song'));
        await host.settle(tester);
        await tester.binding.handlePopRoute();
        await host.settle(tester);
        expect(find.text('Translation service'), findsNothing);
        expect(find.text('Translate lyrics'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await host.settle(tester);
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('⚙ goes to Settings › Lyrics', (tester) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        await tester.tap(_button('Translation settings'));
        await host.settle(tester);
        expect(host.location, '/settings/lyrics?section=translation');
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('"Set up" opens the plugin page at its settings', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(
              TranslationFailure.needsConfig(['API key']),
            ),
          ),
        );
        await host.open(tester, size: size);
        await tester.tap(find.text('Set up'));
        await host.settle(tester);
        expect(host.location, '/settings/plugins/p/google?section=config');
        expect(find.text('Translate lyrics'), findsNothing);
      });

      testWidgets('desktop close or mobile Back dismisses the modal', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        if (shell == 'desktop') {
          await tester.tap(_button('Close'));
        } else {
          expect(_button('Close'), findsNothing);
          await tester.binding.handlePopRoute();
        }
        await host.settle(tester);
        expect(find.text('Translate lyrics'), findsNothing);
        expect(host.location, '/');
      });

      testWidgets('the switch sits at the centre of two equal halves', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        final row = find.ancestor(
          of: find.byType(KSwitch),
          matching: find.byType(ConstrainedBox),
        );
        final bounds = tester.getRect(row.first);
        final switchRect = tester.getRect(find.byType(KSwitch));
        expect(switchRect.center.dx, closeTo(bounds.center.dx, 0.5));
        final halves = find.descendant(
          of: row.first,
          matching: find.byType(Expanded),
        );
        expect(halves, findsNWidgets(2));
        expect(
          tester.getSize(halves.at(0)).width,
          closeTo(tester.getSize(halves.at(1)).width, 0.5),
        );
      });

      testWidgets('the switch turns translation on and off', (tester) async {
        final handle = tester.ensureSemantics();
        final host = TranslateHost();
        await host.open(tester, size: size);
        expect(host.container.read(translationOnProvider), isFalse);
        await tester.tap(find.byType(KSwitch));
        await host.settle(tester);
        expect(host.container.read(translationOnProvider), isTrue);
        expect(find.text('Default for every song'), findsOneWidget);
        await tester.tap(find.byType(KSwitch));
        await host.settle(tester);
        expect(host.container.read(translationOnProvider), isFalse);
        expect(find.text('Default for every song'), findsNothing);
        handle.dispose();
      });

      testWidgets('[Below line | Replace line] sets how it shows', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready);
        await host.open(tester, size: size);
        bool selected(String label) =>
            isSemantics(isSelected: true)
                .matches(tester.getSemantics(find.bySemanticsLabel(label)), {});
        expect(selected('Below line'), isTrue);
        await tester.tap(find.text('Replace line'));
        await host.settle(tester);
        expect(
          host.container.read(translationDisplayProvider),
          TranslationDisplay.replace,
        );
        expect(selected('Replace line'), isTrue);
        // The translation is the line now, the original small above it.
        expect(find.text('Dòng 1'), findsOneWidget);
        expect(find.text('Line 1'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('the target button opens the page with the target on it', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.open(tester, size: size);
        await tester.tap(find.text('Vietnamese'));
        await host.settle(tester);
        expect(find.text('Translate into'), findsOneWidget);
      });

      for (final serviceOpen in [false, true]) {
        testWidgets(
          '⟳ translates again in the background and says when done (service open $serviceOpen)',
          (tester) async {
            final host = TranslateHost();
            await host.turnOn();
            host.setView(_ready);
            host.setCredit(
              const TranslationCredit(plugin: 'Google Translate', target: 'vi'),
            );
            await host.open(tester, size: size);
            await tester.tap(_button('Translate again'));
            await host.settle(tester);
            expect(host.calls, ['retranslate']);
            // The modal stays open while the run goes on.
            expect(find.text('Translate lyrics'), findsOneWidget);
            // The run starts, then the new translation is there.
            host.setView(
              const TranslationView(
                status: TranslationStatus.loading(0, 1, background: true),
                map: _map,
                installId: 'google',
              ),
            );
            await tester.pump();
            expect(find.textContaining('Translated again'), findsNothing);
            if (serviceOpen) {
              await tester.tap(find.text('Google Translate').first);
              await host.settle(tester);
              expect(find.text('Translation service'), findsOneWidget);
            }
            // The same words, written anew.
            host.setView(_remade);
            // Deliver the result, mount the strip, then build the snack bar.
            await tester.pump();
            await tester.pump();
            await tester.pump();
            expect(
              find.text('Translated again · Google Translate'),
              findsOneWidget,
            );
            // Drawn over the open modal, not on the page under it.
            await tester.pumpAndSettle();
            expect(
              find.text('Translated again · Google Translate').hitTestable(),
              findsOneWidget,
            );
          },
        );
      }
      testWidgets('a cancelled run is not reported as done', (tester) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready);
        host.setCredit(
          const TranslationCredit(plugin: 'Google Translate', target: 'vi'),
        );
        await host.open(tester, size: size);
        await tester.tap(_button('Translate again'));
        await host.settle(tester);
        host.setView(
          const TranslationView(
            status: TranslationStatus.loading(0, 1, background: true),
            map: _map,
            installId: 'google',
          ),
        );
        await tester.pump();
        // "Huỷ": the old row is back.
        host.setView(_ready);
        await tester.pump();
        await tester.pump();
        expect(find.textContaining('Translated again'), findsNothing);
      });

      testWidgets('a saved translation of another service picked mid run is '
          'not reported done', (tester) async {
        TranslationView at(
          TranslationStatus status,
          String installId,
          int madeAt,
        ) => TranslationView(
          status: status,
          map: _map,
          installId: installId,
          madeAt: madeAt,
        );
        const running = TranslationStatus.loading(0, 1, background: true);
        final host = TranslateHost();
        await host.turnOn();
        host.setView(at(const TranslationStatus.ready(), 'google', 1));
        host.setCredit(
          const TranslationCredit(plugin: 'Google Translate', target: 'vi'),
        );
        await host.open(tester, size: size);
        await tester.tap(_button('Translate again'));
        await host.settle(tester);
        host.setView(at(running, 'google', 1));
        await tester.pump();
        host.setView(at(const TranslationStatus.ready(), 'gemini', 2));
        await tester.pump();
        await tester.pump();
        expect(find.textContaining('Translated again'), findsNothing);
      });

      testWidgets('a run that fails says nothing; the waiting ends', (
        tester,
      ) async {
        final host = TranslateHost();
        await host.turnOn();
        host.setView(_ready);
        host.setCredit(
          const TranslationCredit(plugin: 'Google Translate', target: 'vi'),
        );
        await host.open(tester, size: size);
        await tester.tap(_button('Translate again'));
        await host.settle(tester);
        host.setView(
          const TranslationView(
            status: TranslationStatus.loading(0, 1, background: true),
            map: _map,
            installId: 'google',
          ),
        );
        await tester.pump();
        host.setView(
          const TranslationView(
            status: TranslationStatus.failed(
              // Fails like any run: the lyrics show it, no toast.
              TranslationFailure.network(),
            ),
          ),
        );
        await tester.pump();
        expect(find.textContaining('Translated again'), findsNothing);
        await tester.pump(retranslateStartWait);
      });
    });
  }

  testWidgets('the preview shows the sung line, else the first with text', (
    tester,
  ) async {
    final host = TranslateHost();
    await host.turnOn();
    host.setView(_ready);
    await host.open(tester);
    // The playing line stub says line 1, and the track plays here.
    expect(find.text('Line 1'), findsOneWidget);
    expect(find.text('Line 0'), findsNothing);
    host.play(const TrackId(2));
    await tester.pump();
    expect(find.text('Line 0'), findsOneWidget);
  });

  test('Vietnamese strings are the mockup’s', () {
    final vi = AppLocalizationsVi();
    expect(vi.lyricsTranslateTitle, 'Dịch lời');
    expect(
      vi.lyricsTranslateSourceDetected('Tiếng Việt'),
      'Tiếng Việt · tự nhận',
    );
    expect(vi.lyricsTranslateSourceAuto, 'Tự nhận');
    expect(vi.lyricsTranslateServiceScope, 'Mặc định cho mọi bài');
    expect(
      vi.lyricsTranslateNetworkTitle('DeepL'),
      'Không kết nối được tới DeepL',
    );
    expect(
      vi.lyricsTranslatePausedLine('21:05'),
      'Máy chủ báo quá nhiều yêu cầu (429) · Hilody dịch lại sau 21:05',
    );
    expect(vi.lyricsTranslatePartialTitle(6, 16), 'Mới dịch được 6/16 dòng');
    expect(
      vi.lyricsTranslateSame('Tiếng Việt', 'Google Translate'),
      'Lời bài hát đã là Tiếng Việt (theo Google Translate)',
    );
    expect(
      vi.lyricsTranslateServiceSent,
      'Lời, tên bài và nghệ sĩ được gửi tới plugin khi dịch.',
    );
    expect(
      vi.lyricsTranslateScopePro,
      'Chọn dịch vụ riêng cho bài hoặc hàng đợi: tính năng Pro',
    );
    expect(
      vi.lyricsTranslateNoteHelper('Gemini Translate'),
      'Lời dặn thêm cho mọi bài (lưu vào cài đặt của Gemini Translate).',
    );
    expect(vi.lyricsTranslateBarDiffTitle, 'Lựa chọn khác bản đang hiện');
  });
}
