/// The site of a plugin's [webPage], without the page's own `www.` / `m.`
/// unless only a top-level label would be left.
String siteOf(Uri webPage) {
  final host = webPage.host.toLowerCase();
  final bare = host.replaceFirst(RegExp(r'^(www|m)\.'), '');
  return bare.contains('.') ? bare : host;
}
