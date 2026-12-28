/// Sign-ins whose new session may still be alive at the service, keyed by the
/// `auth` map that was handed in. The app sets it before its answer; the page
/// that handed the map in reads it. Here because both can import this package.
final Expando<bool> sessionMayRemain = Expando('sessionMayRemain');
