#!/usr/bin/env node
// Records plugin outputs live and writes sanitised fixtures. Not run by CI.
//
//   node record-fixtures.js <plugins-clone> <out-dir> --ip <addr> [--ip <addr>]
//                           [--only <slug>] [--f0]
//   node record-fixtures.js --check <dir> --ip <addr> [--ip <addr>] [--plugins <clone>]
//
// --ip (required, repeatable) is the recorder's own public address(es): any
// fixture holding one is refused. --check only runs the leak guard over every
// committed *.json (no network). --f0 also re-records the first fixtures
// (audius, jamendo, youtube search / stream / autocomplete).
'use strict';
const fs = require('fs');
const path = require('path');
const { guard } = require('./fixture-guard');
const { sanitiseStream, sanitiseBrowse } = require('./fixture-sanitise');
const chain = require('./fixture-chain');
const { parseArgs, usage, configValues, manifest, runCheck } = require('./fixture-cli');

// The app runtime's limits (MAX_FETCH_SENDS, run timeout); cacheStorage is off
// like in the app.
const SAMPLE_ARTIST = 'The Weeknd'; // the artist of the sample query
const limits = { maxSends: 10, deadlineSec: 20, disableCacheStorage: true };
const FIRST_SLUGS = ['audius', 'jamendo', 'youtube'];
const NEW_SLUGS = ['bilibili', 'soundcloud', 'zingmp3-source'];

const args = parseArgs(process.argv.slice(2));
if (!args.ips.length || args.ips.some((ip) => !ip || ip.startsWith('--'))) usage('--ip is required');
if (args.check) runCheck(args);
const [clone, outDir] = args.pos;
if (!clone || !outDir) usage('missing <plugins-clone> <out-dir>');
const { runScript } = require(path.join(clone, 'tools', 'harness', 'source_harness.js'));

/** One run; never throws. */
function run(slug, script, input, storage) {
  try {
    const r = runScript(`${script}.js`, input, { pluginSlug: slug, initialStorage: storage, ...limits });
    const result = r.result || {};
    return {
      status: result.status === 'ok' ? 'ok' : result.status || 'error',
      data: result.status === 'ok' ? result.data : null,
      message: result.status === 'ok' ? '' : String(result.message || result.error || '').slice(0, 120),
      sends: r.metrics.sends, ms: r.metrics.durationMs, storage: r.storage || storage,
    };
  } catch (e) {
    return { status: `exception:${String(e.message).slice(0, 60)}`, data: null, sends: 0, ms: 0, storage };
  }
}

let refused = false;
let anyFailed = false;
let written = 0;
/** Cold then warm; the warm output is written. Returns {data, storage}. */
function step(ctx, name, script, input, file = script) {
  const cold = run(ctx.slug, script, input, {});
  const warm = run(ctx.slug, script, input, cold.status === 'ok' && !ctx.storage ? cold.storage : ctx.storage || {});
  ctx.seen.push(cold.storage, warm.storage);
  console.log(`${ctx.slug} ${name} cold:${cold.status}/${cold.sends} warm:${warm.status}/${warm.sends} ${warm.ms}`);
  if (warm.status !== 'ok') { anyFailed = true; return { data: null }; }
  ctx.storage = warm.storage;
  const data = script === 'stream' ? sanitiseStream(warm.data) : sanitiseBrowse(warm.data);
  const text = JSON.stringify(data, null, 2) + '\n';
  const storage = Object.fromEntries(ctx.seen.flatMap((s, i) => Object.entries(s).map(([k, v]) => [`${i}:${k}`, v])));
  const problems = guard(text, { storage, config: ctx.config, ips: args.ips });
  if (problems.length) {
    console.error(`REFUSED ${ctx.slug} ${file}: ${problems.join('; ')}`);
    refused = true;
    return { data };
  }
  const target = path.join(outDir, ctx.slug, `${file}.json`);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.writeFileSync(target, text);
  written++;
  return { data };
}

const skip = (ctx, name, why) => console.log(`${ctx.slug} ${name} skipped:${why}`);
function browseChain(ctx, cards, regexp) {
  const home = step(ctx, 'home', 'home', {});
  const all = [...cards, ...chain.collectCards(home.data)];
  const ids = chain.pickIds(ctx.slug, all, SAMPLE_ARTIST);
  const list = step(ctx, 'genre-list', 'genre', {}, 'genre-list');
  const input = chain.firstGenreInput(list.data);
  if (input) step(ctx, 'genre-page', 'genre', { input }, 'genre-page');
  else skip(ctx, 'genre-page', 'no-genre-input');
  const publicOnly = chain.PUBLIC_ARTIST_FIRST.has(ctx.slug);
  for (const kind of ['album', 'playlist', 'artist']) {
    if (ids[kind]) step(ctx, kind, kind, { id: ids[kind] });
    else if (kind === 'artist' && publicOnly) { skip(ctx, kind, 'no-public-artist'); anyFailed = true; }
    else skip(ctx, kind, 'no-id');
  }
  // The first sampled track whose related list is not empty (live lists can be).
  const failures = [];
  const candidates = chain.trackCandidates(ctx.slug, all, SAMPLE_ARTIST).slice(0, 5);
  const related = candidates.find((c) => {
    const r = run(ctx.slug, 'related', { id: c.id }, {});
    if (r.status !== 'ok') failures.push(`${r.status}${r.message ? ` ${r.message}` : ''}`);
    return r.status === 'ok' && chain.collectCards(r.data).length > 0;
  });
  if (related) step(ctx, 'related', 'related', { id: related.id });
  else if (failures.length === candidates.length && failures.length) {
    skip(ctx, 'related', `error:${failures[0]}`);
    anyFailed = true;
  } else skip(ctx, 'related', candidates.length ? 'empty' : 'no-id');
  const url = chain.pickResolveUrl(ctx.slug, all, regexp, SAMPLE_ARTIST);
  if (url) step(ctx, 'resolve', 'resolve', { url });
  else if (publicOnly) { skip(ctx, 'resolve', 'no-public-artist'); anyFailed = true; }
  else skip(ctx, 'resolve', 'no-url');
}

/** The first 10 track cards of the search: how many answer a progressive file. */
function progressiveCheck(ctx, searchData) {
  const tracks = chain.collectCards(searchData).filter((c) => (c.kind || 'track') === 'track').slice(0, 10);
  const seen = {};
  let progressive = 0;
  for (const card of tracks) {
    const r = run(ctx.slug, 'stream', { id: card.id }, ctx.storage || {});
    // A failed run keeps its message (status text) so the cause is recorded.
    const mime = r.status === 'ok' ? String(r.data.mimeType) : `error:${r.status}${r.message ? ` ${r.message}` : ''}`;
    seen[mime] = (seen[mime] || 0) + 1;
    if (r.status === 'ok' && !/mpegurl|m3u8/i.test(mime)) progressive++;
  }
  console.log(`${ctx.slug} progressive ${progressive} / ${tracks.length} ${JSON.stringify(seen)}`);
}

function recordSlug(slug, { withBasics, withBrowse }) {
  const m = manifest(clone, slug);
  const ctx = { slug, storage: null, seen: [], config: configValues(clone, slug) };
  // Browse-only slugs take their cards from the committed search fixture.
  const searchFile = path.join(outDir, slug, 'search.json');
  let cards = !withBasics && fs.existsSync(searchFile)
    ? chain.collectCards(JSON.parse(fs.readFileSync(searchFile, 'utf8'))) : [];
  if (withBasics) {
    const search = step(ctx, 'search', 'search', { query: 'Blinding Lights' });
    if (!search.data) return false;
    cards = chain.collectCards(search.data);
    // The first candidate that answers a stream (some tracks are preview-only).
    const failures = [];
    const candidates = chain.trackCandidates(slug, cards, SAMPLE_ARTIST).slice(0, 5);
    const track = candidates.find((c) => {
      const r = run(slug, 'stream', { id: c.id }, {});
      if (r.status !== 'ok') failures.push(`${r.status}${r.message ? ` ${r.message}` : ''}`);
      return r.status === 'ok';
    });
    if (track) step(ctx, 'stream', 'stream', { id: track.id });
    else if (failures.length) { skip(ctx, 'stream', `error:${failures[0]}`); anyFailed = true; }
    else skip(ctx, 'stream', 'no-id');
    step(ctx, 'autocomplete', 'autocomplete', { query: 'blinding' });
    if (slug === 'soundcloud') progressiveCheck(ctx, search.data);
  }
  if (withBrowse) browseChain(ctx, cards, m.metadata.regexp);
  return true;
}

const wanted = (slug) => !args.only || args.only === slug;
if (args.f0) for (const slug of FIRST_SLUGS.filter(wanted)) recordSlug(slug, { withBasics: true, withBrowse: false });
for (const slug of ['audius', 'jamendo'].filter(wanted)) recordSlug(slug, { withBasics: false, withBrowse: true });
let zingOk = true;
for (const slug of NEW_SLUGS.filter(wanted)) {
  const ok = recordSlug(slug, { withBasics: true, withBrowse: true });
  if (!ok && slug === 'zingmp3-source') zingOk = false;
}
if (!zingOk && wanted('archive-source')) {
  console.log('zingmp3-source search failed live: falling back to archive-source');
  recordSlug('archive-source', { withBasics: true, withBrowse: true });
}
if (args.only === 'archive-source') recordSlug('archive-source', { withBasics: true, withBrowse: true });
if (anyFailed) console.error('some scripts did not answer ok; hand-write or skip those fixtures');
if (refused) console.error('some files were refused by the guard and not written');
if (!written) console.error('nothing was recorded');
// Everything was printed above; the exit code tells a by-hand run it was not clean.
if (refused || anyFailed || !written) process.exit(1);
