import 'package:material_ui/material_ui.dart';

/// One line of what went wrong, under the control it belongs to. Announced
/// when it appears. The error of a text field is drawn by the field itself.
class KErrorLine extends StatelessWidget {
  const KErrorLine(this.text, {super.key, this.padding = EdgeInsets.zero});

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Semantics(
        // Its own node: only this line is announced, not the row around it.
        container: true,
        liveRegion: true,
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}
