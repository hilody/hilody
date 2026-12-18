import 'dart:typed_data';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/plugin_seek_style.dart';
import 'package:hilody/src/playback/state/installed_seek_styles_provider.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/screens/plugins/common/seekbar_preview_block.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../support/seekbar_fixtures.dart';

SeekbarSpec _spec(String kind) => seekbarManifestOf(
  seekbar: {
    'track': {'kind': kind},
  },
).seekbar!;

class _Styles extends InstalledSeekStylesNotifier {
  _Styles(this.styles);

  final List<InstalledSeekStyle> styles;

  @override
  AsyncValue<InstalledSeekStyles> build() =>
      AsyncData(InstalledSeekStyles(styles));
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
  List<InstalledSeekStyle> installed = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        installedSeekStylesProvider.overrideWith(() => _Styles(installed)),
      ],
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: Scaffold(body: SizedBox(width: 320, child: child)),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Duration _position(WidgetTester tester) =>
    tester.widget<KFlatStyledSeekBar>(find.byType(KFlatStyledSeekBar)).position;

void main() {
  testWidgets('a package preview draws the band of its base, 72 dp tall', (
    tester,
  ) async {
    await _pump(
      tester,
      PackageSeekbarPreview(spec: _spec('flat'), assets: const {}),
    );
    expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
    expect(
      tester.getSize(find.byType(KFlatStyledSeekBar)).height,
      seekBandHeight,
    );
    await _pump(
      tester,
      PackageSeekbarPreview(
        spec: _spec('bars'),
        assets: const <String, Uint8List>{},
      ),
    );
    expect(find.byType(KWaveformSeekBar), findsOneWidget);
  });

  testWidgets('it runs on its own clock and takes no input', (tester) async {
    await _pump(
      tester,
      PackageSeekbarPreview(spec: _spec('flat'), assets: const {}),
    );
    final start = _position(tester);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 40));
    expect(_position(tester), greaterThan(start));
    // A tap on it moves nothing and nothing of it is a slider.
    final before = _position(tester);
    await tester.tapAt(tester.getCenter(find.byType(KFlatStyledSeekBar)));
    expect(find.semantics.byFlag(SemanticsFlag.isSlider), findsNothing);
    expect(_position(tester) - before, lessThan(const Duration(seconds: 1)));
  });

  testWidgets('under reduced motion the band is one still frame', (
    tester,
  ) async {
    await _pump(
      tester,
      PackageSeekbarPreview(spec: _spec('flat'), assets: const {}),
      reduceMotion: true,
    );
    final start = _position(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(_position(tester), start);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('an installed preview draws a readable plugin only', (
    tester,
  ) async {
    InstalledSeekStyle style({UnreadableReason? unreadable}) =>
        InstalledSeekStyle(
          installId: 'id-neon',
          packageDir: null,
          name: 'Neon',
          revision: 1,
          spec: _spec('flat'),
          unreadable: unreadable,
        );
    await _pump(
      tester,
      const InstalledSeekbarPreview(installId: 'id-neon'),
      installed: [style()],
    );
    expect(find.byType(KFlatStyledSeekBar), findsOneWidget);
    await _pump(
      tester,
      const InstalledSeekbarPreview(installId: 'id-neon'),
      installed: [style(unreadable: UnreadableReason.broken)],
    );
    expect(find.byType(KFlatStyledSeekBar), findsNothing);
    await _pump(
      tester,
      const InstalledSeekbarPreview(installId: 'id-gone'),
      installed: [style()],
    );
    expect(find.byType(KFlatStyledSeekBar), findsNothing);
  });

  testWidgets('card adds 12 dp horizontal padding and passes skinBleed 12 '
      'with full-width RepaintBoundary', (tester) async {
    await _pump(
      tester,
      PackageSeekbarPreview(spec: _spec('flat'), assets: const {}),
    );
    final card = tester.getRect(
      find
          .descendant(
            of: find.byType(PackageSeekbarPreview),
            matching: find.byType(Material),
          )
          .first,
    );
    final bar = tester.widget<KFlatStyledSeekBar>(
      find.byType(KFlatStyledSeekBar),
    );
    expect(bar.skinBleed, seekSkinBleedCard);
    expect(seekSkinBleedCard, KSpace.x3);

    // Inner gesture area is inset by the card's 12 dp horizontal padding.
    final gesture = tester.getRect(find.byType(KSeekGestureArea));
    expect(gesture.left, closeTo(card.left + KSpace.x3, 0.01));
    expect(gesture.right, closeTo(card.right - KSpace.x3, 0.01));

    // The RepaintBoundary around the bar (and the bar itself) spans the whole
    // card (bleed included).
    final outerBar = tester.getRect(find.byType(KFlatStyledSeekBar));
    expect(outerBar.left, closeTo(card.left, 0.01));
    expect(outerBar.right, closeTo(card.right, 0.01));

    final boundary = tester.getRect(
      find
          .ancestor(
            of: find.byType(KFlatStyledSeekBar),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    expect(boundary.left, closeTo(card.left, 0.01));
    expect(boundary.right, closeTo(card.right, 0.01));
  });
}
