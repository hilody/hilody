import '../../../plugins/domain/package/text_clean.dart';
import '../../domain/contract/contract_limits.dart';
import '../../domain/contract/declared_scripts.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_detail.dart';
import '../../domain/contract/online_output_exception.dart';
import '../../domain/contract/read_notes.dart';
import 'card_reader.dart';
import 'output_json.dart';
import 'section_reader.dart';

final _manyNewlines = RegExp(r'\n{3,}');

/// Reads the output of `album`, `playlist` or `artist`: `{info, tracks,
/// sections, next}` or the flat `{title, ..., items, next}`. A page read with
/// an input [inputNext] has no header and ignores `info`. Throws
/// [OnlineOutputException] for a wrong shape or a first page without a title.
DetailRead readDetailOutput(
  String json, {
  required DeclaredScripts scripts,
  String? inputNext,
  String? albumId,
  String? albumTitle,
}) {
  final data = decodeOutput(json);
  if (data is! Map) {
    throw const OnlineOutputException('detail output must be an object');
  }
  final notes = ReadNotes();
  DetailHeader? header;
  if (inputNext == null) {
    final info = data['info'];
    if (info != null && info is! Map) {
      throw const OnlineOutputException('info must be an object');
    }
    header = _readHeader((info as Map?) ?? data, notes);
  }
  final rawTracks = data['tracks'] ?? data['items'];
  if (rawTracks != null && rawTracks is! List) {
    throw const OnlineOutputException('tracks must be an array');
  }
  final rawSections = data['sections'];
  if (rawSections != null && rawSections is! List) {
    throw const OnlineOutputException('sections must be an array');
  }
  final rawNext = data['next'];
  if (rawNext != null && rawNext is! String) {
    throw const OnlineOutputException('next must be a string or null');
  }

  // Only the album's own tracks belong to it. Sections can recommend
  // other releases, and continuation pages have no header.
  final title = header?.title ?? albumTitle;
  final tracks = _readTracks(
    (rawTracks as List?) ?? const [],
    notes,
    albumId != null && title != null ? CardRef(id: albumId, name: title) : null,
  );
  final sections = readSections(
    ((rawSections as List?) ?? const []).cast<Object?>(),
    scripts: scripts,
    nestedCalls: true,
    searchExtras: false,
    budget: CardBudget(),
    notes: notes,
  );
  String? next = rawNext as String?;
  if (next != null && tokenBytes(next) > maxTokenBytes) {
    notes.add('next is larger than $maxTokenBytes bytes');
    next = null;
  }
  if (next != null && (next.isEmpty || next == inputNext)) next = null;

  return DetailRead(
    OnlineDetail(
      header: header,
      tracks: List.unmodifiable(tracks),
      sections: List.unmodifiable(sections),
      next: next,
    ),
    notes.texts,
    notes.dropped,
  );
}

List<OnlineCard> _readTracks(
  List<Object?> raw,
  ReadNotes notes,
  CardRef? album,
) {
  final tracks = <OnlineCard>[];
  final seen = <String>{};
  const cap = maxDetailTracks * maxRawWalk;
  final walk = raw.length < cap ? raw.length : cap;
  var over = 0;
  for (var i = 0; i < walk; i++) {
    final (card, problem) = readCard(raw[i], fallbackAlbum: album);
    if (card == null) {
      notes.add('track #${i + 1}: $problem');
    } else if (card.kind != OnlineCardKind.track) {
      notes.add('track #${i + 1}: not a track');
    } else if (!seen.add(card.id)) {
      notes.add('track #${i + 1}: repeated id');
    } else if (tracks.length >= maxDetailTracks) {
      over++;
    } else {
      tracks.add(card);
    }
  }
  if (over > 0) notes.add('$over tracks over the limit of $maxDetailTracks');
  if (walk < raw.length) {
    notes.add('${raw.length - walk} entries not read');
  }
  return tracks;
}

DetailHeader _readHeader(Map<Object?, Object?> raw, ReadNotes notes) {
  final title = cleanedText(raw['title'], maxTitleRunes);
  if (title == null) {
    throw const OnlineOutputException('detail title is not valid');
  }
  var artists = readCardArtists(raw['artists']);
  final artist = cleanedText(raw['artist'], maxArtistRunes);
  if (artists.isEmpty && artist != null) artists = [CardRef(name: artist)];
  return DetailHeader(
    title: title,
    subtitle: cleanedText(raw['subtitle'], maxSubtitleRunes),
    artists: artists,
    artworkUrl: artworkLink(raw['artworkUrl']),
    webUrl: httpsLink(raw['webUrl']),
    description: _readDescription(raw['description'], notes),
    year: _whole(raw['year'], minYear, maxYear),
    trackCount: _whole(raw['trackCount'], 0, maxTrackCount),
  );
}

/// An integer (a whole double counts) from [min] to [max], else null.
int? _whole(Object? value, int min, int max) {
  final int number;
  if (value is int) {
    number = value;
  } else if (value is double && value.isFinite && value == value.truncate()) {
    if (value.abs() > max) return null;
    number = value.toInt();
  } else {
    return null;
  }
  return number >= min && number <= max ? number : null;
}

String? _readDescription(Object? value, ReadNotes notes) {
  if (value is! String) return null;
  final lines = value
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((l) => cleanText(l));
  var text = lines.join('\n').replaceAll(_manyNewlines, '\n\n').trim();
  if (text.isEmpty) return null;
  if (text.runes.length > maxDescriptionRunes) {
    notes.add('description is longer than $maxDescriptionRunes characters');
    text = String.fromCharCodes(text.runes.take(maxDescriptionRunes)).trim();
  }
  return text;
}
