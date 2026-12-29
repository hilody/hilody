import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/state/store_ops.dart' show pluginIconProvider;

const _badge = 18.0;
const _ring = 2.0;

/// The picture of a source. The only place a source id becomes an image.
class SourceMark extends ConsumerWidget {
  /// A plugin's icon, or its initial.
  const SourceMark.plugin(this.id, this.name, {super.key, required this.size});

  final String id;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KSourceAvatar(
    label: name,
    size: size,
    imageBytes: ref.watch(pluginIconProvider(id)).value,
  );
}

/// The badge on the bottom end corner of a cover; a child of its [Stack].
class SourceCornerBadge extends StatelessWidget {
  const SourceCornerBadge({super.key, required this.builder});

  /// Builds the mark at the badge size.
  final Widget Function(double size) builder;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    end: -KSpace.x1,
    bottom: -KSpace.x1,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(_badge / 4 + _ring),
      ),
      child: Padding(
        padding: const EdgeInsets.all(_ring),
        child: builder(_badge),
      ),
    ),
  );
}
