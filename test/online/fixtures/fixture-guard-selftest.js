#!/usr/bin/env node
// Proves the leak guard refuses each planted case. Offline, documentation IPs.
//   node fixture-guard-selftest.js
'use strict';
const { guard } = require('./fixture-guard');

const ipv4 = '203.0.113.7';
const ipv6 = '2001:db8::1';
const ipv4Decimal = String(203 * 2 ** 24 + 113 * 256 + 7);
const token = 'abcDEF1234567890xyzQ';
const b64 = Buffer.from(token).toString('base64');
const wrapper = JSON.stringify({ e: 9999999999, v: JSON.stringify({ tok: token, title: 'Sign of the Times' }) });

const stream = (url) => JSON.stringify({ url, container: 'mp3' });
const card = (key, value) => JSON.stringify({ items: [{ id: '1', title: 'x', [key]: value }] });
const opts = { storage: {}, config: {}, ips: [ipv4, ipv6] };
const withStorage = (storage) => ({ ...opts, storage });

// [name, text, options, mustRefuse]
const cases = [
  ['storage token raw', stream(`https://a.example/x?z=${token}`), withStorage({ session: token }), true],
  ['storage token encoded', stream(`https://a.example/x?z=${encodeURIComponent(token)}`), withStorage({ session: token }), true],
  ['storage token base64', stream(`https://a.example/x/${b64}`), withStorage({ session: token }), true],
  ['storage token in {e,v} wrapper', stream(`https://a.example/x/${token}`), withStorage({ c: wrapper }), true],
  ['storage token, plain non-JSON value', stream(`https://a.example/x/${token}`), withStorage({ c: token }), true],
  ['?sig= query', stream('https://a.example/x?sig=abc'), opts, true],
  ['zingmp3 authen pairs', stream('https://a.example/x?authen=exp=1~acl=/x~hmac=abc'), opts, true],
  ['bilibili oi decimal', stream(`https://a.example/x?oi=${ipv4Decimal}`), opts, true],
  ['ipv4 decimal without a key name', stream(`https://a.example/x/${ipv4Decimal}.m4s`), opts, true],
  ['ipv6 compressed in path', stream('https://a.example/x/2001:db8::1/y'), opts, true],
  ['ipv4 dotted in path', stream(`https://a.example/ip/${ipv4}/x`), opts, true],
  ['ipv6 --ip compressed', stream('https://a.example/x?a=2001:db8::1'), opts, true],
  ['ipv6 --ip expanded', stream('https://a.example/x/2001:0db8:0000:0000:0000:0000:0000:0001'), opts, true],
  ['IP literal host', stream('https://198.51.100.9/x'), opts, true],
  ['IPv6 literal host', stream('https://[2001:db8::5]/x'), opts, true],
  ['config value', stream('https://a.example/x/secretconfigvalue'), { ...opts, config: { k: 'secretconfigvalue' } }, true],
  ['credential header', JSON.stringify({ url: 'https://a.example/x', headers: { Cookie: 'a=b' } }), opts, true],
  ['opaque next', JSON.stringify({ items: [], next: 'CAEQAA' }), opts, true],
  ['artworkUrl with key', card('artworkUrl', 'https://a.example/i.jpg?key=abc'), opts, true],
  ['URL inside a string array', JSON.stringify({ items: [{ id: '1', title: 'x', images: ['https://a.example/x?sig=1'] }] }), opts, true],
  ['X-Amz-Signature parameter', stream('https://a.example/x?X-Amz-Signature=abc'), opts, true],
  ['api_key parameter', stream('https://a.example/x?api_key=abc'), opts, true],
  ['percent-encoded nested query', stream('https://a.example/x?u=https%3A%2F%2Fb.example%2Fx%3Fsig%3Dabc'), opts, true],
  ['protocol-relative URL, non-URL key', card('images', '//a.example/x?sig=1'), opts, true],
  ['protocol-relative IP literal host', card('images', '//198.51.100.9/x'), opts, true],
  ['recorder IP in a description', card('description', `served to ${ipv4}`), opts, true],
  ['recorder IP as a card id', card('id', ipv4), opts, true],
  ['storage token as a card id', card('id', token), withStorage({ session: token }), true],
  ['short storage token in a JSON object', stream('https://a.example/x/ab12cd34'), withStorage({ c: JSON.stringify({ t: 'ab12cd34' }) }), true],
  ['e-mail in a description', card('description', 'mail me: someone@example.com'), opts, true],
  ['numeric next', JSON.stringify({ items: [], next: 20 }), opts, true],
  ['object next', JSON.stringify({ items: [], next: { cursor: 'abc' } }), opts, true],
  ['short storage word in a title', card('title', 'ab12cd34 live'), withStorage({ c: JSON.stringify({ t: 'ab12cd34' }) }), false],
  ['Sign of the Times in a title', JSON.stringify({ items: [{ id: '1', title: 'Sign of the Times', description: 'Token of key=1, ip=2' }] }), opts, false],
  ['clean stream, fixture query', stream('https://a.example/x?fixture=1'), opts, false],
  ['clean next', JSON.stringify({ items: [], next: 'next-fixture-1' }), opts, false],
];

let bad = 0;
for (const [name, text, options, mustRefuse] of cases) {
  const problems = guard(text, options);
  const ok = mustRefuse ? problems.length > 0 : problems.length === 0;
  if (!ok) bad++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${mustRefuse ? 'refused' : 'passed '} ${name}${problems.length ? ` -> ${problems[0]}` : ''}`);
}
if (bad) { console.error(`${bad} case(s) failed`); process.exit(1); }
console.log('guard self-test ok');
