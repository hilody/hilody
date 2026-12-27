import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';

/// The heading of a row of styles ("see all" and the store as icon buttons)
/// over its [child].
class StyleStripSection extends StatelessWidget {
  const StyleStripSection({
    super.key,
    required this.title,
    required this.child,
    required this.onSeeAll,
    required this.showStore,
    required this.onStore,
    this.hint,
  });

  final String title;
  final String? hint;
  final Widget child;
  final VoidCallback onSeeAll;

  /// False: the part has no store yet.
  final bool showStore;
  final VoidCallback? onStore;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    Widget button(IconData icon, String tooltip, VoidCallback? onPressed) =>
        KIconButton(
          icon: icon,
          tooltip: tooltip,
          onPressed: onPressed,
          size: KIconSize.sm,
          // A 48 dp target on the phone, 36 on the desktop.
          padding: EdgeInsets.all(
            ((desktop ? 36 : KLayout.minTarget) - KIconSize.sm) / 2,
          ),
          emphasis: KIconEmphasis.primary,
        );
    return SetupSection(
      card: false,
      title: Text(title),
      hint: hint,
      hintTitle: hint == null ? null : title,
      hintTooltip: hint == null ? null : l10n.settingsSectionHintTooltip(title),
      headingGap: KSpace.x1,
      inlineAction: true,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(KIcons.grid, l10n.libraryShelfSeeAll, onSeeAll),
          if (showStore)
            button(KIcons.pluginStore, l10n.skinsStoreButton, onStore),
        ],
      ),
      children: [child],
    );
  }
}

/// What the style in use is, under its row: two lines are always kept, so
/// nothing moves when another one is chosen.
class StyleDescription extends StatelessWidget {
  const StyleDescription(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium!;
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        (style.height ?? 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x1,
        KSpace.x4,
        KSpace.x2,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 2 * line.ceilToDouble()),
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            style: style.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
