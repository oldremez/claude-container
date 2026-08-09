'use strict';
// Drift guard for the template itself.
//
// The template's whole value is that it stays trustworthy without anyone
// re-reading it. These tests enforce the invariants a human reviewer would
// otherwise have to check by hand every time an overlay is added or renamed:
// every overlay is self-describing, every path it declares exists, every
// assembled variant is complete, and the docs still list what is on disk.

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const { parseJsonc, findPlaceholders } = require('./merge');
const { build, listOverlays, readOverlay, DEFAULT_PLACEHOLDERS } = require('./build-variant');

const ROOT = path.resolve(__dirname, '..');
const OVERLAYS = listOverlays();

const walk = (dir, out = []) => {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.name === '.git' || e.name === 'node_modules') continue;
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walk(p, out);
    else out.push(p);
  }
  return out;
};
const ALL_FILES = walk(ROOT);

const tmpdir = () => fs.mkdtempSync(path.join(os.tmpdir(), 'dct-'));

// --- overlays are self-describing -------------------------------------------

test('there is at least one overlay', () => {
  assert.ok(OVERLAYS.length > 0);
});

for (const id of OVERLAYS) {
  test(`overlay ${id}: has a README and a well-formed manifest`, () => {
    const dir = path.join(ROOT, 'overlays', id);
    assert.ok(fs.existsSync(path.join(dir, 'README.md')), `${id}/README.md is missing`);

    const { manifest } = readOverlay(id);
    assert.equal(manifest.id, id, 'manifest id must match the directory name');
    for (const field of ['title', 'question', 'default', 'files', 'postCreate']) {
      assert.ok(field in manifest, `${id}/overlay.json is missing "${field}"`);
    }
    assert.equal(typeof manifest.default, 'boolean');
  });

  test(`overlay ${id}: every declared path exists`, () => {
    const dir = path.join(ROOT, 'overlays', id);
    const { manifest } = readOverlay(id);

    for (const f of manifest.files || []) {
      assert.ok(fs.existsSync(path.join(dir, f.from)), `${id}: files[] "${f.from}" does not exist`);
      assert.ok(f.to.startsWith('.'), `${id}: files[] "to" must be repo-relative and hidden-dir scoped`);
    }
    for (const s of manifest.postCreate || []) {
      assert.ok(fs.existsSync(path.join(dir, s)), `${id}: postCreate "${s}" does not exist`);
    }
    if (manifest.fragment) {
      assert.ok(fs.existsSync(path.join(dir, manifest.fragment)), `${id}: fragment does not exist`);
    }
    for (const opt of manifest.optionalFragments || []) {
      assert.ok(fs.existsSync(path.join(dir, opt.file)), `${id}: optional fragment "${opt.file}" does not exist`);
      assert.ok(opt.question, `${id}: optional fragment "${opt.file}" needs its own question`);
    }
  });
}

test('postCreate.d numbering: base owns 10-59, overlays own 60-89, no collisions', () => {
  const seen = new Map();

  for (const f of fs.readdirSync(path.join(ROOT, 'base/postCreate.d'))) {
    const n = Number(f.slice(0, 2));
    assert.ok(n >= 10 && n <= 59, `base snippet ${f} is outside the 10-59 range`);
    seen.set(n, `base/${f}`);
  }

  for (const id of OVERLAYS) {
    const { manifest } = readOverlay(id);
    for (const s of manifest.postCreate || []) {
      const base = path.basename(s);
      const n = Number(base.slice(0, 2));
      assert.ok(n >= 60 && n <= 89, `${id}: snippet ${base} is outside the 60-89 overlay range`);
      assert.ok(!seen.has(n), `snippet number ${n} used twice: ${seen.get(n)} and ${id}/${base}`);
      seen.set(n, `${id}/${base}`);
    }
  }
});

// --- everything parses -------------------------------------------------------

test('every shell script is syntactically valid', () => {
  const scripts = ALL_FILES.filter((f) => f.endsWith('.sh') || f.endsWith('prepare-commit-msg'));
  assert.ok(scripts.length > 0);
  for (const s of scripts) {
    // Placeholders sit where a command goes, so substitute a harmless one
    // before the syntax check rather than skipping these files entirely.
    const src = fs.readFileSync(s, 'utf8').replace(/\{\{[A-Z0-9_]+\}\}/g, 'true');
    const tmp = path.join(tmpdir(), 'check.sh');
    fs.writeFileSync(tmp, src);
    execFileSync('bash', ['-n', tmp]);
  }
});

test('every JSON/JSONC file in the template parses once placeholders are resolved', () => {
  const jsons = ALL_FILES.filter((f) => f.endsWith('.json') || f.endsWith('.json.example'));
  assert.ok(jsons.length > 0);
  for (const j of jsons) {
    // Substitute first: a placeholder can occupy a position where JSON requires
    // a non-string value (`"forwardPorts": [{{FORWARD_PORTS}}]`), so the raw
    // template is legitimately not parseable JSON.
    let text = fs.readFileSync(j, 'utf8');
    // ...except overlay.json, which DECLARES placeholder names. Substituting
    // there would replace the declaration with its own value and corrupt the
    // manifest — it is parsed raw, exactly as readOverlay() does.
    if (path.basename(j) !== 'overlay.json') {
      for (const [k, v] of Object.entries(DEFAULT_PLACEHOLDERS)) text = text.split(k).join(v);
    }
    assert.doesNotThrow(() => parseJsonc(text), `${j} does not parse`);
  }
});

// --- docs track reality ------------------------------------------------------

test('SETUP.md lists every overlay on disk', () => {
  const setup = fs.readFileSync(path.join(ROOT, 'SETUP.md'), 'utf8');
  for (const id of OVERLAYS) {
    assert.ok(setup.includes(`\`${id}\``), `SETUP.md does not mention overlay "${id}"`);
  }
});

test('README.md lists every overlay on disk', () => {
  const readme = fs.readFileSync(path.join(ROOT, 'README.md'), 'utf8');
  for (const id of OVERLAYS) {
    assert.ok(readme.includes(id), `README.md does not mention overlay "${id}"`);
  }
});

test('base placeholders are all documented in base/README.md', () => {
  const readme = fs.readFileSync(path.join(ROOT, 'base/README.md'), 'utf8');
  const files = [
    path.join(ROOT, 'base/devcontainer.json'),
    ...fs.readdirSync(path.join(ROOT, 'base/postCreate.d')).map((f) => path.join(ROOT, 'base/postCreate.d', f)),
  ];
  for (const f of files) {
    for (const ph of findPlaceholders(fs.readFileSync(f, 'utf8'))) {
      assert.ok(readme.includes(ph), `base/README.md does not document ${ph} (used in ${path.basename(f)})`);
    }
  }
});

test('overlay placeholders are declared in their overlay.json (or are base ones)', () => {
  // Base placeholders are global — an overlay may reuse {{PROJECT_NAME}} without
  // re-declaring it, since SETUP.md asks for it unconditionally.
  const baseReadme = fs.readFileSync(path.join(ROOT, 'base/README.md'), 'utf8');
  const baseDeclared = new Set(findPlaceholders(baseReadme));

  for (const id of OVERLAYS) {
    const dir = path.join(ROOT, 'overlays', id);
    const { manifest } = readOverlay(id);
    const declared = new Set([...baseDeclared, ...(manifest.placeholders || []).map((p) => p.name)]);
    for (const f of walk(dir)) {
      if (f.endsWith('README.md') || f.endsWith('overlay.json')) continue;
      for (const ph of findPlaceholders(fs.readFileSync(f, 'utf8'))) {
        assert.ok(declared.has(ph), `${id}: ${ph} (in ${path.basename(f)}) is not declared in overlay.json`);
      }
    }
  }
});

test('no secrets are committed', () => {
  const pattern = /(sk-ant-[A-Za-z0-9-]{10,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----)/;
  for (const f of ALL_FILES) {
    const text = fs.readFileSync(f, 'utf8');
    assert.ok(!pattern.test(text), `possible secret in ${path.relative(ROOT, f)}`);
  }
});

// --- assembled variants are complete and coherent ----------------------------

test('base alone assembles with no unresolved placeholders', () => {
  const { unresolved } = build({ overlays: [], out: tmpdir() });
  assert.deepEqual(unresolved, []);
});

test('every overlay assembles on its own', () => {
  for (const id of OVERLAYS) {
    const { unresolved } = build({ overlays: [id], out: tmpdir() });
    assert.deepEqual(unresolved, [], `${id} left placeholders unresolved`);
  }
});

test('all overlays together assemble into valid, complete config', () => {
  const out = tmpdir();
  const { unresolved } = build({ overlays: OVERLAYS, out });
  assert.deepEqual(unresolved, []);

  const cfg = JSON.parse(fs.readFileSync(path.join(out, '.devcontainer/devcontainer.json'), 'utf8'));
  assert.ok(cfg.image);
  assert.equal(cfg.remoteUser, 'node');
  assert.ok(cfg.runArgs.includes('--init'), '--init must survive array merging');
  assert.ok(cfg.runArgs.includes('--cap-add=NET_ADMIN'));
  assert.equal(cfg.runArgs.filter((a) => a === '--init').length, 1, 'array merge must de-duplicate');
  assert.ok(!('$unset' in cfg), '$unset is a merge directive and must never reach the output');
});

test('firewall contributes postStartCommand, and only firewall does', () => {
  const withFw = build({ overlays: ['firewall'], out: tmpdir() });
  const cfgWith = JSON.parse(fs.readFileSync(path.join(withFw.outDir, '.devcontainer/devcontainer.json'), 'utf8'));
  assert.match(cfgWith.postStartCommand, /init-firewall\.sh/);
  // The path the fragment invokes must be where files[] actually puts it.
  assert.ok(fs.existsSync(path.join(withFw.outDir, '.devcontainer/firewall/init-firewall.sh')));
  assert.ok(fs.existsSync(path.join(withFw.outDir, '.devcontainer/firewall/allowed-domains.txt')));

  const without = build({ overlays: OVERLAYS.filter((o) => o !== 'firewall'), out: tmpdir() });
  const cfgWithout = JSON.parse(fs.readFileSync(path.join(without.outDir, '.devcontainer/devcontainer.json'), 'utf8'));
  assert.ok(!('postStartCommand' in cfgWithout));
});

test('the root variant removes bypass-permissions; the default keeps it', () => {
  // This is the invariant the whole root/docker discussion rests on: Claude Code
  // refuses --dangerously-skip-permissions as uid 0, so a root container must
  // not advertise a mode that errors on use.
  const normal = build({ overlays: ['docker-in-docker'], out: tmpdir() });
  const cfgNormal = JSON.parse(fs.readFileSync(path.join(normal.outDir, '.devcontainer/devcontainer.json'), 'utf8'));
  assert.equal(cfgNormal.remoteUser, 'node');
  assert.equal(cfgNormal.customizations.vscode.settings['claudeCode.initialPermissionMode'], 'bypassPermissions');

  const asRoot = build({ overlays: ['docker-in-docker'], optional: ['root-container'], out: tmpdir() });
  const cfgRoot = JSON.parse(fs.readFileSync(path.join(asRoot.outDir, '.devcontainer/devcontainer.json'), 'utf8'));
  assert.equal(cfgRoot.remoteUser, 'root');
  const settings = cfgRoot.customizations.vscode.settings;
  assert.ok(!('claudeCode.initialPermissionMode' in settings));
  assert.ok(!('claudeCode.allowDangerouslySkipPermissions' in settings));
});

test('the bypass alias snippet refuses to run as root', () => {
  // Belt and braces with the fragment above: even if someone sets
  // remoteUser: root by hand, the alias must not be installed.
  const src = fs.readFileSync(path.join(ROOT, 'base/postCreate.d/30-claude-bypass-alias.sh'), 'utf8');
  assert.match(src, /id -u.*-eq 0|-eq 0.*id -u/s);
});

test('the Claude config mount, CLAUDE_CONFIG_DIR and remoteUser agree', () => {
  const out = tmpdir();
  build({ overlays: [], out });
  const cfg = JSON.parse(fs.readFileSync(path.join(out, '.devcontainer/devcontainer.json'), 'utf8'));
  const home = `/home/${cfg.remoteUser}`;
  assert.equal(cfg.containerEnv.CLAUDE_CONFIG_DIR, `${home}/.claude`);
  const mount = cfg.mounts.find((m) => m.includes('.claude'));
  assert.ok(mount.includes(`target=${home}/.claude`), 'mount target must be the remote user real HOME/.claude');
});

test('initializeCommand creates exactly the Claude config mount source', () => {
  // The hook and the mount are two copies of one path, in one file, with
  // nothing checking they agree. If they drift, the hook creates a directory
  // nobody mounts and `devcontainer up` still dies on a missing bind source —
  // gotchas #12, with the fix apparently in place. Assert on every variant,
  // since an overlay fragment could add a mounts entry or overwrite the hook.
  for (const overlays of [[], OVERLAYS]) {
    const out = tmpdir();
    build({ overlays, out });
    const cfg = JSON.parse(fs.readFileSync(path.join(out, '.devcontainer/devcontainer.json'), 'utf8'));

    assert.ok(Array.isArray(cfg.initializeCommand), 'array form: exec without a shell, so spaces in $HOME are safe');
    assert.deepEqual(cfg.initializeCommand.slice(0, 2), ['mkdir', '-p'], 'must be idempotent — it runs on every start, not just create');

    const configMount = cfg.mounts.find((m) => m.includes('/.claude,'));
    const source = /source=([^,]+),/.exec(configMount)[1];
    assert.equal(cfg.initializeCommand[2], source, 'initializeCommand path and mount source must be byte-identical');
  }
});

test('postCreate.sh runs the postCreate.d snippets', () => {
  const src = fs.readFileSync(path.join(ROOT, 'base/postCreate.sh'), 'utf8');
  assert.match(src, /postCreate\.d/);
  assert.match(src, /source "\$snippet"/);
});
