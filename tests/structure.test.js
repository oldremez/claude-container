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
const { execFileSync, spawnSync } = require('child_process');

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

const readCfg = (out) => JSON.parse(fs.readFileSync(path.join(out, '.devcontainer/devcontainer.json'), 'utf8'));

test('no variant runs as root, and all of them keep bypass-permissions', () => {
  // Claude Code refuses --dangerously-skip-permissions as uid 0 (gotchas #1), so
  // the two facts below only make sense together.
  for (const overlays of [[], ...OVERLAYS.map((o) => [o]), OVERLAYS]) {
    const cfg = readCfg(build({ overlays, out: tmpdir() }).outDir);
    assert.equal(cfg.remoteUser, 'node');
    const settings = cfg.customizations.vscode.settings;
    assert.equal(settings['claudeCode.initialPermissionMode'], 'bypassPermissions');
    assert.equal(settings['claudeCode.allowDangerouslySkipPermissions'], true);
  }
});

test('every variant drops capabilities; only the firewall gives any back', () => {
  for (const id of [null, ...OVERLAYS]) {
    const cfg = readCfg(build({ overlays: id ? [id] : [], out: tmpdir() }).outDir);
    assert.ok(cfg.runArgs.includes('--cap-drop=ALL'), `${id}: --cap-drop=ALL is missing`);
    assert.ok(!cfg.privileged && !cfg.runArgs.includes('--privileged'), `${id}: must not be privileged`);
    if (id === 'firewall') continue;
    assert.deepEqual(cfg.securityOpt, ['no-new-privileges'], `${id}: must keep no-new-privileges`);
    assert.ok(!cfg.capAdd && !cfg.runArgs.some((a) => a.startsWith('--cap-add')), `${id}: must not add capabilities`);
  }
  // sudo is how the firewall runs, and no-new-privileges disables it.
  assert.ok(!('securityOpt' in readCfg(build({ overlays: ['firewall'], out: tmpdir() }).outDir)));
});

test('only the firewall uses sudo', () => {
  // Everywhere else it fails at run time, in a container that built fine.
  const out = tmpdir();
  build({ overlays: OVERLAYS, out });
  for (const f of walk(out).filter((p) => p.endsWith('.sh') && !/firewall/.test(p.slice(out.length)))) {
    const code = fs.readFileSync(f, 'utf8').split('\n').filter((l) => !/^\s*(#|echo )/.test(l)).join('\n');
    assert.ok(!/\bsudo\b/.test(code), `${path.relative(out, f)} calls sudo`);
  }
});

test('the firewall removes the blanket sudoers entry after its last other use of sudo', () => {
  const src = fs.readFileSync(path.join(ROOT, 'overlays/firewall/postCreate.d/60-firewall-deps.sh'), 'utf8');
  const calls = src.split('\n').filter((l) => /^\s*(if )?sudo |\| sudo /.test(l));
  assert.match(calls.at(-2), /rm -f "\/etc\/sudoers\.d\/\$\(whoami\)"/);
  assert.match(calls.at(-1), /if sudo -n true/, 'must verify that the entry is really gone');
});

test('host-executed directories are mounted read-only over the workspace', () => {
  for (const overlays of [[], OVERLAYS]) {
    const cfg = readCfg(build({ overlays, out: tmpdir() }).outDir);
    for (const dir of ['.devcontainer', '.git/hooks']) {
      const mount = cfg.mounts.find((m) => m.includes(`target=${cfg.workspaceFolder}/${dir},`));
      assert.ok(mount, `${dir} has no mount of its own`);
      assert.ok(mount.startsWith(`source=\${localWorkspaceFolder}/${dir},`), `${dir}: wrong source`);
      assert.ok(mount.endsWith(',readonly'), `${dir} must be read-only`);
    }
  }
});

test('no shipped script writes ~/.gitconfig or the repo config', () => {
  // ~/.gitconfig: creating it stops VS Code from copying the host's identity
  // and signing settings (gotchas #32). .git/config: shared with the host, which
  // then runs agent-writable hooks (gotchas #30). Only --file is acceptable.
  const out = tmpdir();
  build({ overlays: OVERLAYS, out });
  const scripts = walk(path.join(out, '.devcontainer')).filter((p) => p.endsWith('.sh'));
  const reads = /--(get|get-all|get-regexp|list|show-origin|type=\w+)\b/;
  let writes = 0;
  for (const f of scripts) {
    for (const line of fs.readFileSync(f, 'utf8').split('\n')) {
      if (/^\s*(#|echo )/.test(line) || !/(^|[;&|(]|\bif|\bthen|!)\s*git (-C \S+ )?config\b/.test(line) || reads.test(line)) continue;
      if (/git config --local core\.hooksPath 2>/.test(line)) continue; // a read
      assert.match(line, /git config --file "\$GIT_TEMPLATE_CONFIG"/, `${path.basename(f)}: ${line.trim()}`);
      writes++;
    }
  }
  assert.equal(writes, 2, 'expected the safe.directory and core.hooksPath writes');
});

test('git setup leaves ~/.gitconfig absent, and an inherited one wins', () => {
  // Runs the assembled snippets for real, in a throwaway HOME.
  const out = tmpdir();
  const home = tmpdir();
  build({ overlays: ['git-ai-commit'], out });
  const env = { PATH: process.env.PATH, HOME: home, WORKSPACE_FOLDER: out, GIT_CONFIG_NOSYSTEM: '1' };
  const sh = (cmd) => execFileSync('bash', ['-c', cmd], { env, cwd: out }).toString().trim();
  sh('git init -q . && set -euo pipefail && for s in 40-git 62-git-hooks; do source .devcontainer/postCreate.d/$s.sh; done');
  assert.ok(!fs.existsSync(path.join(home, '.gitconfig')), 'this is what blocks the VS Code copy');
  assert.equal(sh('git config --global --get-all safe.directory'), out);
  assert.equal(sh('git config core.hooksPath'), '.githooks');

  fs.writeFileSync(path.join(home, '.gitconfig'), '[user]\n\tname = Dev\n\temail = dev@example.invalid\n[core]\n\thooksPath = mine\n');
  assert.equal(sh('git config user.email'), 'dev@example.invalid');
  assert.equal(sh('git config core.hooksPath'), 'mine', 'the developer own setting must win');
});

test('git-doctor reports a missing identity, a missing signing key, and a healthy setup', () => {
  // A stub ssh-add stands in for the agent: no real agent is contacted.
  const home = tmpdir();
  const bin = tmpdir();
  const key = 'ssh-ed25519 AAAATESTKEY';
  fs.writeFileSync(path.join(bin, 'ssh-add'), `#!/bin/sh\n[ "$1" = -L ] || exit 9\necho "${key} some comment"\n`, { mode: 0o755 });
  fs.writeFileSync(path.join(bin, 'ssh-keygen'), '#!/bin/sh\nexit 9\n', { mode: 0o755 });
  const doctor = (gitconfig) => {
    if (gitconfig) fs.writeFileSync(path.join(home, '.gitconfig'), gitconfig);
    const r = spawnSync('bash', [path.join(ROOT, 'base/git-doctor.sh')], {
      cwd: home,
      env: { PATH: `${bin}:${process.env.PATH}`, HOME: home, SSH_AUTH_SOCK: '/stub', GIT_CONFIG_NOSYSTEM: '1' },
    });
    return { status: r.status, out: r.stdout.toString() };
  };
  const cfg = (k) => `[user]\n\tname = Dev\n\temail = dev@example.invalid\n\tsigningkey = key::${k}\n[gpg]\n\tformat = ssh\n[commit]\n\tgpgsign = true\n`;

  const missing = doctor();
  assert.equal(missing.status, 1);
  assert.match(missing.out, /FAIL {2}user\.email is not set/);

  const wrongKey = doctor(cfg('ssh-ed25519 AAAAOTHER'));
  assert.equal(wrongKey.status, 1);
  assert.match(wrongKey.out, /does not offer the signing key/);

  const good = doctor(cfg(key));
  assert.equal(good.status, 0, good.out);
  assert.match(good.out, /agent offers the signing key/);
});

test('local features referenced by a variant are shipped with it', () => {
  const out = tmpdir();
  build({ overlays: OVERLAYS, out });
  const local = Object.keys(readCfg(out).features).filter((f) => f.startsWith('./'));
  assert.ok(local.length > 0);
  for (const ref of local) {
    const dir = path.join(out, '.devcontainer', ref);
    const manifest = JSON.parse(fs.readFileSync(path.join(dir, 'devcontainer-feature.json'), 'utf8'));
    assert.equal(manifest.id, path.basename(ref), 'the CLI requires the id to match the directory');
    assert.ok(fs.statSync(path.join(dir, 'install.sh')).mode & 0o100, `${ref}/install.sh must be executable`);
  }
});

test('an unresolvable allowlist entry does not abort the firewall script', () => {
  // Runs the script's own lookup line under its own shell options. `.invalid`
  // is reserved and never resolves.
  const src = fs.readFileSync(path.join(ROOT, 'overlays/firewall/init-firewall.sh'), 'utf8');
  const lookup = src.split('\n').find((l) => /^\s*ips="\$\(getent/.test(l));
  assert.ok(lookup, 'lookup line not found');
  const out = execFileSync('bash', ['-c', `set -euo pipefail\ndomain=nope.invalid\n${lookup}\necho "survived[$ips]"`]);
  assert.equal(out.toString().trim(), 'survived[]');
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

test('initializeCommand creates exactly the mount sources that may not exist', () => {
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

    const hooksMount = cfg.mounts.find((m) => m.includes('/.git/hooks,'));
    assert.equal(cfg.initializeCommand[3], /source=([^,]+),/.exec(hooksMount)[1]);
  }
});

test('postCreate.sh runs the postCreate.d snippets', () => {
  const src = fs.readFileSync(path.join(ROOT, 'base/postCreate.sh'), 'utf8');
  assert.match(src, /postCreate\.d/);
  assert.match(src, /source "\$snippet"/);
});
