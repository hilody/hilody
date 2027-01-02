import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sources an extension lists apart from the other music sources, under a
/// third chip named [label] in the two sheets that pick a source. Each install
/// id comes with the address what is typed goes to, in place of the plugin's
/// site; null keeps that.
typedef SourceGroup = ({
  String Function(BuildContext context) label,
  Map<String, String?> installs,
});

/// Null by default; an extension overrides it. No install of the group among
/// the listed sources means no chip.
final sourceGroupProvider = Provider<SourceGroup?>((ref) => null);
