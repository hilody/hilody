import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show AccountPrefill;
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart'
    show savedItemKindOf;
import 'package:hilody/src/online/ui/cloud/accounts/account_form_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_saved_actions.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/cloud_kinds.dart';
import '../../support/fake_cloud_source.dart';

void main() {
  final entries = testCloudRegistry.cloudSources;

  test('registers Subsonic, then WebDAV', () {
    expect(entries.map((e) => e.source.kind), ['subsonic', 'webdav']);
  });

  for (final locale in ['vi', 'en']) {
    testWidgets('each entry shows its source ($locale)', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final (subsonicEmpty, webdavEmpty) = locale == 'vi'
          ? (
              'Kết nối server Navidrome, Gonic, Airsonic… của bạn để duyệt, tìm và nghe nhạc trên đó.',
              'Kết nối Nextcloud, Synology, rclone… của bạn để duyệt thư mục và nghe nhạc trên đó.',
            )
          : (
              'Connect your Navidrome, Gonic, or Airsonic server to browse, search, and play your music.',
              'Connect your Nextcloud, Synology, or rclone server to browse folders and play your music.',
            );
      expect(
        [
          for (final e in entries)
            (
              e.shortName(context),
              e.name(context),
              e.icon,
              e.hint(context),
              e.emptyText(context),
              e.source.traits.browseView,
            ),
        ],
        [
          (
            'Subsonic',
            'Subsonic / Navidrome',
            KIcons.musicServer,
            'Navidrome, Gonic, Airsonic…',
            subsonicEmpty,
            CloudBrowseView.library,
          ),
          (
            'WebDAV',
            'WebDAV',
            KIcons.cloud,
            'Nextcloud, Synology, rclone…',
            webdavEmpty,
            CloudBrowseView.folder,
          ),
        ],
      );

      for (final entry in entries) {
        final kind = CloudKind(entry);
        const prefill = AccountPrefill('kind', 'http://a.example', 'u');
        final add = entry.accountPage(
          context,
          prefill: prefill,
          setupPath: '/setup',
        ) as CloudAccountFormPage;
        expect(
          (add.kind, add.uid, add.prefill, add.setupPath),
          (kind, null, prefill, '/setup'),
        );
        final edit =
            entry.accountPage(context, uid: 'id') as CloudAccountFormPage;
        expect((edit.kind, edit.uid, edit.prefill), (kind, 'id', null));
      }
    });
  }

  test('only a source that saves collections has saved item kinds', () {
    final fake = cloudKindOf(
      ExtensionRegistry()..addCloudSource(fakeCloudEntry(FakeCloudServer())),
      'fake-cloud',
    )!;
    for (final isPlaylist in [false, true]) {
      expect(
        cloudSavedItemKind(subsonicKind, isPlaylist: isPlaylist),
        savedItemKindOf(
          isPlaylist ? OnlineCardKind.playlist : OnlineCardKind.album,
        ),
      );
      expect(cloudSavedItemKind(fake, isPlaylist: isPlaylist), isNull);
      expect(cloudSavedItemKind(webdavKind, isPlaylist: isPlaylist), isNull);
    }
  });
}
