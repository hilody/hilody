part of 'k_morph_sheet.dart';

/// The place of the strip of the enclosing [KMorphSheet]: draws its `strip`,
/// opens the page on a tap or a pull up. Nothing when there is no strip. While
/// the page is up it keeps its room and its finger but is not painted.
class KMorphStrip extends StatelessWidget {
  const KMorphStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_KMorphScope>()!;
    final strip = scope.strip;
    if (strip == null) return const KMorphTarget(child: SizedBox.shrink());
    final sheet = scope.state;
    return KMorphTarget(
      child: KPullArea(
        onStart: () => sheet._startDrag(fromStrip: true),
        child: Semantics(
          container: true,
          button: true,
          label: scope.label,
          onTap: sheet.expand,
          child: Opacity(
            opacity: scope.phase == KMorphPhase.strip ? 1 : 0,
            child: KFloatingBlock(
              borderRadius: KRadius.floating,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: sheet.expand,
                excludeFromSemantics: true,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: KMorphSheetState.stripHeight,
                  ),
                  child: strip,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
