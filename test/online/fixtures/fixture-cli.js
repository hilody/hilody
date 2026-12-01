'use strict';
// Argument parsing, plugin manifest reading and the --check mode of the
// recorder.
const fs = require('fs');
const path = require('path');
const { guard, isTokenShaped } = require('./fixture-guard');

function parseArgs(argv) {
  const args = { ips: [], pos: [], only: null, f0: false, check: null, plugins: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--ip') args.ips.push(argv[++i]);
    else if (a === '--only') args.only = argv[++i];
    else if (a === '--check') args.check = argv[++i];
    else if (a === '--plugins') args.plugins = argv[++i];
    else if (a === '--f0') args.f0 = true;
    else args.pos.push(a);
  }
  return args;
}

function usage(msg) {
  console.error(`${msg}\nusage: node record-fixtures.js <plugins-clone> <out-dir> --ip <addr> [--ip <addr>] [--only <slug>] [--f0]\n       node record-fixtures.js --check <dir> --ip <addr> [--ip <addr>] [--plugins <clone>]`);
  process.exit(2);
}

function* jsonFiles(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) yield* jsonFiles(p);
    else if (e.name.endsWith('.json')) yield p;
  }
}

/** Key-like defaults of a plugin's config (ZingMP3 ships public web keys). */
function configValues(clone, slug) {
  const found = {};
  for (const type of fs.readdirSync(path.join(clone, 'src'))) {
    const file = path.join(clone, 'src', type, slug, 'plugin.json');
    if (!fs.existsSync(file)) continue;
    const config = JSON.parse(fs.readFileSync(file, 'utf8')).config || {};
    for (const [k, v] of Object.entries(config)) {
      if (typeof v.default === 'string' && isTokenShaped(v.default)) found[k] = v.default;
    }
  }
  return found;
}

function manifest(clone, slug) {
  for (const type of fs.readdirSync(path.join(clone, 'src'))) {
    const file = path.join(clone, 'src', type, slug, 'plugin.json');
    if (fs.existsSync(file)) return JSON.parse(fs.readFileSync(file, 'utf8'));
  }
  throw new Error(`plugin not found: ${slug}`);
}

function runCheck(args) {
  let bad = 0;
  const slugConfig = {};
  for (const file of jsonFiles(args.check)) {
    const slug = path.relative(args.check, file).split(path.sep)[0];
    if (args.plugins && !(slug in slugConfig)) {
      try { slugConfig[slug] = configValues(args.plugins, slug); } catch { slugConfig[slug] = {}; }
    }
    const problems = guard(fs.readFileSync(file, 'utf8'), { config: slugConfig[slug] || {}, ips: args.ips });
    if (problems.length) { bad++; console.error(`${file}: ${problems.join('; ')}`); }
  }
  console.log(bad ? `${bad} file(s) refused` : 'check clean');
  process.exit(bad ? 1 : 0);
}

module.exports = { parseArgs, usage, configValues, manifest, runCheck };
