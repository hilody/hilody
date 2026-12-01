'use strict';
// Which ids and urls the browse chain feeds to album / playlist / artist /
// related / resolve, per plugin.

/** The cards of an output: entries of `items` / `tracks`, also inside `sections`. */
function collectCards(data, out = []) {
  if (Array.isArray(data)) data.forEach((v) => collectCards(v, out));
  else if (data && typeof data === 'object') {
    for (const key of ['items', 'tracks']) {
      for (const c of Array.isArray(data[key]) ? data[key] : []) {
        if (c && typeof c.id === 'string' && c.id && typeof c.title === 'string') out.push(c);
      }
    }
    collectCards(data.sections, out);
  }
  return out;
}

const kindOf = (c) => c.kind || 'track';
const firstOf = (cards, kind) => cards.find((c) => kindOf(c) === kind);

// Plugins whose search returns uploads of private people: their artist, track
// and resolve samples come from a public artist (the recorder's `artist`
// argument), in this order: an `artist` card, a track whose artist text is
// that artist. `artist` and `resolve` take only that artist's cards (else the
// step is skipped and the run fails); `stream` and `related` may fall back to
// the next track. Other plugins take the first track.
const PUBLIC_ARTIST_FIRST = new Set(['soundcloud']);

const artistText = (c) => String(c.artist || ((c.artists || [])[0] || {}).title || (kindOf(c) === 'artist' ? c.title : '') || '').trim().toLowerCase();
const sameArtist = (c, artist) => !!artist && artistText(c) === artist.trim().toLowerCase();

/** Track cards in sampling order: the public artist's first where it applies. */
function trackCandidates(slug, cards, artist) {
  const tracks = cards.filter((c) => kindOf(c) === 'track');
  if (!PUBLIC_ARTIST_FIRST.has(slug)) return tracks;
  return [...tracks.filter((c) => sameArtist(c, artist)), ...tracks.filter((c) => !sameArtist(c, artist))];
}

/** The track card the chain samples from. */
const pickTrack = (slug, cards, artist) => trackCandidates(slug, cards, artist)[0];

/** Bilibili ids carry `?p=<n>`; archive ids are `<identifier>:<file>`. */
const bvId = (id) => String(id).split('?')[0];
const archiveId = (id) => String(id).split(':')[0];

/**
 * The ids of one slug, from cards of that kind in home and search, else
 * derived from a track card. Missing ones are null (the step prints
 * skipped:no-id).
 */
function pickIds(slug, cards, artist) {
  // Public-artist slugs derive artist / album ids only from that artist's track.
  const track = PUBLIC_ARTIST_FIRST.has(slug)
    ? trackCandidates(slug, cards, artist).find((c) => sameArtist(c, artist))
    : pickTrack(slug, cards, artist);
  const ids = { track: track ? track.id : null };
  const own = (kind) => (firstOf(cards, kind) || {}).id || null;
  ids.album = own('album');
  ids.playlist = own('playlist');
  ids.artist = PUBLIC_ARTIST_FIRST.has(slug) ? (cards.find((c) => kindOf(c) === 'artist' && sameArtist(c, artist)) || {}).id || null : own('artist');
  if (slug === 'archive-source' && track) {
    ids.album = ids.album || archiveId(track.id);
    ids.playlist = ids.playlist || archiveId(track.id);
    ids.artist = ids.artist || track.artist || null;
  } else if (slug === 'bilibili' && track) {
    ids.album = ids.album || bvId(track.id);
    ids.playlist = ids.playlist || bvId(track.id);
    ids.artist = ids.artist || ((track.artists || [])[0] || {}).id || null;
  } else if (['soundcloud', 'audius', 'zingmp3-source'].includes(slug)) {
    // These plugins answer albums through playlist cards.
    ids.album = ids.album || ids.playlist;
  }
  if (track) {
    ids.artist = ids.artist || ((track.artists || [])[0] || {}).id || null;
    ids.album = ids.album || ((track.albums || [])[0] || {}).id || null;
  }
  return ids;
}

/**
 * The https web link of a track card the plugin's manifest regexp accepts: the
 * sampled track first, else the first track card with such a link.
 */
function pickResolveUrl(slug, cards, regexp, artist) {
  const re = new RegExp(regexp);
  const ok = (c) => typeof c.webUrl === 'string' && c.webUrl.startsWith('https://') && re.test(c.webUrl);
  const sampled = pickTrack(slug, cards, artist);
  // Public-artist slugs never fall back to another uploader's track.
  const any = PUBLIC_ARTIST_FIRST.has(slug) ? undefined : cards.find((c) => kindOf(c) === 'track' && ok(c));
  const card = sampled && ok(sampled) && (!PUBLIC_ARTIST_FIRST.has(slug) || sameArtist(sampled, artist)) ? sampled : any;
  return card ? card.webUrl : null;
}

/** A genre list the contract reads: an array with a string `input` entry. */
function firstGenreInput(list) {
  if (!Array.isArray(list)) return null;
  const entry = list.find((e) => e && typeof e.input === 'string' && e.input);
  return entry ? entry.input : null;
}

module.exports = { PUBLIC_ARTIST_FIRST, sameArtist, collectCards, trackCandidates, pickTrack, pickIds, pickResolveUrl, firstGenreInput };
