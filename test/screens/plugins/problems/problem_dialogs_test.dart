import 'package:flutter/widgets.dart' show BuildContext, Scrollable, Size, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/install/held_package.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/install/script_checker.dart';
import 'package:hilody/src/plugins/domain/install/update_diff.dart';
import 'package:hilody/src/plugins/domain/package/image_header.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec_read.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/screens/plugins/install/package_controller.dart';
import 'package:hilody/src/screens/plugins/install/package_flow.dart';
import 'package:hilody/src/screens/plugins/problems/problem_texts.dart';
import 'package:hilody/src/screens/skins/problems/skin_problem_dialog.dart';

import '../../skins/support/skin_store_fixtures.dart';
import '../support/install_fixtures.dart';

const _file = FileHeldSource('lyrics-lan.zip');

Future<void> _open(
  WidgetTester tester,
  FakeInstallOps ops,
  Prepared Function() result, {
  bool wide = false,
}) async {
  ops.onPrepare = () async => result();
  await pumpFlowHost(
    tester,
    ops: ops,
    size: wide ? wideWindow : narrowWindow,
    onTap: (BuildContext c) => runPackageFlow(
      c,
      ops: ops,
      start: () => ops.prepareFile(
        const PickedDocument(name: 'lyrics-lan.zip', handle: '/x'),
      ),
      subject: const PackageSubject(
        'lyrics-lan.zip',
        isFile: true,
        named: false,
      ),
    ),
  );
}

void main() {
  for (final wide in [false, true]) {
    final shell = wide ? 'wide' : 'narrow';
    group(shell, () {
      testWidgets('an unreadable package lists its reason in the red box', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(PackageUnreadable(MissingManifest())),
          wide: wide,
        );
        expect(find.text('Can’t install'), findsOneWidget);
        expect(
          find.text('The file lyrics-lan.zip isn’t a valid plugin.'),
          findsOneWidget,
        );
        expect(find.text('Reasons'), findsOneWidget);
        expect(
          find.text('plugin.json not found at the top of the package'),
          findsOneWidget,
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Can’t install'), findsNothing);
      });

      testWidgets('a blocked host names it and says only public names pass', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(PackageUnreadable(InvalidHost('192.168.1.5'))),
          wide: wide,
        );
        expect(
          find.text('hosts: “192.168.1.5” is not a public domain name'),
          findsOneWidget,
        );
        expect(
          find.text('Plugins may only declare public domain names (https).'),
          findsOneWidget,
        );
      });

      testWidgets('a newer API opens the dialog without a reasons box', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(PackageUnreadable(NeedsNewerApp('3'))),
          wide: wide,
        );
        expect(find.text('Needs a newer Hilody'), findsOneWidget);
        expect(
          find.text(
            'lyrics-lan.zip uses a newer plugin API than this Hilody supports '
            '(apiVersion 3, this version supports up to 1). Update Hilody, '
            'then install it again.',
          ),
          findsOneWidget,
        );
        expect(find.text('Reasons'), findsNothing);
      });

      testWidgets(
        'a retired seekbar kind is treated as any unknown kind (newer-Hilody dialog, no special wording)',
        (tester) async {
          final ops = FakeInstallOps();
          await _open(
            tester,
            ops,
            () => const Err(PackageUnreadable(UnsupportedKind('seekbar'))),
            wide: wide,
          );
          expect(find.text('Needs a newer Hilody'), findsOneWidget);
          expect(
            find.text(
              'lyrics-lan.zip uses a newer plugin API than this Hilody '
              'supports. Update Hilody, then install it again.',
            ),
            findsOneWidget,
          );
          expect(find.text('Reasons'), findsNothing);
        },
      );

      testWidgets('a script error names the file and the line', (tester) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => Ok(
            heldOf(
              source: _file,
              review: const ProblemsReview([
                ScriptSyntaxError(
                  'search.js',
                  ScriptProblem(line: 7, message: 'x'),
                ),
              ]),
            ),
          ),
          wide: wide,
        );
        expect(
          find.text('Script search.js has an error at line 7'),
          findsOneWidget,
        );
        expect(ops.discarded, contains('token-1'));
      });

      testWidgets('another origin says where the plugin came from', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => Ok(
            heldOf(
              source: _file,
              review: const ProblemsReview([
                OtherOrigin(
                  RepoHeldSource(
                    repoUrl: 'https://repo1.example.com/plugins.json',
                    slug: 'demo',
                  ),
                ),
              ]),
            ),
          ),
          wide: wide,
        );
        expect(
          find.textContaining(
            'already installed from repository https://repo1.example.com/plugins.json',
          ),
          findsOneWidget,
        );
      });

      for (final (label, review, text) in [
        (
          'the same version',
          updateReview(order: VersionOrder.same),
          'This package is the same version as the installed one.',
        ),
        (
          'an older version',
          updateReview(order: VersionOrder.older),
          'This package is older than the installed version, so it can’t be used.',
        ),
        (
          'a change of kind',
          updateReview(kind: KindChange.refused),
          'This package is another kind of plugin than the installed one, or no longer plays music like it, so it can’t be used. Remove the plugin, then install the new one.',
        ),
      ]) {
        testWidgets('$label of an installed plugin is a problem', (
          tester,
        ) async {
          final ops = FakeInstallOps();
          await _open(
            tester,
            ops,
            () => Ok(heldOf(source: _file, review: review)),
            wide: wide,
          );
          expect(find.text('Can’t install'), findsOneWidget);
          expect(find.text(text), findsOneWidget);
        });
      }

      testWidgets('a repair review is the same-version problem', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => Ok(heldOf(source: _file, review: const RepairReview())),
          wide: wide,
        );
        expect(
          find.text('This package is the same version as the installed one.'),
          findsOneWidget,
        );
      });

      testWidgets('a refused write at install time opens the same dialog', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        ops.onInstall = (_) async =>
            const InstallRefused(InstallFailure.sameVersion);
        await pumpFlowHost(
          tester,
          ops: ops,
          size: wide ? wideWindow : narrowWindow,
          onTap: (c) =>
              installFromRepository(c, ops, installId: 'id-demo', name: 'Demo'),
        );
        await tester.tap(find.text('Install'));
        await tester.pumpAndSettle();
        expect(
          find.text('This package is the same version as the installed one.'),
          findsOneWidget,
        );
      });

      testWidgets('a script check that cannot run refuses the package', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(ScriptCheckUnavailable()),
          wide: wide,
        );
        expect(find.text('Can’t install'), findsOneWidget);
        expect(
          find.textContaining('can’t check scripts right now'),
          findsOneWidget,
        );
      });

      testWidgets(
        'a package that differs from the list shows the differences and retries',
        (tester) async {
          final ops = FakeInstallOps();
          var first = true;
          ops.onPrepare = () async {
            if (!first) return Ok(heldOf(token: 'token-2'));
            first = false;
            return Ok(
              heldOf(
                review: const ProblemsReview([
                  CatalogDiffers([
                    CatalogMismatch.version,
                    CatalogMismatch.sha256,
                  ]),
                ]),
              ),
            );
          };
          await pumpFlowHost(
            tester,
            ops: ops,
            size: wide ? wideWindow : narrowWindow,
            onTap: (c) => installFromRepository(
              c,
              ops,
              installId: 'id-demo',
              name: 'Demo',
            ),
          );
          expect(find.text('Package doesn’t match the list'), findsOneWidget);
          expect(find.text('Differences'), findsOneWidget);
          expect(
            find.text('The version of the package differs from the list'),
            findsOneWidget,
          );
          expect(
            find.text(
              'The checksum (sha256) of the package differs from the list',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('cache has not caught up'),
            findsOneWidget,
          );
          await tester.tap(find.text('Refresh and try again'));
          await tester.pumpAndSettle();
          expect(ops.prepared.last, 'refresh:token-1');
          expect(find.text('Install Demo?'), findsOneWidget);
        },
      );

      testWidgets('closing a mismatch does not retry', (tester) async {
        final ops = FakeInstallOps();
        ops.onPrepare = () async => Ok(
          heldOf(
            review: const ProblemsReview([
              CatalogDiffers([CatalogMismatch.sha256]),
            ]),
          ),
        );
        await pumpFlowHost(
          tester,
          ops: ops,
          size: wide ? wideWindow : narrowWindow,
          onTap: (c) =>
              installFromRepository(c, ops, installId: 'id-demo', name: 'Demo'),
        );
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(ops.prepared, hasLength(1));
        expect(find.text('Package doesn’t match the list'), findsNothing);
      });

      testWidgets(
        'a seek bar image that is too large names it and the limits',
        (tester) async {
          final ops = FakeInstallOps();
          await _open(
            tester,
            ops,
            () => const Err(
              PackageUnreadable(
                InvalidAsset(
                  'assets/cat.png',
                  ImageProblem.size,
                  width: 3000,
                  height: 1200,
                ),
              ),
            ),
            wide: wide,
          );
          expect(find.text('Can’t install'), findsOneWidget);
          expect(
            find.text(
              'assets/cat.png: the image is 3000 × 1200 px, at most 2048 px on each side',
            ),
            findsOneWidget,
          );
        },
      );

      testWidgets('a seek bar image with a 0 px side says so', (tester) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(
            PackageUnreadable(
              InvalidAsset(
                'assets/cat.png',
                ImageProblem.size,
                width: 0,
                height: 8,
              ),
            ),
          ),
          wide: wide,
        );
        expect(
          find.text('assets/cat.png: the image has a side of 0 px'),
          findsOneWidget,
        );
      });

      testWidgets(
        'a seek bar image size error without dimensions uses the fallback line',
        (tester) async {
          final ops = FakeInstallOps();
          await _open(
            tester,
            ops,
            () => const Err(
              PackageUnreadable(
                InvalidAsset('assets/cat.png', ImageProblem.size),
              ),
            ),
            wide: wide,
          );
          expect(
            find.text(
              'assets/cat.png: the image is too large, at most 2048 px on each side',
            ),
            findsOneWidget,
          );
        },
      );

      test('two scene pictures of different sizes have their own line', () {
        for (final (l10n, line) in [
          (
            AppLocalizationsEn(),
            'The two pictures of the scene must be the same size.',
          ),
          (AppLocalizationsVi(), 'Hai ảnh của cảnh phải cùng cỡ.'),
        ]) {
          expect(
            packageProblemText(
              l10n,
              const InvalidAsset('assets/played.png', 'pair'),
            ),
            line,
          );
        }
      });

      testWidgets('every image refusal has its own line', (tester) async {
        final ops = FakeInstallOps();
        final seen = <String>{};
        for (final reason in [
          ImageProblem.format,
          ImageProblem.animated,
          ImageProblem.extension,
          'frames',
        ]) {
          await _open(
            tester,
            ops,
            () => Err(PackageUnreadable(InvalidAsset('assets/a.png', reason))),
            wide: wide,
          );
          final line = tester
              .widgetList<Text>(find.textContaining('assets/a.png: '))
              .single
              .data!;
          expect(seen.add(line), isTrue, reason: '$reason repeats a line');
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
        }
      });

      testWidgets('a Lottie file that breaks a rule names the file and rule', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(
            PackageUnreadable(
              InvalidAsset('assets/vinyl.json', 'parent-cycle'),
            ),
          ),
          wide: wide,
        );
        expect(
          find.text(
            'assets/vinyl.json: this Lottie file has layers that are each other\'s parent',
          ),
          findsOneWidget,
        );
      });

      testWidgets('a missing image names the file', (tester) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(PackageUnreadable(MissingAsset('assets/t.png'))),
          wide: wide,
        );
        expect(
          find.text('assets/t.png: the package does not contain this file'),
          findsOneWidget,
        );
      });

      testWidgets('a skin package with code says a skin cannot contain code', (
        tester,
      ) async {
        final en = AppLocalizationsEn();
        final vi = AppLocalizationsVi();
        final enProblem = skinProblemOfPrepareFailure(
          en,
          const PackageUnreadable(CodeNotAllowed('src/main.js')),
          subject: 'bad-skin.zip',
          isFile: true,
        );
        expect(enProblem, isNotNull);
        expect(enProblem!.reasons, ['src/main.js: a skin cannot contain code']);
        final viProblem = skinProblemOfPrepareFailure(
          vi,
          const PackageUnreadable(CodeNotAllowed('src/main.js')),
          subject: 'bad-skin.zip',
          isFile: true,
        );
        expect(viProblem!.reasons, ['src/main.js: skin không được có mã']);

        final ops = FakeInstallOps();
        await pumpFlowHost(
          tester,
          ops: ops,
          size: wide ? wideWindow : narrowWindow,
          onTap: (BuildContext c) => showSkinProblemDialog(c, enProblem),
        );
        expect(
          find.text('src/main.js: a skin cannot contain code'),
          findsOneWidget,
        );
      });

      testWidgets(
        'a seek bar thumb over 32 names the limit and declared size',
        (tester) async {
          final ops = FakeInstallOps();
          await _open(
            tester,
            ops,
            () => const Err(
              PackageUnreadable(
                ThumbTooLarge('seekbar.thumb.size', width: 36, height: 22),
              ),
            ),
            wide: wide,
          );
          expect(
            find.text(
              'Seek bar thumb is at most 32 × 32 (package declares 36 × 22)',
            ),
            findsOneWidget,
          );
        },
      );

      testWidgets('a skin that differs offers the retry only while its '
          'package is held', (tester) async {
        final ops = FakeInstallOps();
        bool? retry;
        Future<void> show(HeldSkinPackage? held) async {
          await pumpFlowHost(
            tester,
            ops: ops,
            size: wide ? wideWindow : narrowWindow,
            onTap: (BuildContext c) async =>
                retry = await showSkinProblemDialog(
                  c,
                  SkinProblem(
                    kind: SkinProblemKind.mismatch,
                    subject: 'Demo',
                    held: held,
                  ),
                ),
          );
        }

        await show(null);
        expect(find.text('Refresh and try again'), findsNothing);
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(retry, isFalse);

        await show(sampleHeldSkin());
        await tester.tap(find.text('Refresh and try again'));
        await tester.pumpAndSettle();
        expect(retry, isTrue);
      });

      testWidgets('the newer-app notice of a skin scrolls at 200 % on a low '
          'window', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpFlowHost(
          tester,
          ops: FakeInstallOps(),
          size: Size(wide ? 1400 : 640, 320),
          onTap: (BuildContext c) => showSkinProblemDialog(
            c,
            SkinProblem(
              kind: SkinProblemKind.newerApp,
              subject: 'A very long skin name ' * 12,
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // Clipped text throws nothing: the body has to sit in a scroll view.
        expect(
          find.ancestor(
            of: find.textContaining('A very long skin name'),
            matching: find.byType(Scrollable),
          ),
          findsOneWidget,
        );
        await tester.ensureVisible(find.text('Close'));
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
        expect(find.text('Needs a newer Hilody'), findsNothing);
      });

      testWidgets('a path that is unsafe keeps the unsafe-name line', (
        tester,
      ) async {
        final ops = FakeInstallOps();
        await _open(
          tester,
          ops,
          () => const Err(PackageUnreadable(UnsafeEntry('../x'))),
          wide: wide,
        );
        expect(find.textContaining('unsafe entry name'), findsOneWidget);
      });
    });
  }

  test(
    'strict thumb over 32 refusal text names 32 and declared size in en/vi',
    () {
      late PackageProblem problem;
      try {
        readSeekbarSpec({
          'track': {'kind': 'flat'},
          'thumb': {
            'image': 'assets/car.png',
            'size': [36, 22],
          },
        }, strict: true);
        fail('expected PackageProblemError');
      } on PackageProblemError catch (e) {
        problem = e.problem;
      }
      expect(problem, isA<ThumbTooLarge>());
      final en = packageProblemText(AppLocalizationsEn(), problem);
      final vi = packageProblemText(AppLocalizationsVi(), problem);
      expect(en, allOf(contains('32 × 32'), contains('36 × 22')));
      expect(vi, allOf(contains('32 × 32'), contains('36 × 22')));
    },
  );
}
