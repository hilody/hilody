import 'package:flutter/services.dart' show KeyEvent;
import 'package:flutter/widgets.dart';

/// "Leave this page" asked by a page that used up its own Esc (an empty search
/// field). The shell that keeps the history answers it; [event] is the press,
/// so it does one thing (`KEscClaim`). Without an answer the page pops itself.
class KBackIntent extends Intent {
  const KBackIntent(this.event);

  final KeyEvent event;
}
