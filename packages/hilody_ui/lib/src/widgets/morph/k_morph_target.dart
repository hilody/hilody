part of 'k_morph_sheet.dart';

/// The place the page of the enclosing [KMorphSheet] shrinks into: the
/// rectangle of [child], half its short side round. Adds nothing to [child].
class KMorphTarget extends StatefulWidget {
  const KMorphTarget({super.key, required this.child});

  final Widget child;

  @override
  State<KMorphTarget> createState() => _KMorphTargetState();
}

class _KMorphTargetState extends State<KMorphTarget> {
  KMorphSheetState? _sheet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheet = KMorphSheet.of(context).._target = this;
  }

  @override
  void dispose() {
    if (_sheet?._target == this) _sheet?._target = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
