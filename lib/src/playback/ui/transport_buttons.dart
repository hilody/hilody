import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/playback_providers.dart';
import '../state/playback_settings_providers.dart';

export 'repeat_button.dart' show RepeatButton;

/// Next track. Reads the controller on tap only.
///
/// [prominent] marks it as one of the two main skip controls of a page
/// (Now Playing, the lyrics footer): `onSurface` at rest, where the others
/// are `onSurfaceVariant`. A parent [KIconButtonColors] sets the rest colour
/// of a button that is not [prominent].
class NextButton extends ConsumerWidget {
  const NextButton({
    super.key,
    this.padding,
    this.iconSize,
    this.prominent = false,
    this.onSkip,
  });

  /// Around the glyph; the default of `KIconButton` when null.
  final EdgeInsetsGeometry? padding;
  final double? iconSize;
  final bool prominent;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KIconButton(
    icon: KIcons.skipNext,
    size: iconSize ?? KIconSize.md,
    color: prominent ? Theme.of(context).colorScheme.onSurface : null,
    padding: padding ?? const EdgeInsets.symmetric(horizontal: KSpace.x2),
    tooltip: AppLocalizations.of(context).playbackNext,
    onPressed: () {
      onSkip?.call();
      ref.read(playerControllerProvider).next();
    },
  );
}

/// Previous track, as the "previous button" setting says: the previous one,
/// or a restart after the first seconds. At the first track it restarts and
/// the controller raises the "first track" notice. [prominent] as on
/// [NextButton].
class PreviousButton extends ConsumerWidget {
  const PreviousButton({
    super.key,
    this.padding,
    this.iconSize,
    this.prominent = false,
    this.onSkip,
  });

  /// Around the glyph; the default of `KIconButton` when null.
  final EdgeInsetsGeometry? padding;
  final double? iconSize;
  final bool prominent;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KIconButton(
    icon: KIcons.skipPrevious,
    size: iconSize ?? KIconSize.md,
    color: prominent ? Theme.of(context).colorScheme.onSurface : null,
    padding: padding ?? const EdgeInsets.symmetric(horizontal: KSpace.x2),
    tooltip: AppLocalizations.of(context).playbackPrevious,
    onPressed: () {
      onSkip?.call();
      ref.read(playerControllerProvider).previousPressed();
    },
  );
}

/// Shuffle on/off, shown with the dot cue when on.
class ShuffleButton extends ConsumerWidget {
  const ShuffleButton({super.key, this.padding, this.iconSize});

  /// Around the glyph; the default of `KToggleIconButton` when null.
  final EdgeInsetsGeometry? padding;

  /// Glyph size; the default of `KToggleIconButton` when null.
  final double? iconSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(shuffleSettingProvider);
    return KToggleIconButton(
      icon: KIcons.shuffle,
      active: on,
      iconSize: iconSize,
      padding: padding ?? const EdgeInsets.symmetric(horizontal: KSpace.x2),
      tooltip: AppLocalizations.of(context).playbackShuffle,
      onPressed: () => ref.read(playerControllerProvider).setShuffle(!on),
    );
  }
}
