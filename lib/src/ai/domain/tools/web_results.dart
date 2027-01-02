/// The reader of a web plugin's `web.search` answer. The answer is untrusted:
/// every string is cleaned and a broken item is dropped alone.
library;

import 'dart:convert';

import '../../../platform/domain/link_opener.dart';
import '../text/text_sanitizer.dart';
import 'web_search_port.dart';

const int maxWebAnswerBytes = 256 * 1024;
const int maxWebTitleRunes = 300;
const int maxWebUrlChars = 2048;
const int maxWebSnippetRunes = 1000;

/// The first [limit] usable results of [outputJson], one per address. Empty
/// when the service found nothing. Throws [FormatException] for an answer of
/// the wrong shape, over the size limit, or with items none of which can be
/// read; the message never quotes the answer.
List<WebResult> readWebResults(String outputJson, int limit) {
  // The length check first spares encoding an oversized answer.
  if (outputJson.length > maxWebAnswerBytes ||
      utf8.encode(outputJson).length > maxWebAnswerBytes) {
    throw const FormatException('web answer is too large');
  }
  final Object? data;
  try {
    data = jsonDecode(outputJson);
  } on FormatException {
    throw const FormatException('web answer is not JSON');
  }
  final list = data is Map<String, Object?> ? data['results'] : null;
  if (list is! List<Object?>) {
    throw const FormatException('web answer has no "results" array');
  }
  final results = <WebResult>[];
  final seen = <String>{};
  for (final item in list) {
    if (results.length >= limit) break;
    final result = _result(item);
    if (result != null && seen.add(result.url.split('#').first)) {
      results.add(result);
    }
  }
  if (list.isNotEmpty && results.isEmpty) {
    throw const FormatException('web answer has no usable result');
  }
  return results;
}

final _spaces = RegExp(r'\s+');

String _clean(String text) =>
    sanitizeText(text).replaceAll(_spaces, ' ').trim();

WebResult? _result(Object? item) {
  if (item is! Map<String, Object?>) return null;
  final title = item['title'];
  final url = item['url'];
  final snippet = item['snippet'];
  if (title is! String || url is! String || snippet is! String) return null;
  final cleanTitle = _clean(title);
  final address = _clean(url);
  if (cleanTitle.isEmpty || !_isWebAddress(address)) return null;
  return WebResult(
    title: clipRunes(cleanTitle, maxWebTitleRunes),
    url: address,
    snippet: clipRunes(_clean(snippet), maxWebSnippetRunes),
    date: _date(item['date']),
  );
}

bool _isWebAddress(String address) {
  if (address.length > maxWebUrlChars) return false;
  final uri = Uri.tryParse(address);
  // [isExternalLink] also lets `tg:` links through; a web page is never one.
  return uri != null && !uri.isScheme('tg') && isExternalLink(uri);
}

final _isoDay = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

String? _date(Object? raw) {
  if (raw is! String) return null;
  final match = _isoDay.firstMatch(raw);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final at = DateTime.utc(year, month, day);
  // DateTime rolls 02-30 over into March.
  final real = at.month == month && at.day == day;
  return real && year >= 1990 && year <= 2100 ? raw : null;
}
