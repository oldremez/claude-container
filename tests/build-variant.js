#!/usr/bin/env node
'use strict';
// Assemble base + overlays into a real .devcontainer/ directory.
//
// This exists so CI can BUILD each variant for real. It is not the setup path
// for humans — SETUP.md is, and an agent following it merges textually so the
// JSONC comments survive. This script drops them (see tests/merge.js).
//
// Usage:
//   node tests/build-variant.js --overlays firewall,git-ai-commit --out /tmp/v1
//   node tests/build-variant.js --overlays docker-in-docker --optional root-container --out /tmp/v2
//   node tests/build-variant.js --list

const fs = require('fs');
const path = require('path');
const { parseJsonc, applyFragment, findPlaceholders } = require('./merge');

const ROOT = path.resolve(__dirname, '..');
const OVERLAYS_DIR = path.join(ROOT, 'overlays');

// CI defaults. Deliberately boring and self-consistent: the point of a CI build
// is to prove the assembly works, not to model anyone's real project.
const DEFAULT_PLACEHOLDERS = {
  '{{PROJECT_NAME}}': 'sample',
  '{{BASE_IMAGE}}': 'mcr.microsoft.com/devcontainers/javascript-node:24-bookworm',
  '{{REMOTE_USER}}': 'node',
  '{{CLAUDE_CONFIG_HOST_DIR}}': '${localEnv:HOME}/.claude-containers/ci/sample',
  '{{FORWARD_PORTS}}': '3000',
  '{{PROJECT_INSTALL_CMD}}': 'echo "no dependencies to install"',
  '{{SIBLING_REPO}}': 'sample-data',
  '{{SIBLING_ENV_VAR}}': 'SAMPLE_DATA_DIR',
  '{{PACKAGE_CACHE_DIR}}': '/home/node/.npm',
  '{{SECRET_ENV_VAR}}': 'SAMPLE_TOKEN',
  '{{SECRET_ENV_VAR_LIST}}': 'SAMPLE_TOKEN',
  '{{UV_PREWARM_COMMANDS}}': 'uvx cowsay --help >/dev/null 2>&1 || true',
  '{{BROWSER_INSTALL_CMD}}': 'echo "browser install skipped in CI"',
};

function listOverlays() {
  return fs
    .readdirSync(OVERLAYS_DIR, { withFileTypes: true })
    .filter((d) => d.isDirectory())
    .map((d) => d.name)
    .sort();
}

function readOverlay(id) {
  const dir = path.join(OVERLAYS_DIR, id);
  const manifestPath = path.join(dir, 'overlay.json');
  if (!fs.existsSync(manifestPath)) {
    throw new Error(`overlay "${id}" has no overlay.json`);
  }
  return { dir, manifest: parseJsonc(fs.readFileSync(manifestPath, 'utf8')) };
}

function substitute(text, placeholders) {
  let out = text;
  for (const [k, v] of Object.entries(placeholders)) out = out.split(k).join(v);
  return out;
}

/**
 * Read a JSONC file with placeholders substituted BEFORE parsing.
 * Required, not a convenience: `"forwardPorts": [{{FORWARD_PORTS}}]` is not
 * valid JSON until the placeholder is resolved. An agent following SETUP.md
 * hits the same ordering constraint — resolve, then validate.
 */
function readConfig(file, placeholders) {
  return parseJsonc(substitute(fs.readFileSync(file, 'utf8'), placeholders));
}

function copyFile(from, to, mode, placeholders) {
  fs.mkdirSync(path.dirname(to), { recursive: true });
  const raw = fs.readFileSync(from, 'utf8');
  fs.writeFileSync(to, substitute(raw, placeholders));
  if (mode) fs.chmodSync(to, parseInt(mode, 8));
}

/**
 * @returns {{outDir: string, conflicts: Array, unresolved: Array}}
 */
function build({ overlays = [], optional = [], out, placeholders = {} }) {
  const ph = { ...DEFAULT_PLACEHOLDERS, ...placeholders };
  const dcDir = path.join(out, '.devcontainer');
  fs.rmSync(out, { recursive: true, force: true });
  fs.mkdirSync(dcDir, { recursive: true });

  // --- base ---------------------------------------------------------------
  let config = readConfig(path.join(ROOT, 'base/devcontainer.json'), ph);
  copyFile(path.join(ROOT, 'base/postCreate.sh'), path.join(dcDir, 'postCreate.sh'), '755', ph);
  for (const f of fs.readdirSync(path.join(ROOT, 'base/postCreate.d')).sort()) {
    copyFile(path.join(ROOT, 'base/postCreate.d', f), path.join(dcDir, 'postCreate.d', f), '644', ph);
  }

  const conflicts = [];

  // --- overlays -----------------------------------------------------------
  for (const id of overlays) {
    const { dir, manifest } = readOverlay(id);

    for (const file of manifest.files || []) {
      copyFile(path.join(dir, file.from), path.join(out, file.to), file.mode, ph);
    }
    for (const snippet of manifest.postCreate || []) {
      copyFile(path.join(dir, snippet), path.join(dcDir, 'postCreate.d', path.basename(snippet)), '644', ph);
    }
    if (manifest.fragment) {
      const frag = readConfig(path.join(dir, manifest.fragment), ph);
      const res = applyFragment(config, frag);
      config = res.config;
      conflicts.push(...res.conflicts.map((c) => ({ ...c, overlay: id })));
    }
    for (const opt of manifest.optionalFragments || []) {
      if (!optional.includes(path.basename(opt.file, '.fragment.json'))) continue;
      const frag = readConfig(path.join(dir, opt.file), ph);
      const res = applyFragment(config, frag);
      config = res.config;
      conflicts.push(...res.conflicts.map((c) => ({ ...c, overlay: `${id}/${opt.file}` })));
    }
  }

  // --- write --------------------------------------------------------------
  const serialized = substitute(JSON.stringify(config, null, 2), ph);
  fs.writeFileSync(path.join(dcDir, 'devcontainer.json'), serialized + '\n');

  // Placeholders are the single most common assembly bug, so surface any that
  // survived rather than shipping a container that fails at run time.
  const unresolved = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) { walk(p); continue; }
      const hits = findPlaceholders(fs.readFileSync(p, 'utf8'));
      if (hits.length) unresolved.push({ file: path.relative(out, p), placeholders: hits });
    }
  };
  walk(out);

  return { outDir: out, conflicts, unresolved };
}

module.exports = { build, listOverlays, readOverlay, DEFAULT_PLACEHOLDERS };

if (require.main === module) {
  const argv = process.argv.slice(2);
  const arg = (name) => {
    const i = argv.indexOf(`--${name}`);
    return i === -1 ? null : argv[i + 1];
  };

  if (argv.includes('--list')) {
    for (const id of listOverlays()) {
      const { manifest } = readOverlay(id);
      console.log(`${id.padEnd(20)} ${manifest.title}`);
    }
    process.exit(0);
  }

  const out = arg('out');
  if (!out) {
    console.error('usage: build-variant.js --out <dir> [--overlays a,b] [--optional root-container]');
    process.exit(2);
  }

  const result = build({
    overlays: (arg('overlays') || '').split(',').filter(Boolean),
    optional: (arg('optional') || '').split(',').filter(Boolean),
    out: path.resolve(out),
  });

  console.log(`built ${result.outDir}`);
  for (const c of result.conflicts) {
    console.log(`  conflict: ${c.overlay} overrode ${c.path}: ${JSON.stringify(c.base)} -> ${JSON.stringify(c.fragment)}`);
  }
  if (result.unresolved.length) {
    for (const u of result.unresolved) {
      console.error(`  UNRESOLVED ${u.file}: ${u.placeholders.join(', ')}`);
    }
    process.exit(1);
  }
}
