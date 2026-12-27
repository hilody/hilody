part of 'k_morph_sheet.dart';

/// The place of the strip of the enclosing [KMorphSheet]: draws its `strip`,
/// opens the page on a tap or a pull up. Nothing when there is no strip. While
/// the page is up it keeps its room and its finger but is not painted.
class KMorphStrip extends StatefulWidget {
  const KMorphStrip({super.key});

  @override
  State<KMorphStrip> createState() => _KMorphStripState();
}

class _KMorphStripState extends State<KMorphStrip> {
  KMorphSheetState? _sheet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheet = KMorphSheet.of(context).._stripState = this;
  }

  @override
  void dispose() {
    if (_sheet?._stripState == this) _sheet?._stripState = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_KMorphScope>()!;
    final strip = scope.strip;
    if (strip == null) return const SizedBox.shrink();
    final sheet = scope.state;
    return KPullArea(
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
    );
  }
}
