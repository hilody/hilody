import 'package:material_ui/material_ui.dart';

/// One line of a name and a detail after it: a long name is cut first, the
/// detail stays readable.
class KKeptDetailLine extends StatelessWidget {
  const KKeptDetailLine(this.name, {super.key, this.detail});

  /// Most of the line the detail may take before it is cut too.
  static const double _detailShare = 0.6;

  final String name;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall;
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          if (detail case final detail?)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: box.maxWidth * _detailShare,
              ),
              child: Text(
                ' · $detail',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
