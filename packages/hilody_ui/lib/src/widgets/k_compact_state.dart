import 'package:material_ui/material_ui.dart';

import '../layout/drawn_text_style.dart';
import '../tokens/k_space.dart';
import 'k_error_action.dart';

/// An empty state for a small box that must not scroll: a 36 dp mark, a
/// title, a sentence and a button. The button is always whole; when room is
/// short the sentence goes first, then the mark, and last the title is cut.
class KCompactState extends StatelessWidget {
  const KCompactState({
    super.key,
    required this.mark,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  /// Drawn in a [markSize] square: an icon or a spinner.
  final Widget mark;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  static const double markSize = 36;

  /// Height of the button's touch target.
  static const double _target = 48;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleMedium!;
    final messageStyle = theme.textTheme.bodySmall!.copyWith(
      height: 16 / 12,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x5,
        vertical: KSpace.x2,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          double heightOf(String text, TextStyle style, double width) {
            final painter = TextPainter(
              text: TextSpan(text: text, style: drawnTextStyle(context, style)),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
              locale: Localizations.maybeLocaleOf(context),
            )..layout(maxWidth: width);
            final height = painter.height;
            painter.dispose();
            return height;
          }

          final label = onAction == null ? null : actionLabel;
          var action = 0.0;
          if (label != null) {
            final text = heightOf(
              label,
              theme.textTheme.labelLarge!,
              box.maxWidth - 2 * KSpace.x4,
            );
            action = KSpace.x2 + (text > _target ? text : _target);
          }
          final titleHeight = heightOf(title, titleStyle, box.maxWidth);
          var room = box.maxHeight - action - titleHeight;
          final showMark = room >= markSize + KSpace.x2;
          final sentence = message == null || message!.isEmpty
              ? null
              : heightOf(message!, messageStyle, box.maxWidth) + KSpace.x2;
          final showMessage =
              sentence != null && room >= markSize + KSpace.x2 + sentence;
          final line = heightOf(' ', titleStyle, box.maxWidth);
          final titleLines = ((box.maxHeight - action) / line).floor();
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (showMark)
                Padding(
                  padding: const EdgeInsets.only(bottom: KSpace.x2),
                  child: SizedBox.square(dimension: markSize, child: mark),
                ),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: titleLines < 1 ? 1 : titleLines,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              ),
              if (showMessage)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.x2),
                  child: Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: messageStyle,
                  ),
                ),
              if (label != null)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.x2),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _target),
                    child: KErrorAction(label: label, onPressed: onAction),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
