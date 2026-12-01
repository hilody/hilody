'use strict';
// Leak guard for recorded fixtures. guard(text, {storage, config, ips}) returns
// a list of problems; an empty list means the text may be committed.
// Key-parameter and IP-literal rules run on URL strings and header values only
// (never on titles or descriptions, so "Sign of the Times" passes). The
// recorder's IPs and token-shaped secrets are searched in every string.

const KEY_PARAMS = [
  'ip', 'oi', 'sig', 'signature', 'lsig', 'sparams', 'pot', 'token', 'key',
  'client_id', 'w_rid', 'wts', 'upsig', 'deadline', 'policy', 'key-pair-id',
  'expires', 'authen', 'hmac', 'acl', 'exp', 'buvid3', 'sessdata', 'cookie',
];
// The name may follow any non-alphanumeric ("X-Amz-Signature=", "api_key=").
const KEY_PARAM_RE = new RegExp(`(^|[^a-z0-9])(${KEY_PARAMS.join('|')})=`, 'i');
const URLISH = /^(https?:)?\/\//i;
const BAD_HEADERS = /^(cookie|set-cookie|authorization|proxy-authorization)$/i;
const URL_KEYS = new Set(['url', 'artworkUrl', 'webUrl']);

/** The three forms a secret can take in a URL or header. */
function forms(secret) {
  return [secret, encodeURIComponent(secret), Buffer.from(secret).toString('base64')]
    .map((s) => s.toLowerCase());
}

function isTokenShaped(s, min = 16) {
  return s.length >= min && !/\s/.test(s) && !/^https?:\/\//i.test(s) && /[a-z]/i.test(s) && /\d/.test(s);
}

function leaves(value, out) {
  if (typeof value === 'string') out.push(value);
  else if (Array.isArray(value)) value.forEach((v) => leaves(v, out));
  else if (value && typeof value === 'object') Object.values(value).forEach((v) => leaves(v, out));
  return out;
}

/** Secrets held by one storage value: token-shaped leaves, or the whole value. Credentials are small: in a
 * value up to 1 KiB a token of 8+ characters counts, in a bigger one (a cached
 * page, whose words are content) 16+. */
function storageSecrets(raw) {
  let parsed;
  try { parsed = JSON.parse(raw); } catch { parsed = undefined; }
  if (parsed === undefined || parsed === null || typeof parsed !== 'object') {
    const whole = typeof parsed === 'string' ? parsed : String(raw);
    return whole.length >= 6 ? [whole] : [];
  }
  if (!Array.isArray(parsed) && 'e' in parsed && 'v' in parsed) parsed = parsed.v;
  let inner = parsed;
  if (typeof inner === 'string') {
    try { inner = JSON.parse(inner); } catch { /* a plain string value */ }
  }
  const all = typeof inner === 'string' ? [inner] : leaves(inner, []);
  const min = String(raw).length <= 1024 ? 8 : 16;
  return all.filter((s) => isTokenShaped(s, min) || (typeof inner === 'string' && s.length >= 6));
}

function ipv6Forms(addr) {
  const out = new Set([addr.toLowerCase()]);
  const [head, tail] = addr.toLowerCase().split('::');
  const h = head ? head.split(':') : [];
  const t = tail === undefined ? [] : tail ? tail.split(':') : [];
  const fill = tail === undefined ? [] : Array(8 - h.length - t.length).fill('0');
  const groups = [...h, ...fill, ...t];
  if (groups.length === 8) {
    out.add(groups.map((g) => g.replace(/^0+(?=.)/, '')).join(':'));
    out.add(groups.map((g) => g.padStart(4, '0')).join(':'));
  }
  return [...out];
}

function ipForms(addr) {
  if (addr.includes(':')) return ipv6Forms(addr);
  const parts = addr.split('.').map(Number);
  const decimal = parts.reduce((n, p) => n * 256 + p, 0);
  return [addr, parts.join('-'), `/ip/${addr}/`, String(decimal)];
}

function hostIsLiteral(urlText) {
  try {
    const host = new URL(urlText).hostname;
    return /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.startsWith('[');
  } catch { return false; }
}

const V4_VALUE = /[?&=~;](\d{1,3}\.){3}\d{1,3}(?![\d.])/;
const V6_VALUE = /[?&=~;]([0-9a-f]{0,4}:){2,7}[0-9a-f]{0,4}(?![0-9a-f:])/i;

/**
 * Every string of a decoded fixture with a path label. `urlish` marks URL
 * strings and header values; a `next` that is not `next-fixture-<n>` is flagged.
 */
function scanStrings(node, trail, out) {
  if (Array.isArray(node)) node.forEach((v, i) => scanStrings(v, `${trail}[${i}]`, out));
  else if (node && typeof node === 'object') {
    for (const [k, v] of Object.entries(node)) {
      const at = `${trail}.${k}`;
      if (k === 'headers' && v && typeof v === 'object' && !Array.isArray(v)) {
        for (const [hk, hv] of Object.entries(v)) out.push({ at: `${at}.${hk}`, text: String(hv), header: hk, urlish: true });
      } else if (k === 'next' && v != null && v !== '' && !(typeof v === 'string' && /^next-fixture-\d+$/.test(v))) {
        out.push({ at, text: typeof v === 'string' ? v : JSON.stringify(v), opaqueNext: true });
      } else if (typeof v === 'string') {
        out.push({ at, text: v, urlish: URL_KEYS.has(k) || URLISH.test(v) });
      } else scanStrings(v, at, out);
    }
  } else if (typeof node === 'string') {
    out.push({ at: trail, text: node, urlish: URLISH.test(node) });
  }
  return out;
}

const EMAIL_RE = /[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)+/i;

function decoded(str) {
  try { return decodeURIComponent(str); } catch { return str; }
}

function guard(text, { storage = {}, config = {}, ips = [] } = {}) {
  const problems = [];
  let data;
  try { data = JSON.parse(text); } catch { return ['file is not JSON']; }
  const secrets = [];
  for (const [k, v] of Object.entries(storage)) {
    for (const s of storageSecrets(String(v))) secrets.push(['storage', s]);
    if (isTokenShaped(k)) secrets.push(['storage key', k]);
  }
  for (const v of Object.values(config)) {
    if (typeof v === 'string' && v.length >= 6) secrets.push(['config', v]);
  }
  const ipTexts = ips.flatMap((ip) => ipForms(ip).map((f) => [ip.includes(':') ? 'ipv6' : 'ipv4', f.toLowerCase()]));
  for (const { at, text: str, header, opaqueNext, urlish } of scanStrings(data, '$', [])) {
    const low = str.toLowerCase();
    if (opaqueNext) problems.push(`${at}: opaque next token`);
    if (EMAIL_RE.test(str)) problems.push(`${at}: e-mail address`);
    if (header && BAD_HEADERS.test(header)) problems.push(`${at}: credential header`);
    if (urlish) {
      const plain = decoded(str);
      if (KEY_PARAM_RE.test(str) || KEY_PARAM_RE.test(plain)) problems.push(`${at}: key-shaped parameter`);
      if (hostIsLiteral(str.startsWith('//') ? `https:${str}` : str)) problems.push(`${at}: IP literal host`);
      if (V4_VALUE.test(str) || V6_VALUE.test(str) || V4_VALUE.test(plain) || V6_VALUE.test(plain)) {
        problems.push(`${at}: IP literal value`);
      }
    }
    for (const [label, s] of secrets) {
      // Short or plain secrets could be a word of a title: URL strings only.
      if ((urlish || isTokenShaped(s)) && forms(s).some((f) => low.includes(f))) problems.push(`${at}: ${label} value`);
    }
    for (const [label, f] of ipTexts) {
      if (low.includes(f)) problems.push(`${at}: recorder ${label}`);
    }
  }
  return [...new Set(problems)];
}

module.exports = { guard, KEY_PARAMS, KEY_PARAM_RE, isTokenShaped };
