import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One skill import or export at a time: a second tap does nothing.
class SkillFileGate {
  bool busy = false;
}

final skillFileGateProvider = Provider<SkillFileGate>((ref) => SkillFileGate());
