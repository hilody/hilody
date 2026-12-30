import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../plugins/state/store_ops.dart' show pluginIconProvider;
import '../../state/cloud/cloud_accounts_providers.dart';

const _badge = 18.0;
const _ring = 2.0;

/// The picture of a source. The only place a source id becomes an image.
class SourceMark extends ConsumerWidget {
  /// A plugin's icon, or its initial; a [removed] plugin is the initial on
  /// grey, even when its icon is still cached.
  const SourceMark.plugin(
    this.id,
    this.name, {
    super.key,
    required this.size,
    this.removed = false,
  }) : _cloud = false,
       bare = false;

  /// The icon of the source of the cloud account [id]; [bare] without its
  /// tile. Decoration only: who shows it also says the account's name.
  const SourceMark.cloud(
    this.id, {
    super.key,
    required this.size,
    this.bare = false,
  }) : _cloud = true,
       name = '',
       removed = false;

  final String id;

  /// Empty for a cloud account.
  final String name;
  final double size;
  final bool bare;
  final bool removed;
  final bool _cloud;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_cloud) {
      return KSourceAvatar(
        label: name,
        size: size,
        imageBytes: removed ? null : ref.watch(pluginIconProvider(id)).value,
        removed: removed,
      );
    }
    final kind = ref.watch(
      cloudAccountsProvider.select(
        (accounts) =>
            accounts.value?.where((a) => a.uid == id).firstOrNull?.kind,
      ),
    );
    final entry = kind == null
        ? null
        : ref.watch(extensionRegistryProvider).cloudSource(kind);
    final icon = entry?.icon ?? KIcons.cloud;
    if (bare) return ExcludeSemantics(child: Icon(icon, size: size));
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.secondaryContainer,
          borderRadius: BorderRadius.circular(size / 4),
        ),
        child: Icon(
          icon,
          size: math.min(size * 0.7, KIconSize.md),
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// The badge on the bottom end corner of a cover; a child of its [Stack].
class SourceCornerBadge extends StatelessWidget {
  const SourceCornerBadge({
    super.key,
    required this.builder,
    this.size = rowSize,
    this.inset = -KSpace.x1,
  });

  /// Size of the mark on a row's cover.
  static const double rowSize = _badge;

  final double size;

  /// From the cover's bottom end corner to the ring; negative hangs over it.
  final double inset;

  /// Builds the mark at the badge size.
  final Widget Function(double size) builder;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    end: inset,
    bottom: inset,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(size / 4 + _ring),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_ring),
        child: builder(size),
      ),
    ),
  );
}
