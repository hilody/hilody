import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_list_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../screens/first_run/support/first_run_host.dart';
import '../../../support/memory_settings_store.dart';

void main() {
  testWidgets(
    'account list distinguishes loading, error and empty, then orders recent accounts',
    (t) async {
      final stream = StreamController<List<CloudAccountView>>.broadcast();
      addTearDown(stream.close);
      final settings = MemorySettingsStore();
      await settings.write('app.language', 'vi');
      await settings.write('cloud.accounts', {
        'used': {'B': 100},
        'view': <String, String>{},
      });
      await pumpFirstRun(
        t,
        android: true,
        settings: settings,
        settle: false,
        child: const Scaffold(
          body: CloudAccountListPage(kind: CloudKind.subsonic),
        ),
        overrides: [
          cloudAccountsProvider.overrideWith((_) => stream.stream),
          cloudStatusProvider.overrideWith(
            (_, uid) => Stream.value(
              CloudSyncStatus(
                uid == 'A' ? SyncPhase.failed : SyncPhase.rateLimited,
              ),
            ),
          ),
        ],
      );
      await t.pump();
      expect(
        t.widget<KProgressBar>(find.byType(KProgressBar)).semanticLabel,
        'Đang tải…',
      );
      expect(find.text('Chưa có tài khoản Subsonic.'), findsNothing);
      stream.addError(StateError('unavailable'));
      await t.pump();
      await t.pump();
      expect(find.text('Thử lại'), findsOneWidget);
      await t.tap(find.text('Thử lại'));
      await t.pump();
      await t.pump();
      stream.add([]);
      await t.pumpAndSettle();
      expect(find.text('Chưa có tài khoản Subsonic.'), findsOneWidget);
      stream.add([
        for (final name in ['A', 'B', 'C'])
          (
            uid: name,
            kind: name == 'C' ? 'webdav' : 'subsonic',
            name: name,
            root: 'https://$name',
            account: 'u',
            addedAt: 0,
            lastScanAt: null,
          ),
      ]);
      await t.pumpAndSettle();
      expect(find.text('2 tài khoản'), findsOneWidget);
      expect(
        t
            .widgetList<SetupRowFrame>(find.byType(SetupRowFrame))
            .map((r) => (r.title as Text).data),
        ['B', 'A'],
      );
      expect(find.text('Không kết nối được'), findsOneWidget);
      expect(find.text('Kết nối được'), findsOneWidget);
      expect(find.textContaining('Server bận'), findsNothing);
    },
  );
}
