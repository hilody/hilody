import 'package:material_ui/material_ui.dart';

import '../../layout/large_text.dart';

/// [base] with the field's [error] and character [counter]. The framework puts
/// both on one line, where big text squeezes the error: from `kBigTextScale`
/// the error takes all the lines it needs and the counter gets its own, at the
/// end.
InputDecoration kCountedDecoration(
  BuildContext context,
  InputDecoration base, {
  required String? error,
  required String? counter,
}) {
  final big = isBigText(MediaQuery.textScalerOf(context));
  if (!big || error == null || counter == null) {
    return base.copyWith(
      errorText: error,
      errorMaxLines: big ? 10 : null,
      counterText: counter,
    );
  }
  final theme = Theme.of(context);
  final style = theme.textTheme.bodySmall;
  return base.copyWith(
    counterText: '',
    error: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(error, style: style?.copyWith(color: theme.colorScheme.error)),
        Text(
          counter,
          textAlign: TextAlign.end,
          style: style?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    ),
  );
}
