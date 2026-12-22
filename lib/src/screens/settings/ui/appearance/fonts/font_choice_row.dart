import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// One font of the Font page: its name and a sample line, both drawn in the
/// font's own [family]. The active font gets a plain tick and a bold primary
/// name, without a tinted row (a deliberate exception to the selection rows).
///
/// A null [onTap] makes the row inert but keeps its full contrast (the active
/// font, or a font that cannot be used yet).
class FontChoiceRow extends StatelessWidget {
  const FontChoiceRow({
    super.key,
    required this.title,
    required this.sample,
    this.family,
    this.defaultSuffix,
    this.selected = false,
    this.status,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String sample;

  /// Family the name and the sample are drawn in; null keeps the app font
  /// (a font that is not on the device yet).
  final String? family;

  /// Soft text after the name (for example "· default").
  final String? defaultSuffix;

  /// The font in use: shows the tick instead of [trailing].
  final bool selected;

  /// Replaces the sample line: the size, the download's progress or its error.
  final Widget? status;

  /// What a font that is not in use shows at the end (download, progress,
  /// delete). Empty for built-in fonts.
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final nameStyle = textTheme.bodyLarge!.copyWith(
      fontFamily: family,
      fontWeight: selected ? FontWeight.w700 : null,
      color: selected ? scheme.primary : null,
    );
    final suffix = defaultSuffix;
    final status = this.status;
    // No MergeSemantics: the buttons in [trailing] stay nodes of their own.
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      child: SetupRowFrame(
        title: Text.rich(
          TextSpan(
            text: title,
            children: [
              if (suffix != null)
                TextSpan(
                  text: suffix,
                  style: TextStyle(
                    fontWeight: FontWeight.w400,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          style: nameStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: status == null
            ? Text(
                sample,
                style: textTheme.bodyMedium!.copyWith(
                  fontFamily: family,
                  color: scheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            : DefaultTextStyle.merge(
                // The sample's line height, so the row does not move.
                style: TextStyle(
                  height:
                      textTheme.bodyMedium!.fontSize! *
                      textTheme.bodyMedium!.height! /
                      textTheme.bodySmall!.fontSize!,
                ),
                child: status,
              ),
        contentPadding: trailing != null && !selected
            ? const EdgeInsets.fromLTRB(
                KSpace.x4,
                KSpace.x2,
                KSpace.x2,
                KSpace.x2,
              )
            : null,
        trailing: selected
            ? const KCheckMark(
                state: KCheckState.on,
                style: KCheckMarkStyle.plain,
              )
            : trailing,
        onTap: onTap,
      ),
    );
  }
}
