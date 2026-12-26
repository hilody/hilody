import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The bulb tile of a repository skill.
class SkillTile extends StatelessWidget {
  const SkillTile({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: KSpace.x9,
      height: KSpace.x9,
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: KRadius.sm,
      ),
      child: Icon(KIcons.skill, color: scheme.onTertiaryContainer),
    );
  }
}
