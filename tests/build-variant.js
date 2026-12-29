#!/usr/bin/env node
'use strict';
// Assemble base + a workspace type + overlays into a real .devcontainer/ directory.
//
// This exists so CI can BUILD each variant for real. It is not the setup path
// for humans — SETUP.md is, and an agent following it merges textually so the
// JSONC comments survive. This script drops them (see tests/merge.js).
//
// Usage:
//   node tests/build-variant.js --overlays firewall,git-ai-commit --out /tmp/v1
//   node tests/build-variant.js --workspace bind --out /tmp/v2     (default: volume)
//   node tests/build-variant.js --list [--workspace bind]          (overlays that support it)

const fs = require('fs');
const path = require('path');
const { parseJsonc, applyFragment, findPlaceholders } = require('./merge');

const ROOT = path.resolve(__dirname, '..');
const OVERLAYS_DIR = path.join(ROOT, 'overlays');
const WORKSPACES_DIR = path.join(ROOT, 'workspaces');
const DEFAULT_WORKSPACE = 'volume';

// CI defaults. Deliberately boring and self-consistent: the point of a CI build
// is to prove the assembly works, not to model anyone's real project.
const DEFAULT_PLACEHOLDERS = {
  '{{PROJECT_NAME}}': 'sample',
  '{{BASE_IMAGE}}': 'mcr.microsoft.com/devcontainers/javascript-node:24-bookworm',
  '{{REMOTE_USER}}': 'node',
  '{{CLAUDE_CONFIG_HOST_DIR}}': '${localEnv:HOME}/.claude-containers/ci/sample',
  '{{FORWARD_PORTS}}': '3000',
  '{{VOLUME_PREFIX}}': 'ci-sample',
  // Public and small, so that CI performs a real clone without credentials.
  '{{CLONE_URL}}': 'https://github.com/oldremez/claude-container.git',
  '{{PUSH_URL}}': 'git@github.com:oldremez/claude-container.git',
  '{{PROJECT_INSTALL_CMD}}': 'echo "no dependencies to install"',
  '{{SIBLING_REPO}}': 'sample-data',
  '{{SIBLING_ENV_VAR}}': 'SAMPLE_DATA_DIR',
  '{{PACKAGE_CACHE_DIR}}': '/home/node/.npm',
  '{{SECRET_ENV_VAR}}': 'SAMPLE_TOKEN',
  '{{SECRET_ENV_VAR_LIST}}': 'SAMPLE_TOKEN',
  '{{LINKED_DIRS}}': 'smoke-build',
  '{{CODEX_VERSION}}': '0.180.0',
  '{{CODEX_CONFIG_HOST_DIR}}': '${localEnv:HOME}/.codex-containers/ci/sample',
  '{{UV_PREWARM_COMMANDS}}': 'uvx cowsay --help >/dev/null 2>&1 || true',
  '{{BROWSER_DEPS_CMD}}': 'echo "browser deps skipped in CI"',
  '{{BROWSER_INSTALL_CMD}}': 'echo "browser install skipped in CI"',
};

// With a volume the opened folder holds only the config, so Claude's data can sit in
// it, and Codex's. With bind that folder is the project, where a login token must not be.
const WORKSPACE_PLACEHOLDERS = {
  volume: { '{{CLAUDE_CONFIG_HOST_DIR}}': '${localWorkspaceFolder}/claude-data', '{{CODEX_CONFIG_HOST_DIR}}': '${localWorkspaceFolder}/codex-data' },
};

const listDirs = (dir) => fs
  .readdirSync(dir, { withFileTypes: true })
  .filter((d) => d.isDirectory())
  .map((d) => d.name)
  .sort();

/** Every overlay, or only those that support the given workspace type. */
function listOverlays(workspace) {
  return listDirs(OVERLAYS_DIR).filter((id) => !workspace || supports(readOverlay(id).manifest, workspace));
}
const listWorkspaces = () => listDirs(WORKSPACES_DIR);

// An overlay without a `workspaces` field works with every type.
const supports = (manifest, workspace) => !manifest.workspaces || manifest.workspaces.includes(workspace);

function readManifest(dir, file) {
  const manifestPath = path.join(dir, file);
  if (!fs.existsSync(manifestPath)) throw new Error(`${manifestPath} does not exist`);
  return { dir, manifest: parseJsonc(fs.readFileSync(manifestPath, 'utf8')) };
}
const readOverlay = (id) => readManifest(path.join(OVERLAYS_DIR, id), 'overlay.json');
const readWorkspace = (id) => readManifest(path.join(WORKSPACES_DIR, id), 'workspace.json');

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

function walkFiles(dir) {
  return fs.readdirSync(dir, { withFileTypes: true })
    .flatMap((e) => (e.isDirectory() ? walkFiles(path.join(dir, e.name)) : [path.join(dir, e.name)]));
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
function build({ workspace = DEFAULT_WORKSPACE, overlays = [], out, placeholders = {} }) {
  const ph = { ...DEFAULT_PLACEHOLDERS, ...WORKSPACE_PLACEHOLDERS[workspace], ...placeholders };
  const dcDir = path.join(out, '.devcontainer');
  fs.rmSync(out, { recursive: true, force: true });
  fs.mkdirSync(dcDir, { recursive: true });

  // --- base ---------------------------------------------------------------
  let config = readConfig(path.join(ROOT, 'base/devcontainer.json'), ph);
  for (const f of ['postCreate.sh', 'git-doctor.sh']) {
    copyFile(path.join(ROOT, 'base', f), path.join(dcDir, f), '755', ph);
  }
  for (const f of fs.readdirSync(path.join(ROOT, 'base/postCreate.d')).sort()) {
    copyFile(path.join(ROOT, 'base/postCreate.d', f), path.join(dcDir, 'postCreate.d', f), '644', ph);
  }

  const conflicts = [];

  // --- workspace type, then overlays ---------------------------------------
  const parts = [readWorkspace(workspace), ...overlays.map(readOverlay)];
  for (const { dir, manifest } of parts) {
    const id = manifest.id;
    if (!supports(manifest, workspace)) {
      throw new Error(`overlay "${id}" does not support the "${workspace}" workspace`);
    }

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
  }

  // --- write --------------------------------------------------------------
  const serialized = substitute(JSON.stringify(config, null, 2), ph);
  fs.writeFileSync(path.join(dcDir, 'devcontainer.json'), serialized + '\n');

  // The record an update starts from; SETUP.md describes the format. Only the
  // placeholders this variant uses.
  const used = new Set(['base', path.join('workspaces', workspace), ...overlays.map((o) => path.join('overlays', o))]
    .flatMap((d) => walkFiles(path.join(ROOT, d)))
    .filter((f) => !/README\.md$|(overlay|workspace)\.json$/.test(f))
    .flatMap((f) => findPlaceholders(fs.readFileSync(f, 'utf8'))));
  fs.writeFileSync(path.join(dcDir, 'template.json'), JSON.stringify({
    template: 'https://github.com/oldremez/claude-container',
    commit: null, // real setups record the template commit; CI has no use for it
    workspace,
    overlays,
    // Names without braces, so that the unresolved-placeholder check stays simple.
    values: Object.fromEntries([...used].sort().map((k) => [k.slice(2, -2), ph[k]])),
    localChanges: [],
  }, null, 2) + '\n');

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

module.exports = { build, listOverlays, listWorkspaces, readOverlay, readWorkspace, DEFAULT_PLACEHOLDERS };

if (require.main === module) {
  const argv = process.argv.slice(2);
  const arg = (name) => {
    const i = argv.indexOf(`--${name}`);
    return i === -1 ? null : argv[i + 1];
  };

  if (argv.includes('--list')) {
    for (const id of listOverlays(arg('workspace'))) {
      const { manifest } = readOverlay(id);
      console.log(`${id.padEnd(20)} ${manifest.title}`);
    }
    process.exit(0);
  }

  const out = arg('out');
  if (!out) {
    console.error('usage: build-variant.js --out <dir> [--workspace volume|bind] [--overlays a,b]');
    process.exit(2);
  }

  const result = build({
    workspace: arg('workspace') || DEFAULT_WORKSPACE,
    overlays: (arg('overlays') || '').split(',').filter(Boolean),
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
