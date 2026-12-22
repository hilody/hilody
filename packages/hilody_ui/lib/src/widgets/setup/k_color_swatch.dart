import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';

/// The colour in use, at the end of a settings row: a 24 dp dot of one colour,
/// or of two halves. Decoration only: the row's value says it in words.
class KColorSwatch extends StatelessWidget {
  /// One colour.
  const KColorSwatch.solid(Color color, {super.key})
    : _a = color,
      _b = color,
      _begin = Alignment.centerLeft,
      _end = Alignment.centerRight;

  /// Halves split along the diagonal: the two colours taken from a picture.
  const KColorSwatch.diagonal(Color primary, Color tertiary, {super.key})
    : _a = primary,
      _b = tertiary,
      _begin = Alignment.topLeft,
      _end = Alignment.bottomRight;

  /// Halves side by side: the light theme's colour, then the dark theme's.
  const KColorSwatch.split(Color light, Color dark, {super.key})
    : _a = light,
      _b = dark,
      _begin = Alignment.centerLeft,
      _end = Alignment.centerRight;

  final Color _a;
  final Color _b;
  final Alignment _begin;
  final Alignment _end;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: KSpace.x6,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.onSurface
              .withValues(alpha: 0.15),
        ),
        gradient: LinearGradient(
          begin: _begin,
          end: _end,
          colors: [_a, _a, _b, _b],
          stops: const [0, 0.5, 0.5, 1],
        ),
      ),
    ),
  );
}
