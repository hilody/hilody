/// One source page of one install generation. A reinstall or an update of
/// the package changes the key, so a page never runs against another
/// package's scripts.
typedef BrowseKey = ({String installId, int installedAt, String packageSha256});
