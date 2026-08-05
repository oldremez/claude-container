'use strict';
// Unit tests for the merge rules in SETUP.md. If a test here changes, the
// corresponding row in SETUP.md's "Merge semantics" table must change with it —
// they are one specification with two audiences.

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { stripJsonComments, parseJsonc, deepMerge, applyUnset, applyFragment, findPlaceholders } = require('./merge');

test('stripJsonComments removes line and block comments', () => {
  const src = `{
    // a line comment
    "a": 1, /* inline block */
    /* multi
       line */
    "b": 2,
  }`;
  assert.deepEqual(JSON.parse(stripJsonComments(src)), { a: 1, b: 2 });
});

test('stripJsonComments does not touch // inside a string', () => {
  const src = '{ "url": "https://example.com/x", "p": "a/*b*/c" }';
  assert.deepEqual(JSON.parse(stripJsonComments(src)), { url: 'https://example.com/x', p: 'a/*b*/c' });
});

test('stripJsonComments survives escaped quotes', () => {
  const src = '{ "q": "he said \\"hi\\" // not a comment" }';
  assert.deepEqual(JSON.parse(stripJsonComments(src)), { q: 'he said "hi" // not a comment' });
});

test('deepMerge adds keys the base lacks', () => {
  assert.deepEqual(deepMerge({ a: 1 }, { b: 2 }), { a: 1, b: 2 });
});

test('deepMerge recurses into objects', () => {
  const base = { customizations: { vscode: { settings: { x: 1 } } } };
  const frag = { customizations: { vscode: { settings: { y: 2 } } } };
  assert.deepEqual(deepMerge(base, frag), {
    customizations: { vscode: { settings: { x: 1, y: 2 } } },
  });
});

test('deepMerge concatenates arrays, base entries first, de-duplicated', () => {
  const merged = deepMerge({ runArgs: ['--init'] }, { runArgs: ['--cap-add=NET_ADMIN', '--init'] });
  assert.deepEqual(merged.runArgs, ['--init', '--cap-add=NET_ADMIN']);
});

test('deepMerge de-duplicates structurally, not by reference', () => {
  const merged = deepMerge({ m: [{ a: 1 }] }, { m: [{ a: 1 }, { b: 2 }] });
  assert.deepEqual(merged.m, [{ a: 1 }, { b: 2 }]);
});

test('deepMerge records a scalar conflict and lets the fragment win', () => {
  const conflicts = [];
  const merged = deepMerge({ remoteUser: 'node' }, { remoteUser: 'root' }, conflicts);
  assert.equal(merged.remoteUser, 'root');
  assert.deepEqual(conflicts, [{ path: 'remoteUser', base: 'node', fragment: 'root' }]);
});

test('deepMerge reports the full dotted path of a nested conflict', () => {
  const conflicts = [];
  deepMerge({ a: { b: { c: 1 } } }, { a: { b: { c: 2 } } }, conflicts);
  assert.equal(conflicts[0].path, 'a.b.c');
});

test('deepMerge does not mutate its inputs', () => {
  const base = { runArgs: ['--init'], nested: { a: 1 } };
  deepMerge(base, { runArgs: ['--x'], nested: { b: 2 } });
  assert.deepEqual(base, { runArgs: ['--init'], nested: { a: 1 } });
});

test('deepMerge drops "//" documentation keys and never emits $unset', () => {
  const merged = deepMerge({ a: 1 }, { '//': 'docs', $unset: ['a'], b: 2 });
  assert.deepEqual(merged, { a: 1, b: 2 });
});

test('applyUnset deletes a dotted path', () => {
  const out = applyUnset({ a: { b: { c: 1, d: 2 } } }, ['a.b.c']);
  assert.deepEqual(out, { a: { b: { d: 2 } } });
});

test('applyUnset deletes a key that itself contains dots', () => {
  // VS Code settings keys are literally "claudeCode.initialPermissionMode" —
  // not a nested object. A naive dot-walk silently deletes nothing here, which
  // would leave a root container advertising a permission mode that errors.
  const out = applyUnset(
    { customizations: { vscode: { settings: { 'claudeCode.initialPermissionMode': 'bypassPermissions', keep: 1 } } } },
    ['customizations.vscode.settings.claudeCode.initialPermissionMode'],
  );
  assert.deepEqual(out.customizations.vscode.settings, { keep: 1 });
});

test('applyUnset ignores a path that does not exist', () => {
  const out = applyUnset({ a: 1 }, ['x.y.z']);
  assert.deepEqual(out, { a: 1 });
});

test('applyFragment applies $unset AFTER the merge', () => {
  // The root-container fragment relies on exactly this ordering: it must remove
  // settings that base already established, not settings it introduced itself.
  const base = {
    remoteUser: 'node',
    customizations: { vscode: { settings: { 'claudeCode.initialPermissionMode': 'bypassPermissions', other: true } } },
  };
  const frag = {
    remoteUser: 'root',
    $unset: ['customizations.vscode.settings.claudeCode.initialPermissionMode'],
  };
  const { config, conflicts } = applyFragment(base, frag);
  assert.equal(config.remoteUser, 'root');
  assert.deepEqual(config.customizations.vscode.settings, { other: true });
  assert.equal(conflicts.length, 1);
});

test('findPlaceholders returns unique placeholders', () => {
  assert.deepEqual(findPlaceholders('{{A}} and {{B}} and {{A}}'), ['{{A}}', '{{B}}']);
  assert.deepEqual(findPlaceholders('nothing here'), []);
});

test('parseJsonc handles a trailing comma', () => {
  assert.deepEqual(parseJsonc('{ "a": [1, 2,], }'), { a: [1, 2] });
});
