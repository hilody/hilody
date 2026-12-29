import '../../support/memory_settings_store.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_settings.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/screens/settings/ui/library/cloud_settings_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import '../first_run/support/first_run_host.dart';

void main() {
  for (final kind in ['subsonic', 'webdav']) {
    for (final mobile in [true, false]) {
      testWidgets('$kind settings, mobile data $mobile', (t) async {
        final h = await pumpFirstRun(
          t,
          settings: MemorySettingsStore()..write('app.language', 'vi'),
          // Crossed on purpose: the width must not decide.
          android: !mobile,
          height: 920,
          child: const Scaffold(body: CloudSettingsSection()),
          overrides: [
            mobileDataDeviceProvider.overrideWithValue(mobile),
            extensionRegistryProvider.overrideWithValue(testCloudRegistry),
            cloudAccountsProvider.overrideWith(
              (_) => Stream.value([
                (
                  uid: 'x',
                  kind: kind,
                  name: 'NAS',
                  account: 'an',
                  root: 'https://nas',
                  addedAt: 1,
                  lastScanAt: null,
                ),
              ]),
            ),
          ],
        );
        expect(
          find.text('Dùng dữ liệu di động'),
          mobile && kind == 'webdav' ? findsOneWidget : findsNothing,
        );
        if (kind == 'subsonic') {
          expect(find.text('Đám mây'), findsNothing);
          return;
        }
        if (mobile) {
          await t.tap(find.text('Dùng dữ liệu di động'));
          await t.pumpAndSettle();
          expect(h.container.read(cloudUseMeteredDataProvider), true);
        }
        await t.tap(find.text('Quét lại toàn bộ định kỳ'));
        await t.pumpAndSettle();
        if (!mobile) {
          // The narrow window has a sheet. It opens at 60 %: pull it up to see every row.
          await t.fling(find.text('15 phút'), const Offset(0, -60), 1500);
          await t.pumpAndSettle();
        }
        for (final label in [
          'Mỗi lần mở app',
          '15 phút',
          '1 giờ',
          '6 giờ',
          'Mặc định',
          '7 ngày',
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        expect(
          find.textContaining('chờ Wi-Fi, trừ'),
          mobile ? findsOneWidget : findsNothing,
        );
        await t.tap(find.text('7 ngày'));
        await t.pumpAndSettle();
        expect(h.container.read(cloudFullRescanIntervalProvider), '7d');
      });
    }
  }

  for (final scans in [true, false]) {
    testWidgets('a third source, scans $scans', (t) async {
      await pumpFirstRun(
        t,
        settings: MemorySettingsStore()..write('app.language', 'vi'),
        child: const Scaffold(body: CloudSettingsSection()),
        overrides: [
          extensionRegistryProvider.overrideWithValue(
            thirdCloudRegistry(scans: scans),
          ),
          cloudAccountsProvider.overrideWith(
            (_) => Stream.value([
              (
                uid: 'x',
                kind: 'fake-cloud',
                name: 'Home',
                account: 'u',
                root: '',
                addedAt: 1,
                lastScanAt: null,
              ),
            ]),
          ),
        ],
      );
      expect(find.text('Đám mây'), scans ? findsOneWidget : findsNothing);
    });
  }

  // The words are written out, so a change of them shows here.
  for (final (language, title, row, hint, interval) in [
    (
      'vi',
      'Đám mây',
      'Quét lại toàn bộ định kỳ',
      'Áp dụng cho mọi tài khoản có thư mục trong Thư viện. Thêm và sửa tài khoản ở Trực tuyến › Đám mây.',
      'Hilody định kỳ kiểm lại danh sách bài của các tài khoản này để thấy bài đã xoá hoặc đổi chỗ trên server. Giữa các lần đó chỉ kiểm thay đổi mới.',
    ),
    (
      'en',
      'Cloud',
      'Periodic full rescan',
      'Applies to every account with folders in the Library. Add and edit accounts under Online › Cloud.',
      'From time to time Hilody checks the whole song list of these accounts for deleted or moved songs. Between full scans it only checks for changes.',
    ),
  ]) {
    testWidgets('words fit every source that scans, $language', (t) async {
      await pumpFirstRun(
        t,
        settings: MemorySettingsStore()..write('app.language', language),
        child: const Scaffold(body: CloudSettingsSection()),
        overrides: [
          mobileDataDeviceProvider.overrideWithValue(false),
          extensionRegistryProvider.overrideWithValue(testCloudRegistry),
          cloudAccountsProvider.overrideWith(
            (_) => Stream.value([
              (
                uid: 'a',
                kind: 'webdav',
                name: 'a',
                account: 'u',
                root: '',
                addedAt: 1,
                lastScanAt: null,
              ),
            ]),
          ),
        ],
      );
      expect(find.text(title), findsOneWidget);
      expect(t.widget<SetupSection>(find.byType(SetupSection)).hint, hint);
      await t.tap(find.text(row));
      await t.pumpAndSettle();
      expect(find.text(interval), findsOneWidget);
    });
  }
}
