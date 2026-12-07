import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/state/edge_to_edge_provider.dart';

const _root = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.dark,
  systemNavigationBarColor: Color(0x00000000),
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

const _page = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.light,
  systemNavigationBarColor: Color(0x00000000),
  systemNavigationBarIconBrightness: Brightness.light,
  systemNavigationBarContrastEnforced: false,
);

/// Records the style messages sent to the platform.
List<Map<Object?, Object?>> _recordStyles(WidgetTester tester) {
  final styles = <Map<Object?, Object?>>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemChrome.setSystemUIOverlayStyle') {
        styles.add(Map<Object?, Object?>.from(call.arguments as Map));
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return styles;
}

/// A root style and, with [page], a region inside it over the whole screen.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  bool page = false,
  Future<bool> Function()? resolver,
}) async {
  final c = ProviderContainer(
    overrides: [
      edgeToEdgeResolverProvider.overrideWithValue(
        resolver ?? () async => true,
      ),
    ],
  );
  addTearDown(c.dispose);
  Widget body = const SizedBox.expand();
  if (page) {
    body = AnnotatedRegion<SystemUiOverlayStyle>(value: _page, child: body);
  }
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: AnnotatedRegion<SystemUiOverlayStyle>(value: _root, child: body),
    ),
  );
  return c;
}

/// A widget test that runs as [platform]; the override is reset before the
/// binding checks its invariants.
void _platformTest(
  String name,
  TargetPlatform platform,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(name, (tester) async {
  debugDefaultTargetPlatformOverride = platform;
  try {
    await body(tester);
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
});

void main() {
  // `SystemChrome` remembers the last style across tests: start without one.
  setUp(() async {
    SystemChrome.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await Future<void>.value();
  });

  _platformTest(
    'a resume after the window was lost sends the full style again '
    'although Dart believes it is set',
    TargetPlatform.android,
    (tester) async {
      final styles = _recordStyles(tester);
      final c = await _pump(tester);
      await tester.pump();
      expect(styles, hasLength(1), reason: 'the first window');
      expect(
        SystemChrome.latestStyle,
        _root,
        reason: 'Dart believes it is set',
      );

      await c.read(edgeToEdgeProvider.notifier).reapply();
      await tester.pump();
      expect(styles, hasLength(2));
      expect(styles.last, styles.first);
      expect(styles.last['systemNavigationBarColor'], isNotNull);
      expect(styles.last['statusBarIconBrightness'], 'Brightness.dark');
    },
  );

  _platformTest(
    'the style of the page on screen wins over the root one',
    TargetPlatform.android,
    (tester) async {
      final styles = _recordStyles(tester);
      final c = await _pump(tester, page: true);
      await tester.pump();
      expect(styles.single['statusBarIconBrightness'], 'Brightness.light');

      await c.read(edgeToEdgeProvider.notifier).reapply();
      await tester.pump();
      expect(styles, hasLength(2));
      expect(styles.last['statusBarIconBrightness'], 'Brightness.light');
      expect(
        styles.last['systemNavigationBarIconBrightness'],
        'Brightness.light',
      );
    },
  );

  _platformTest(
    'it is also sent when the mode answer is false (below API 29)',
    TargetPlatform.android,
    (tester) async {
      final styles = _recordStyles(tester);
      final c = await _pump(tester, resolver: () async => false);
      await tester.pump();
      await c.read(edgeToEdgeProvider.notifier).reapply();
      await tester.pump();
      expect(styles, hasLength(2));
    },
  );

  _platformTest('nothing is sent on other platforms', TargetPlatform.linux, (
    tester,
  ) async {
    final styles = _recordStyles(tester);
    final c = await _pump(tester);
    await tester.pump();
    final before = styles.length;
    await c.read(edgeToEdgeProvider.notifier).reapply();
    await tester.pump();
    expect(styles.length, before);
  });
}
