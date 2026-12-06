final _linkStart = RegExp(r'^https?://', caseSensitive: false);

/// Whether the field text is a pasted link (starts with `http://` or
/// `https://` after trimming). Only the shape: whether any source can open
/// it is decided later, by the link page.
bool isPastedLinkText(String text) => _linkStart.hasMatch(text.trim());
