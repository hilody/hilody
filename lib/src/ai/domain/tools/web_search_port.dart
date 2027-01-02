/// One page a web search found.
class WebResult {
  const WebResult({
    required this.title,
    required this.url,
    required this.snippet,
    this.date,
  });

  final String title;

  /// An `https` or `http` address without user info.
  final String url;

  /// May be empty.
  final String snippet;

  /// `YYYY-MM-DD`, when the service gave a real one.
  final String? date;

  @override
  bool operator ==(Object other) =>
      other is WebResult &&
      other.title == title &&
      other.url == url &&
      other.snippet == snippet &&
      other.date == date;

  @override
  int get hashCode => Object.hash(title, url, snippet, date);

  @override
  String toString() => 'WebResult($url)';
}
