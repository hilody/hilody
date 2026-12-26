import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';

/// The "show in /" switch of a skill. It shows the value being written until
/// the list has it, so a second tap made meanwhile switches back.
class SkillSlashSwitch extends StatefulWidget {
  const SkillSlashSwitch({
    super.key,
    required this.value,
    required this.name,
    required this.onChanged,
  });

  final bool value;
  final String name;

  /// Must end only once the value is stored and the list [value] comes from
  /// has been read back, and must not throw: it reports its own failures.
  final Future<void> Function(bool show) onChanged;

  @override
  State<SkillSlashSwitch> createState() => _SkillSlashSwitchState();
}

class _SkillSlashSwitchState extends State<SkillSlashSwitch> {
  bool? _writing;
  int _writes = 0;

  Future<void> _toggle(bool show) async {
    setState(() => _writing = show);
    _writes++;
    await widget.onChanged(show);
    if (--_writes == 0 && mounted) setState(() => _writing = null);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: AppLocalizations.of(context).aiSetSkillSwitch(widget.name),
    child: KSwitch(
      value: _writing ?? widget.value,
      onChanged: (show) => unawaited(_toggle(show)),
    ),
  );
}
