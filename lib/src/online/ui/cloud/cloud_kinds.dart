import 'package:hilody_source_api/hilody_source_api.dart' show CloudBrowseView;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:flutter/widgets.dart';

export 'package:hilody_source_api/hilody_source_api.dart' show CloudBrowseView;

enum CloudKind {
  subsonic(
    'Subsonic',
    'Subsonic / Navidrome',
    KIcons.musicServer,
    CloudBrowseView.library,
  ),
  webdav('WebDAV', 'WebDAV', KIcons.cloud, CloudBrowseView.folder);

  const CloudKind(
    this.shortTitle,
    this.title,
    this.icon,
    this.primaryBrowseView,
  );
  final String shortTitle, title;
  final IconData icon;
  final CloudBrowseView primaryBrowseView;
  String get accountsPath => '/online/cloud/$name/accounts';
}
