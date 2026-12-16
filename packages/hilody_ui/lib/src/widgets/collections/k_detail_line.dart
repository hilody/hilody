import 'package:material_ui/material_ui.dart';

import '../k_text_link.dart';

export '../k_vertical_hit_extension.dart';

/// One linked name inside a multi-link [KDetailLine].
class KDetailLineLink {
  const KDetailLineLink({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;
}

/// Second line of a detail hero: [text] (a link when [onTap] is set) or
/// multiple [links] separated by `", "`, plus an optional plain [trailing]
/// after ` · ` (an album's year).
///
/// Each part is one line with its own ellipsis, so a long name is cut before
/// the year. Each link is a [KTextLink] (the one link look of the app) with a
/// touch area at least 48 dp tall that overlaps the lines around it without
/// making the row taller.
///
/// [trailing] is meant to be short (a year). Not usable inside
/// `IntrinsicHeight` / `IntrinsicWidth`: it uses a `LayoutBuilder`.
class KDetailLine extends StatelessWidget {
  const KDetailLine({
    super.key,
    required this.text,
    this.onTap,
    this.trailing,
    this.leading,
  }) : links = const [];

  /// Multiple linked names separated by plain `", "`, followed by optional
  /// ` · [trailing]`.
  const KDetailLine.links({
    super.key,
    required this.links,
    this.trailing,
    this.leading,
  }) : text = '',
       onTap = null;

  final String text;

  /// Makes [text] a link.
  final VoidCallback? onTap;

  /// Multiple links separated by `", "`. When non-empty, [text] and [onTap]
  /// are ignored.
  final List<KDetailLineLink> links;

  /// Plain text after the link, e.g. the year.
  final String? trailing;

  /// Widget before the text (a 20 dp avatar), centred on the text line. It
  /// sits inside the link's touch area, so a tap on it acts like a tap on
  /// [text]; screen readers read only [text]. Null leaves the line as is.
  final Widget? leading;

  /// Space between [leading] and the text.
  static const double leadingGap = 6;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(fontWeight: FontWeight.w500, color: scheme.onSurface);
    final hasLinks = links.isNotEmpty;
    final tap = hasLinks ? links.first.onTap : onTap;
    final Widget mainContent;
    if (hasLinks) {
      mainContent = links.length == 1
          ? KTextLink(
              text: links.single.text,
              style: style,
              onTap: links.single.onTap,
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < links.length; i++) ...[
                  if (i > 0) Text(', ', style: style),
                  Flexible(
                    child: KTextLink(
                      text: links[i].text,
                      style: style,
                      onTap: links[i].onTap,
                    ),
                  ),
                ],
              ],
            );
    } else if (tap == null) {
      mainContent = Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    } else {
      mainContent = KTextLink(text: text, style: style, onTap: tap);
    }
    final line = LayoutBuilder(
      builder: (context, c) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            ExcludeSemantics(
              child: tap == null
                  ? leading
                  : MouseRegion(
                      // Same pointer cursor as the link beside it.
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: tap,
                        child: leading,
                      ),
                    ),
            ),
            const SizedBox(width: leadingGap),
          ],
          Flexible(child: mainContent),
          if (trailing != null)
            // Keeps its natural width (a year is never cut); only text wider
            // than the whole line is ellipsized.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: c.hasBoundedWidth ? c.maxWidth : double.infinity,
              ),
              child: Text(
                ' · $trailing',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
        ],
      ),
    );
    // The row rejects touches outside its box, so the reach is added around the
    // whole line, by the same rule as the link's own.
    return tap == null
        ? line
        : KVerticalHitExtension(
            minHeight: KTextLink.targetHeight(context),
            child: line,
          );
  }
}
