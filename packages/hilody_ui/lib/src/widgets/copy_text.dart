import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_snack_bar.dart';

/// Puts [text] on the clipboard. Shows [done] when it is there, [failed] when
/// the system refused; a null message shows nothing. True when it was copied.
/// The text itself is never reported.
Future<bool> copyText(
  BuildContext context,
  String text, {
  String? done,
  String? failed,
}) async {
  var copied = true;
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } on Object catch (error, stack) {
    copied = false;
    FlutterError.reportError(
      FlutterErrorDetails(
        // The type only: an error message may quote the text.
        exception: 'clipboard refused: ${error.runtimeType}',
        stack: stack,
        library: 'hilody_ui',
        context: ErrorDescription('while copying text'),
      ),
    );
  }
  final message = copied ? done : failed;
  if (message != null && context.mounted) showAppSnackBar(context, message);
  return copied;
}
