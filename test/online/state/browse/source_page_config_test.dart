import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/source_page_state.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_values.dart';

import 'package:hilody/src/plugins/state/web_session_provider.dart';

import '../../ui/online_ui_support.dart' show configStatus, sourceId;
import 'browse_test_support.dart';

void main() {
  test('a missing required field shows the band and runs nothing', () async {
    final rig = BrowseRig(configMissing: true)..open();
    await settle();
    expect(rig.state, isA<SourcePageNeedsConfig>());
    expect((rig.state as SourcePageNeedsConfig).fieldTitles, ['API key']);
    expect(rig.client.calls, isEmpty);
  });

  test('filling the last field runs home at once', () async {
    final rig = BrowseRig(configMissing: true)..open();
    await settle();
    rig.setConfig(AsyncData(configStatus()));
    await settle();
    expect(rig.client.homes, hasLength(1));
    expect(rig.state, isA<SourcePageLoading>());
  });

  test('allowing the web sign-in reads the page again', () async {
    final rig = BrowseRig()..open();
    await settle();
    expect(rig.client.homes, hasLength(1));
    final grants = rig.container.read(webSessionProvider.notifier);

    await grants.allow('another', (installedAt: 1, host: 'x.example.com'));
    await settle();
    expect(rig.client.homes, hasLength(1));

    await grants.allow(sourceId, (installedAt: 1, host: 'x.example.com'));
    await settle();
    expect(rig.client.homes, hasLength(2));

    await grants.revoke(sourceId);
    await settle();
    expect(rig.client.homes, hasLength(3));
  });

  test('settings that are still loading run nothing', () async {
    final rig = BrowseRig();
    rig.setConfig(const AsyncLoading());
    rig.open();
    await settle();
    expect(rig.state, isA<SourcePageLoading>());
    expect(rig.client.calls, isEmpty);
    rig.setConfig(AsyncData(configStatus()));
    await settle();
    expect(rig.client.homes, hasLength(1));
  });

  test('settings that cannot be read show a failure and run nothing', () async {
    final rig = BrowseRig();
    rig.setConfig(AsyncError(StateError('db'), StackTrace.empty));
    rig.open();
    await settle();
    expect(rig.client.calls, isEmpty);
    final failure = rig.state as SourcePageFailed;
    expect(failure.failure.kind, OnlineFailureKind.internal);
  });

  test('retry after unreadable settings reads them again, then runs', () async {
    final rig = BrowseRig();
    rig.setConfig(AsyncError(StateError('db'), StackTrace.empty));
    rig.open();
    await settle();
    rig.controller.retry();
    await settle();
    expect(rig.state, isA<SourcePageFailed>());
    expect(rig.client.calls, isEmpty);
    rig.setConfig(AsyncData(configStatus()));
    await settle();
    expect(rig.client.homes, hasLength(1));
    expect(rig.state, isA<SourcePageLoading>());
  });

  test('emptying a field after the page ran leaves the page alone', () async {
    final rig = BrowseRig()..open();
    await settle();
    rig.client.homes.single.answer(homePage(flatPage(['a'])));
    await settle();
    rig.setConfig(AsyncData(configStatus(missing: ['API key'])));
    await settle();
    expect(rig.state, isA<SourcePageReady>());
  });

  test(
    'a needs-config answer is retried when the last field is filled',
    () async {
      final rig = BrowseRig()..open();
      await settle();
      rig.setConfig(AsyncData(configStatus(missing: ['API key'])));
      await settle();
      rig.client.homes.single.answer(
        failed(OnlineFailureKind.needsConfig, fields: ['API key']),
      );
      await settle();
      expect(rig.state, isA<SourcePageFailed>());
      rig.setConfig(AsyncData(configStatus()));
      await settle();
      expect(rig.client.homes, hasLength(2));
    },
  );

  group('after a login failure', () {
    Future<(BrowseRig, WidgetTester)> failedLogin(WidgetTester tester) async {
      final rig = BrowseRig()..open();
      await tester.pump();
      rig.client.homes.single.answer(failed(OnlineFailureKind.authFailed));
      await tester.pump();
      expect(rig.state, isA<SourcePageFailed>());
      return (rig, tester);
    }

    void change(BrowseRig rig, int n) => rig.setConfig(
      AsyncData(configStatus(data: PluginConfigData(values: {'key': n}))),
    );

    testWidgets('five writes within a second make one retry after it', (
      tester,
    ) async {
      final (rig, _) = await failedLogin(tester);
      for (var i = 0; i < 5; i++) {
        change(rig, i);
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(rig.client.homes, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(rig.client.homes, hasLength(2));
      await tester.pump(const Duration(seconds: 3));
      expect(rig.client.homes, hasLength(2));
    });

    testWidgets('a page that went away cancels the waiting retry', (
      tester,
    ) async {
      final (rig, _) = await failedLogin(tester);
      change(rig, 1);
      await tester.pump(const Duration(milliseconds: 300));
      rig.close();
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(rig.client.homes, hasLength(1));
    });

    testWidgets('a change while a field is still empty makes no retry', (
      tester,
    ) async {
      final (rig, _) = await failedLogin(tester);
      rig.setConfig(
        AsyncData(
          configStatus(
            missing: ['Region'],
            data: PluginConfigData(values: {'key': 1}),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(rig.client.homes, hasLength(1));
    });

    testWidgets('a change when nothing failed makes no call', (tester) async {
      final rig = BrowseRig()..open();
      await tester.pump();
      rig.client.homes.single.answer(homePage(flatPage(['a'])));
      await tester.pump();
      change(rig, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(rig.client.calls, hasLength(1));
    });
  });
}
