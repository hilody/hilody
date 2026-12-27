import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/small_player.dart';
import '../../../../playback/state/small_player_providers.dart';
import '../../settings_routes.dart';
import '../settings_scaffold.dart';
import 'small_player_bubble_section.dart';

/// What the style is called, here and on the Appearance row that leads here.
String smallPlayerName(AppLocalizations l10n, SmallPlayer style) =>
    switch (style) {
      SmallPlayer.card => l10n.settingsSmallPlayerCard,
      SmallPlayer.bubble => l10n.settingsSmallPlayerBubble,
    };

/// Settings › Appearance › Mini player (the phone's): card or bubble, and how
/// the bubble behaves.
class SmallPlayerPage extends ConsumerWidget {
  const SmallPlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final style = ref.watch(smallPlayerProvider);
    return SettingsScaffold(
      title: l10n.settingsSmallPlayer,
      parentPath: SettingsPaths.appearance,
      buildAll: true,
      children: [
        SetupSection(
          card: false,
          title: Text(l10n.settingsSmallPlayerKind),
          hint: l10n.settingsSmallPlayerHint,
          hintTitle: l10n.settingsSmallPlayerGestures,
          hintTooltip: l10n.settingsSmallPlayerGestures,
          children: [
            KPreviewCardGroup<SmallPlayer>(
              selected: style,
              onChanged: (next) =>
                  ref.read(smallPlayerProvider.notifier).set(next),
              options: [
                for (final option in SmallPlayer.values)
                  KPreviewOption(
                    value: option,
                    preview: _StylePreview(option),
                    title: smallPlayerName(l10n, option),
                    fullPicture: true,
                  ),
              ],
            ),
          ],
        ),
        KDependentRows(
          visible: style == SmallPlayer.bubble,
          child: const SmallPlayerBubbleSection(),
        ),
      ],
    );
  }
}

/// A page of rows with the card docked under them, or the pill over them.
class _StylePreview extends StatelessWidget {
  const _StylePreview(this.style);

  final SmallPlayer style;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget block(Color color, BorderRadius radius) => DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: radius),
    );
    final row = block(scheme.onSurface.withValues(alpha: 0.12), KRadius.xs);
    return SizedBox(
      height: 132,
      child: ColoredBox(
        color: scheme.surfaceContainerHigh,
        child: Stack(
          children: [
            for (var i = 0; i < 4; i++)
              Positioned(
                left: KSpace.x2,
                right: KSpace.x2,
                top: 12 + i * 24,
                height: 12,
                child: row,
              ),
            if (style == SmallPlayer.card)
              Positioned(
                left: KSpace.x2,
                right: KSpace.x2,
                bottom: KSpace.x2,
                height: 24,
                child: block(scheme.primary, KRadius.sm),
              )
            else
              Positioned(
                right: KSpace.x2,
                bottom: KSpace.x5,
                width: 64,
                height: 24,
                child: block(scheme.primary, KRadius.full),
              ),
          ],
        ),
      ),
    );
  }
}
