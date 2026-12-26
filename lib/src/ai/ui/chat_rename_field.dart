import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';

/// A conversation's name as an input, renamed in place: Enter saves, Esc
/// cancels. The name opens selected, so typing replaces it.
class ChatRenameField extends StatefulWidget {
  const ChatRenameField({
    super.key,
    required this.initial,
    required this.onCancel,
    required this.onSubmitted,
    this.onChanged,
    this.style,
  });

  final String initial;
  final VoidCallback onCancel;
  final ValueChanged<String> onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextStyle? style;

  @override
  State<ChatRenameField> createState() => _ChatRenameFieldState();
}

class _ChatRenameFieldState extends State<ChatRenameField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initial.length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KFieldEscape(
    controller: _controller,
    onEscape: widget.onCancel,
    // reuse-ok: raw-text-field: renames in place, in the title's own text style
    child: TextField(
      controller: _controller,
      autofocus: true,
      maxLines: 1,
      style: widget.style,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        isDense: true,
        hintText: AppLocalizations.of(context).aiChatRenameField,
      ),
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
    ),
  );
}
