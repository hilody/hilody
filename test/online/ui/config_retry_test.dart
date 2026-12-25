import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/ui/online_root/online_search_root.dart';
import 'package:hilody/src/online/ui/search/config_watch.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';
import 'online_ui_support.dart';

void _status(OnlineHarness h, AsyncValue<PluginConfigStatus?> v) =>
    h.container.read(testConfigStatus.notifier).set(v);

void main() {
  group('results page retry', () {
    testWidgets('the last required field filled retries once', (tester) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.needsConfig, fields: ['API key']),
      );
      _status(h, AsyncData(configStatus(missing: ['API key'])));
      await tester.pump();
      expect(search.configChanged, 0);
      _status(h, AsyncData(configStatus()));
      await tester.pump();
      expect(search.configChanged, 1);
      await tester.pump(const Duration(seconds: 2));
      // The edge does not also start the timer of a settings change.
      expect(search.configChanged, 1);
    });

    testWidgets('a loading or error blip between does not hide the edge', (
      tester,
    ) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.needsConfig),
      );
      _status(h, AsyncData(configStatus(missing: ['API key'])));
      await tester.pump();
      _status(h, const AsyncLoading());
      await tester.pump();
      _status(h, AsyncError('bad', StackTrace.empty));
      await tester.pump();
      _status(h, AsyncData(configStatus()));
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 1);
    });

    semanticsTest('⧉, fill the field, Back: one retry', (tester) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.needsConfig, fields: ['API key']),
        missing: ['API key'],
      );
      await tester.tap(pluginSettings);
      await tester.pumpAndSettle();
      expect(h.locationWithQuery, '/settings/plugins/p/id-demo?section=config');
      // The results page is covered while the field is filled.
      _status(h, const AsyncLoading());
      await tester.pump();
      _status(h, AsyncData(configStatus()));
      await tester.pump();
      h.router.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 1);
    });

    testWidgets('a field still empty makes no retry on a change', (
      tester,
    ) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.needsConfig),
        missing: ['API key', 'Region'],
      );
      _status(
        h,
        AsyncData(
          configStatus(
            missing: ['Region'],
            data: PluginConfigData(values: {'key': 1}),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 0);
    });

    testWidgets('five writes within a second make one retry after it', (
      tester,
    ) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.authFailed),
      );
      for (var i = 0; i < 5; i++) {
        _status(
          h,
          AsyncData(configStatus(data: PluginConfigData(values: {'key': i}))),
        );
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(search.configChanged, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(search.configChanged, 1);
    });

    testWidgets('emptying a required field cancels the waiting retry', (
      tester,
    ) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.authFailed),
      );
      _status(
        h,
        AsyncData(configStatus(data: PluginConfigData(values: {'key': 1}))),
      );
      await tester.pump(const Duration(milliseconds: 300));
      _status(h, AsyncData(configStatus(missing: ['API key'])));
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 0);
    });

    testWidgets('the same settings read again keep the waiting retry', (
      tester,
    ) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.authFailed),
      );
      final data = PluginConfigData(values: {'key': 1});
      _status(h, AsyncData(configStatus(data: data)));
      await tester.pump(const Duration(milliseconds: 300));
      _status(h, AsyncData(configStatus(data: data)));
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 1);
    });

    testWidgets('a new query drops the waiting retry', (tester) async {
      final container = ProviderContainer(
        overrides: [
          pluginConfigStatusProvider.overrideWith(
            (ref, id) => ref.watch(testConfigStatus),
          ),
        ],
      );
      addTearDown(container.dispose);
      var fixed = 0;
      Widget watch(String query) => UncontrolledProviderScope(
        container: container,
        child: ConfigWatch(
          installId: sourceId,
          identity: query,
          onFixed: () => fixed++,
          child: const SizedBox(),
        ),
      );
      await tester.pumpWidget(watch('a'));
      container
          .read(testConfigStatus.notifier)
          .set(
            AsyncData(configStatus(data: PluginConfigData(values: {'key': 1}))),
          );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(watch('b'));
      await tester.pump(const Duration(seconds: 2));
      expect(fixed, 0);
    });

    testWidgets('leaving the page cancels a waiting retry', (tester) async {
      final (h, search) = await openResults(
        tester,
        failed(OnlineFailureKind.authFailed),
      );
      _status(
        h,
        AsyncData(configStatus(data: PluginConfigData(values: {'key': 1}))),
      );
      await tester.pump(const Duration(milliseconds: 300));
      h.router.pop();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(search.configChanged, 0);
    });
  });

  group('search root', () {
    const root = OnlineSearchRoot(installId: sourceId);

    semanticsTest('a missing field shows the band instead of the history', (
      tester,
    ) async {
      final h = await pumpOnline(
        tester,
        location: '/online',
        history: ['Blinding Lights'],
        rootBody: (_) => root,
        extraRoutes: pluginPageRoutes(),
      );
      expect(find.text('Blinding Lights'), findsOneWidget);
      _status(h, AsyncData(configStatus(missing: ['API key', 'Region'])));
      await tester.pumpAndSettle();
      expect(find.text('Cần cấu hình: API key, Region'), findsOneWidget);
      expect(find.text('Blinding Lights'), findsNothing);
      await tester.tap(pluginSettings);
      await tester.pumpAndSettle();
      expect(h.locationWithQuery, '/settings/plugins/p/id-demo?section=config');
    });

    testWidgets('unknown settings keep the history', (tester) async {
      final h = await pumpOnline(
        tester,
        location: '/online',
        history: ['Blinding Lights'],
        rootBody: (_) => root,
      );
      _status(h, const AsyncLoading());
      await tester.pumpAndSettle();
      expect(find.text('Blinding Lights'), findsOneWidget);
    });

    testWidgets('filling the field brings the history back', (tester) async {
      final h = await pumpOnline(
        tester,
        location: '/online',
        history: ['Blinding Lights'],
        rootBody: (_) => root,
      );
      _status(h, AsyncData(configStatus(missing: ['API key'])));
      await tester.pumpAndSettle();
      _status(h, AsyncData(configStatus()));
      await tester.pumpAndSettle();
      expect(find.text('Blinding Lights'), findsOneWidget);
    });
  });
}
