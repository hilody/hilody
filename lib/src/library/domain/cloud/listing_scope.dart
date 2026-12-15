bool inListing(String key, String locator) =>
    !locator.startsWith('/') &&
    !locator.split('/').any((s) => s == '..' || s == '.' || s.isEmpty) &&
    (key.isEmpty || locator.startsWith('$key/'));
