import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Sources an extension lists apart from the other music sources, under a
/// third chip named [label] in the two sheets that pick a source.
typedef SourceGroup = ({
  String Function(BuildContext context) label,
  Set<String> installIds,
});

/// Null by default; an extension overrides it. No install of the group among
/// the listed sources means no chip.
final sourceGroupProvider = Provider<SourceGroup?>((ref) => null);
