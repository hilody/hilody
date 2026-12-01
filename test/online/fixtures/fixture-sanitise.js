'use strict';
// Makes a recorded output safe to commit (the repo is public). The guard then
// proves nothing sensitive is left.
const { KEY_PARAM_RE } = require('./fixture-guard');

const URL_KEYS = new Set(['url', 'artworkUrl', 'webUrl']);
// Analytics / share-tracking parameters: opaque per-visitor ids, never needed.
const TRACKING = /^(search_id|spm_id_from|from_spmid|vd_source|share_source|share_medium|share_plat|share_session_id|mibextid|fbclid|gclid|utm_.*)$/i;
// Links and e-mail addresses inside free text (profile, contact data).
const LINK = /https?:\/\/\S+/gi;
const EMAIL = /[a-z0-9._%+-]+@[a-z0-9-]+(?:\.[a-z0-9-]+)+/gi;

/** A URL without tracking parameters (unchanged when it has none). */
function dropTracking(text) {
  let u;
  try { u = new URL(text); } catch { return text; }
  const names = [...u.searchParams.keys()].filter((k) => TRACKING.test(k));
  if (!names.length) return text;
  names.forEach((k) => u.searchParams.delete(k));
  return u.toString();
}

/** Scheme, host and path kept; the query becomes fixture=1; no fragment. */
function stripQuery(text, mapHost = (h) => h) {
  let u;
  try { u = new URL(text); } catch { return text; }
  return `${u.protocol}//${mapHost(u.host)}${u.pathname}?fixture=1`;
}

/** The stream answer: its url always loses the query (signed, carries the IP). */
function sanitiseStream(data) {
  const host = (h) => (/\.googlevideo\.com$/.test(h.replace(/:\d+$/, '')) ? 'rr1---sn-fixture.googlevideo.com' : h);
  return { ...data, url: stripQuery(data.url, host) };
}

/**
 * Browse output: a url / artworkUrl / webUrl keeps its query unless it holds a
 * key-shaped parameter (tracking parameters are dropped); links and e-mail addresses leave descriptions / subtitles; every `next` becomes next-fixture-<n> (opaque tokens
 * can carry visitor data).
 */
function sanitiseBrowse(data) {
  let n = 0;
  const walk = (node) => {
    if (Array.isArray(node)) return node.map(walk);
    if (!node || typeof node !== 'object') return node;
    const out = {};
    for (const [k, v] of Object.entries(node)) {
      if (k === 'next' && ((typeof v === 'string' && v) || typeof v === 'number')) out[k] = `next-fixture-${++n}`;
      else if (URL_KEYS.has(k) && typeof v === 'string') {
        out[k] = KEY_PARAM_RE.test(v) ? stripQuery(v) : dropTracking(v);
      } else if (typeof v === 'string' && /^(description|subtitle)$/.test(k)) {
        out[k] = v.replace(LINK, '').replace(EMAIL, '').trim();
      } else out[k] = walk(v);
    }
    return out;
  };
  return walk(data);
}

module.exports = { sanitiseStream, sanitiseBrowse };
