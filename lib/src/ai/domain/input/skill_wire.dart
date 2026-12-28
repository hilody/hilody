import '../conversation/parts.dart';
import '../skills/ai_skill.dart';
import '../text/text_sanitizer.dart';
import 'history_turns.dart';

/// What a user turn's skill adds in front of its words. With [boundary] (the
/// latest turn) the whole block between markers carrying it; without (older
/// turns), or when there is no content, one line naming the skill.
/// [toolNames] are the tools of the request when the skill narrows them (else
/// null): the block ends by naming them, so the model does not claim others.
List<Map<String, Object?>> skillWireParts(
  SkillPart skill, {
  String? boundary,
  List<String>? toolNames,
}) {
  final name = clipRunes(
    sanitizeText(skill.name).replaceAll(RegExp(r'["<>\]]'), ''),
    skillNameMaxChars,
  );
  if (boundary == null || skill.content.isEmpty) {
    return [_text('[Skill "$name" was used for this message]')];
  }
  return [
    _text('<skill-$boundary name="$name">'),
    ...wireParts([
      for (final p in skill.content)
        if (p is TextPart) TextPart(_skillSafe(p.text)) else p,
    ]),
    if (toolNames != null)
      _text(
        'Tools for this message: '
        '${toolNames.isEmpty ? 'none' : toolNames.join(', ')}. '
        'No other tool can run; if something needs one, say it is not '
        'available.',
      ),
    _text('</skill-$boundary>'),
  ];
}

Map<String, Object?> _text(String text) => {'type': 'text', 'text': text};

/// Skill text can neither fake a data fence nor a skill marker.
String _skillSafe(String text) => fenceSafe(text).replaceAllMapped(
  RegExp('<(/?)skill-', caseSensitive: false),
  (m) => '<${m[1]} skill-',
);
