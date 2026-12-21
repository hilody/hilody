import '../../support/memory_settings_store.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_settings.dart';
import 'package:hilody/src/screens/settings/ui/library/cloud_settings_section.dart';
import 'package:material_ui/material_ui.dart';

import '../first_run/support/first_run_host.dart';

void main() {
  for (final kind in ['subsonic', 'webdav']) {
    for (final mobile in [true, false]) {
      testWidgets('$kind settings, mobile $mobile', (t) async {
        final h = await pumpFirstRun(
          t,
          settings: MemorySettingsStore()..write('app.language', 'vi'),
          android: mobile,
          height: 920,
          child: const Scaffold(body: CloudSettingsSection()),
          overrides: [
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
        if (mobile) {
          // Opens at 60 %: pull it up to see every row.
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
}
