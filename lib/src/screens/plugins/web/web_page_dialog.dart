import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/web_view.dart';

/// The answer to a page's dialog, and whether the user asked for no more.
typedef WebPageDialogResult = ({WebDialogAnswer answer, bool block});

/// `alert` / `confirm` / `prompt` of a page, titled with the host that asks.
class WebPageDialog extends StatefulWidget {
  const WebPageDialog({
    super.key,
    required this.dialog,
    required this.canBlock,
  });

  final WebDialog dialog;

  /// The page has asked often enough that the user may stop it.
  final bool canBlock;

  @override
  State<WebPageDialog> createState() => _WebPageDialogState();
}

class _WebPageDialogState extends State<WebPageDialog> {
  /// A page can send a text long enough to stall the frame that lays it out.
  static const _maxMessage = 2000;

  late final _input = TextEditingController(text: widget.dialog.defaultValue);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _answer({required bool confirmed, bool block = false}) {
    final prompt = widget.dialog.kind == WebDialogKind.prompt;
    Navigator.of(context).pop<WebPageDialogResult>((
      answer: (
        confirmed: confirmed,
        value: prompt && confirmed ? _input.text : null,
      ),
      block: block,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final kind = widget.dialog.kind;
    final alert = kind == WebDialogKind.alert;
    final message = widget.dialog.message;
    // reuse-ok: raw-alert-dialog: a web page's prompt; KFormDialog would add a close button and another title style
    return AlertDialog(
      scrollable: true,
      title: Text(widget.dialog.host),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: KSpace.x3,
        children: [
          Text(
            message.length > _maxMessage
                ? '${message.characters.take(_maxMessage)}…'
                : message,
          ),
          if (kind == WebDialogKind.prompt)
            // reuse-ok: raw-text-field: a page's prompt has no label or hint, and KTextFieldRow requires one
            TextField(
              controller: _input,
              autofocus: true,
              onSubmitted: (_) => _answer(confirmed: true),
            ),
        ],
      ),
      actions: [
        if (widget.canBlock)
          TextButton(
            onPressed: () => _answer(confirmed: false, block: true),
            child: Text(l10n.pluginsWebDialogBlock),
          ),
        if (!alert)
          TextButton(
            onPressed: () => _answer(confirmed: false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        FilledButton(
          onPressed: () => _answer(confirmed: true),
          child: Text(
            alert ? l10n.pluginsWebDialogClose : l10n.pluginsWebDialogAccept,
          ),
        ),
      ],
    );
  }
}
