import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_source_page_fixture.dart';
import 'online_source_page_shots.dart';

/// A tab bar that overflows and a home the page cannot read.
Future<void> sourcePageTabVariants(
  WidgetTester tester,
  ShotShell shell,
  Brightness b,
  Future<PageRig> Function(PageVariant v) open,
) async {
  final snap = PageShots(tester, shell, b).call;

  await open(PageVariant.manyTabs);
  expect(find.byType(KSecondaryTabBar), findsOneWidget);
  expect(
    find.text('Live Sessions Archive').hitTestable(),
    findsNothing,
    reason: 'the last tab starts off screen',
  );
  await snap('many-tabs');
  await tapTab(tester, 'Live Sessions Archive');
  expect(find.text('Live Sessions Archive').hitTestable(), findsOneWidget);
  await snap('many-tabs-last');

  await open(PageVariant.homeInvalid);
  expect(find.text('Kiểm tra cập nhật'), findsOneWidget);
  await snap('home-invalid');
}
