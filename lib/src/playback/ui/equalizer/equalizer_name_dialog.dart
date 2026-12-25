import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/equalizer.dart';
import 'equalizer_labels.dart';

/// Asks for a preset name; null when cancelled. The name cannot be empty, one
/// of [others] or of the built-in ones.
Future<String?> askEqualizerName(
  BuildContext context, {
  required String title,
  required List<EqualizerUserPreset> others,
  String initial = '',
}) => showKDialog<String>(
  context,
  builder: (_) => _NameDialog(title: title, others: others, initial: initial),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.others,
    required this.initial,
  });

  final String title;
  final List<EqualizerUserPreset> others;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  EqualizerNameProblem? _problem(AppLocalizations l10n) {
    final problem = equalizerNameProblem(_name.text, widget.others);
    if (problem != null) return problem;
    final lower = _name.text.trim().toLowerCase();
    return EqualizerPreset.values.any(
          (p) => equalizerPresetName(l10n, p).toLowerCase() == lower,
        )
        ? EqualizerNameProblem.taken
        : null;
  }

  void _save() {
    if (_problem(AppLocalizations.of(context)) != null) return;
    Navigator.of(context).pop(_name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final problem = _problem(l10n);
    return KInputDialog(
      title: Text(widget.title),
      content: KTextFieldRow(
        label: l10n.playbackEqName,
        controller: _name,
        maxLength: equalizerPresetNameMax,
        autofocus: true,
        error: problem == EqualizerNameProblem.taken
            ? l10n.playbackEqNameTaken
            : null,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: problem == null ? _save : null,
          child: Text(l10n.playbackEqSave),
        ),
      ],
    );
  }
}
