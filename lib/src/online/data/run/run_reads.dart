import '../../../foundation/async/isolate_runner.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/home_answer.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/contract/stream_answer.dart';
import '../contract/detail_reader.dart';
import '../contract/genre_reader.dart';
import '../contract/home_reader.dart';
import '../contract/page_reader.dart';
import '../contract/resolve_reader.dart';
import '../contract/stream_reader.dart';

/// Output longer than this many characters is read off the UI isolate;
/// smaller output is cheaper inline than the isolate hand-off.
const onlineIsolateThreshold = 64 * 1024;

// These take only plain values, so what reaches the isolate is the output
// text, the declared scripts and the cursor: a closure made inside a client
// method would carry the whole client (database, ports), which an isolate
// cannot receive. Output over `onlineIsolateThreshold` is read off the UI
// isolate; smaller output is cheaper inline.

Future<PageRead> readSearchIn(IsolateRunner run, String json, String? next) =>
    json.length > onlineIsolateThreshold
    ? run(() => readSearchOutput(json, inputNext: next))
    : Future.value(readSearchOutput(json, inputNext: next));

Future<StreamRead> readStreamIn(IsolateRunner run, String json) =>
    json.length > onlineIsolateThreshold
    ? run(() => readStreamOutput(json))
    : Future.value(readStreamOutput(json));

Future<HomeRead> readHomeIn(
  IsolateRunner run,
  String json,
  DeclaredScripts scripts,
) => json.length > onlineIsolateThreshold
    ? run(() => readHomeOutput(json, scripts))
    : Future.value(readHomeOutput(json, scripts));

Future<PageRead> readPageIn(
  IsolateRunner run,
  String json,
  DeclaredScripts scripts,
  bool lazyAnswer,
  String? next,
) => json.length > onlineIsolateThreshold
    ? run(
        () => readPageOutput(
          json,
          scripts: scripts,
          lazyAnswer: lazyAnswer,
          inputNext: next,
        ),
      )
    : Future.value(
        readPageOutput(
          json,
          scripts: scripts,
          lazyAnswer: lazyAnswer,
          inputNext: next,
        ),
      );

Future<GenreListRead> readGenreListIn(
  IsolateRunner run,
  String json,
  DeclaredScripts scripts,
) => json.length > onlineIsolateThreshold
    ? run(() => readGenreListOutput(json, scripts))
    : Future.value(readGenreListOutput(json, scripts));

Future<DetailRead> readDetailIn(
  IsolateRunner run,
  String json,
  DeclaredScripts scripts,
  String? next, {
  String? albumId,
  String? albumTitle,
}) {
  DetailRead read() => readDetailOutput(
    json,
    scripts: scripts,
    inputNext: next,
    albumId: albumId,
    albumTitle: albumTitle,
  );
  return json.length > onlineIsolateThreshold
      ? run(read)
      : Future.value(read());
}

Future<OnlineCard> readResolveIn(IsolateRunner run, String json) =>
    json.length > onlineIsolateThreshold
    ? run(() => readResolveOutput(json))
    : Future.value(readResolveOutput(json));
