import 'package:flutter/widgets.dart';
import 'package:hilody_source_api/hilody_source_api.dart'
    show CloudSourceTraits;

import '../../../extension/state/extension_registry.dart';
import '../../../extension/state/registry_entries.dart';

export 'package:hilody_source_api/hilody_source_api.dart' show CloudBrowseView;

/// A registered cloud source, as the cloud pages use it. Two values of one
/// source are equal, because the registry keeps one entry per kind.
extension type const CloudKind(CloudSourceEntry entry) {
  /// `sources.kind`; also the `:kind` of the routes.
  String get name => entry.source.kind;
  CloudSourceTraits get traits => entry.source.traits;
  IconData get icon => entry.icon;
  String shortTitle(BuildContext context) => entry.shortName(context);
  String title(BuildContext context) => entry.name(context);

  /// The line under the name of an account; null = none.
  String? accountLine(BuildContext context, String uid, String? address) {
    final own = entry.accountDetail;
    final line = own == null ? address : own(context, uid);
    return line == null || line.isEmpty ? null : line;
  }

  String get accountsPath => '/online/cloud/$name/accounts';
}

/// Null for an account of a source this build does not have.
CloudKind? cloudKindOf(ExtensionRegistry registry, String kind) {
  final entry = registry.cloudSource(kind);
  return entry == null ? null : CloudKind(entry);
}
