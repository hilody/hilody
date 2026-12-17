import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:hilody/src/online/state/source/cloud_kind_setting.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../support/hilody_ui_finders.dart';
import '../ui/sources_sheet_support.dart';

CloudAccountView _account(String uid, String kind, String name) => (
  uid: uid,
  kind: kind,
  name: name,
  account: 'user',
  root: 'http://192.168.1.10:4533',
  addedAt: 1000,
  lastScanAt: null,
);

void main() {
  const audius = TestSource('id-audius', 'Audius');
  const youtube = TestSource('id-youtube', 'YouTube');
  const soundcloud = TestSource('id-soundcloud', 'SoundCloud');

  testWidgets(
    'tapping Subsonic or WebDAV sets active cloud kind without touching plugin slots',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        preferred: audius.id,
        cloudAccounts: [
          _account('sub-1', 'subsonic', 'Navidrome Home'),
          _account('sub-2', 'subsonic', 'Gonic'),
        ],
      );
      final slotsBefore = List<String>.of(env.recent);

      await env.open(tester);
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      expect(find.text('2 tài khoản'), findsOneWidget);
      expect(find.text('Nextcloud, Synology, rclone…'), findsOneWidget);

      await tester.tap(find.text('Subsonic / Navidrome'));
      await tester.pumpAndSettle();

      expect(env.container.read(cloudKindSettingProvider), 'subsonic');
      expect(env.results, [SourcesSheetResult.closed]);
      expect(env.recent, slotsBefore);
    },
  );

  testWidgets(
    'active cloud kind is selected with Đang dùng, no check mark, and plugins are unselected',
    (tester) async {
      final handle = tester.ensureSemantics();
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: audius.id,
        store: const {'online.cloudKind': 'webdav'},
        cloudAccounts: [
          _account('sub-1', 'subsonic', 'Navidrome Home'),
          _account('dav-1', 'webdav', 'Nextcloud'),
        ],
      );

      await env.open(tester);
      // Sheet opens on the Cloud chip when a cloud kind is active.
      expect(bySemanticsSelected('WebDAV'), findsOneWidget);
      expect(bySemanticsSelected('Subsonic / Navidrome'), findsNothing);
      expect(find.text('Đang dùng'), findsOneWidget);
      expect(find.text('1 tài khoản'), findsOneWidget);
      expect(find.byType(KCheckMark), findsNothing);

      // Switching to Music chip: no plugin row is marked as in use.
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();
      expect(bySemanticsSelected('Audius'), findsNothing);
      expect(find.text('Đang dùng'), findsNothing);

      // Tapping an unlocked plugin clears cloudKind without altering Free slots.
      await tester.tap(find.text('Audius'));
      await tester.pumpAndSettle();
      expect(env.container.read(cloudKindSettingProvider), isNull);
      expect(env.current, audius.id);
      handle.dispose();
    },
  );

  testWidgets(
    'locked plugin stays refused while cloud kind is active and does not clear cloudKind',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube, soundcloud],
        preferred: youtube.id,
        store: const {'online.cloudKind': 'subsonic'},
      );
      await env.open(tester);
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('SoundCloud'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(env.container.read(cloudKindSettingProvider), 'subsonic');
      expect(env.results, isEmpty);
    },
  );

  testWidgets(
    'picking a non-current unlocked plugin while cloud kind is active clears cloudKind and switches plugin',
    (tester) async {
      final env = await pumpSheet(
        tester,
        sources: [audius, youtube],
        preferred: audius.id,
        store: const {'online.cloudKind': 'subsonic'},
      );
      await env.open(tester);
      await tester.tap(find.text('Nguồn nhạc'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('YouTube'));
      await tester.pumpAndSettle();

      expect(env.container.read(cloudKindSettingProvider), isNull);
      expect(env.current, youtube.id);
      expect(env.results, [SourcesSheetResult.closed]);
    },
  );

  testWidgets(
    'coming-soon cloud rows stay disabled with Pro badge in Free and hide Pro when unlocked',
    (tester) async {
      final handle = tester.ensureSemantics();
      final env = await pumpSheet(
        tester,
        sources: [audius],
        preferred: audius.id,
      );
      await env.open(tester);
      await tester.tap(find.text('Đám mây'));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Google Drive')),
        isSemantics(isEnabled: false, hasEnabledState: true),
      );
      expect(
        tester.getSemantics(find.text('Subsonic / Navidrome')),
        isSemantics(isEnabled: true, hasEnabledState: true),
      );
      expect(find.text('Pro'), findsNWidgets(3));

      await env.setUnlocked(tester, true);
      expect(find.text('Pro'), findsNothing);
      handle.dispose();
    },
  );
}
