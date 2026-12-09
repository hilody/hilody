/// Items on one Home shelf.
const homeShelfLimit = 20;

/// Items a see-all page holds at most: one constant for the id list, the
/// count in the header and what play / shuffle start.
const homeSeeAllCap = 100;

/// Rows (or cards) a see-all page loads per step while it scrolls.
const homeSeeAllPage = 50;

/// How many of the newest played songs the album and artist shelves look at.
/// One window, no fallback read: a long history never makes the read longer.
const homeRecencyCap = 5000;
