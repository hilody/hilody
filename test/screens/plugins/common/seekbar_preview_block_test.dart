import 'dart:typed_data';
import 'dart:ui' show SemanticsFlag;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/playback/state/installed_seek_styles_provider.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_spec.dart';
import 'package:kanaru/src/screens/plugins/common/seekbar_preview_block.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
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
        theme: buildKanaruTheme(brightness: Brightness.light),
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
}
