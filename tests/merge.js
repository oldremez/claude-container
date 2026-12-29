'use strict';
// Reference implementation of the fragment-merge rules documented in SETUP.md.
//
// This is a VALIDATION ORACLE, not the way assembled files should be produced:
// it round-trips through JSON.parse and therefore destroys every comment, and
// the comments in base/devcontainer.json are the reason each key exists. An
// agent following SETUP.md merges textually and keeps them. CI uses this to
// prove the merged *structure* is what the rules say it should be.

/**
 * Strip // and /* *\/ comments from JSONC, plus trailing commas.
 * String-aware: a `//` inside a JSON string value is not a comment.
 */
function stripJsonComments(text) {
  let out = '';
  let inString = false;
  let inLine = false;
  let inBlock = false;

  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    const next = text[i + 1];

    if (inLine) {
      if (c === '\n') { inLine = false; out += c; }
      continue;
    }
    if (inBlock) {
      if (c === '*' && next === '/') { inBlock = false; i++; }
      continue;
    }
    if (inString) {
      out += c;
      if (c === '\\') { out += text[++i] ?? ''; continue; }
      if (c === '"') inString = false;
      continue;
    }
    if (c === '"') { inString = true; out += c; continue; }
    if (c === '/' && next === '/') { inLine = true; i++; continue; }
    if (c === '/' && next === '*') { inBlock = true; i++; continue; }
    out += c;
  }

  // Trailing commas (legal in devcontainer.json, not in JSON.parse).
  return out.replace(/,(\s*[}\]])/g, '$1');
}

function parseJsonc(text) {
  return JSON.parse(stripJsonComments(text));
}

const isPlainObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/**
 * Deep-merge `fragment` into `base` per SETUP.md:
 *   - objects merge recursively
 *   - arrays concatenate then de-duplicate, base's entries first
 *   - differing scalars: fragment wins, and the conflict is RECORDED
 *   - "//" keys are documentation and are dropped
 * Pure: neither argument is mutated.
 */
function deepMerge(base, fragment, conflicts = [], path = []) {
  const out = Array.isArray(base) ? [...base] : { ...base };

  for (const [key, value] of Object.entries(fragment)) {
    if (key === '//' || key === '$unset') continue;
    const here = [...path, key];

    if (!(key in out) || out[key] === undefined) {
      out[key] = value;
    } else if (isPlainObject(out[key]) && isPlainObject(value)) {
      out[key] = deepMerge(out[key], value, conflicts, here);
    } else if (Array.isArray(out[key]) && Array.isArray(value)) {
      // De-dupe structurally, not by reference: fragments legitimately repeat
      // a runArgs entry that base already set.
      const seen = new Set();
      out[key] = [...out[key], ...value].filter((item) => {
        const k = JSON.stringify(item);
        if (seen.has(k)) return false;
        seen.add(k);
        return true;
      });
    } else if (JSON.stringify(out[key]) !== JSON.stringify(value)) {
      conflicts.push({ path: here.join('.'), base: out[key], fragment: value });
      out[key] = value;
    }
  }

  return out;
}

/**
 * Delete one dotted path, resolving each segment LONGEST-MATCH-FIRST.
 *
 * The naive "split on dots and walk" is wrong for devcontainer.json, because
 * VS Code settings keys contain literal dots:
 *
 *   customizations.vscode.settings["claudeCode.initialPermissionMode"]
 *
 * Here `claudeCode` is not a nested object — the whole `claudeCode.x` string is
 * one key. Trying the longest candidate at each level handles both shapes, and
 * a fragment that $unsets such a setting would otherwise silently delete nothing.
 */
function deletePath(node, parts) {
  for (let take = parts.length; take >= 1; take--) {
    const key = parts.slice(0, take).join('.');
    if (!isPlainObject(node) || !(key in node)) continue;
    if (take === parts.length) { delete node[key]; return true; }
    if (deletePath(node[key], parts.slice(take))) return true;
  }
  return false;
}

/** Delete dotted paths listed in a fragment's `$unset`, applied AFTER merging. */
function applyUnset(obj, paths) {
  const out = JSON.parse(JSON.stringify(obj));
  for (const dotted of paths || []) deletePath(out, dotted.split('.'));
  return out;
}

/**
 * Apply one fragment to a config.
 * @returns {{config: object, conflicts: Array}}
 */
function applyFragment(config, fragment) {
  const conflicts = [];
  let merged = deepMerge(config, fragment, conflicts);
  if (Array.isArray(fragment.$unset)) merged = applyUnset(merged, fragment.$unset);
  return { config: merged, conflicts };
}

/** Every `{{PLACEHOLDER}}` occurring in a string, de-duplicated. */
function findPlaceholders(text) {
  return [...new Set(text.match(/\{\{[A-Z0-9_]+\}\}/g) || [])];
}

module.exports = {
  stripJsonComments,
  parseJsonc,
  deepMerge,
  applyUnset,
  applyFragment,
  findPlaceholders,
};
