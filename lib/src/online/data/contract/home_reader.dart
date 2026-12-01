import '../../../plugins/domain/package/text_clean.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/home_answer.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/read_notes.dart';
import 'output_json.dart';
import 'page_reader.dart';
import 'script_ref_reader.dart';

/// Reads the output of `home`: an array of tabs `{title, script, input?}`,
/// or a page object. Throws [OnlineOutputException] for any other shape or
/// when no tab is usable.
HomeRead readHomeOutput(String json, DeclaredScripts scripts) {
  final data = decodeOutput(json);
  if (data is Map) {
    final read = readPageMap(
      data,
      scripts: scripts,
      nestedCalls: true,
      searchExtras: false,
    );
    return HomeRead(HomePage(read.page), read.notes, read.dropped);
  }
  if (data is! List) {
    throw const OnlineOutputException(
      'home output must be an object or an array',
    );
  }
  final notes = ReadNotes();
  final tabs = <OnlineTab>[];
  final walk = data.length < maxTabs * maxRawWalk
      ? data.length
      : maxTabs * maxRawWalk;
  var over = 0;
  for (var i = 0; i < walk; i++) {
    final where = 'tab #${i + 1}';
    final raw = data[i];
    if (raw is! Map) {
      notes.add('$where: must be an object');
      continue;
    }
    final rawTitle = raw['title'];
    final title = rawTitle is String ? cleanText(rawTitle) : '';
    if (title.isEmpty || title.runes.length > maxTabTitleRunes) {
      notes.add('$where: title must be 1 to $maxTabTitleRunes characters');
      continue;
    }
    final call = readScriptCall(raw, scripts, notes, where);
    if (call == null) continue;
    if (tabs.length >= maxTabs) {
      over++;
    } else {
      tabs.add(OnlineTab(title: title, call: call));
    }
  }
  if (over > 0) notes.add('$over tabs over the limit of $maxTabs');
  if (walk < data.length) {
    notes.add('${data.length - walk} tab entries not read');
  }
  if (tabs.isEmpty) throw const OnlineOutputException('home has no usable tab');
  return HomeRead(
    HomeTabs(List.unmodifiable(tabs)),
    notes.texts,
    notes.dropped,
  );
}
