import 'package:hilody/src/extension/domain/license.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/ui/cloud/accounts/account_form_page.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody_server_ui/hilody_server_ui.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'fake_cloud_source.dart';

/// The sources the app itself registers, as the cloud pages take them.
final testCloudRegistry = ExtensionRegistry()
  ..install(const [OnlineExtension()]);
final subsonicKind = cloudKindOf(testCloudRegistry, 'subsonic')!;
final webdavKind = cloudKindOf(testCloudRegistry, 'webdav')!;

/// The app's sources and a third one, kind `fake-cloud`, that scans or not.
ExtensionRegistry thirdCloudRegistry({
  required bool scans,
  ProFeature? requiredFeature,
  bool songsDirectly = false,
}) {
  late final CloudSourceEntry entry;
  entry = CloudSourceEntry(
    source: _ThirdSource(scans, songsDirectly),
    name: (_) => 'Third cloud',
    shortName: (_) => 'Third',
    icon: KIcons.placeholder,
    hint: (_) => '',
    emptyText: (_) => '',
    accountPage: (_, {uid, prefill, setupPath}) => CloudAccountFormPage(
      kind: CloudKind(entry),
      server: scans ? ServerKind.webDav : ServerKind.subsonic,
      uid: uid,
    ),
    requiredFeature: requiredFeature,
  );
  return ExtensionRegistry()
    ..install(const [OnlineExtension()])
    ..addCloudSource(entry);
}

class _ThirdSource extends FakeCloudSource {
  _ThirdSource(this.scans, this.songsDirectly) : super(FakeCloudServer());
  final bool scans, songsDirectly;

  @override
  CloudSourceTraits get traits => CloudSourceTraits(
    browseView: scans ? CloudBrowseView.folder : CloudBrowseView.library,
    savesCollections: false,
    scansIntoLibrary: scans,
    hasFileNames: scans,
    refreshesSongs: !scans,
    loginInKeyring: false,
    songsDirectlyInFolder: songsDirectly,
  );
}
