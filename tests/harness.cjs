// Shared harness: load the plugin's .pragma library scripts into a bare vm
// context, the same way the QML engine would, so the model can be tested in
// plain node with no Qt involved.

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const dir = path.resolve(__dirname, '..');

function source(name) {
  return fs.readFileSync(path.join(dir, name), 'utf8')
    .replace(/^\.pragma library\s*$/m, '')
    .replace(/^\.import .*$/gm, '');
}

function library(name, injected = {}) {
  const context = vm.createContext({ JSON, Math, Number, Object, Array, String, Date, isFinite, parseInt, parseFloat });
  vm.runInContext(source(name), context);
  for (const key of Object.keys(injected)) context[key] = injected[key];
  return context;
}

function groups() {
  return library('Groups.js');
}

function model() {
  return library('Model.js', { Groups: groups() });
}

// A stand-in for Quickshell's Hyprland.workspaces: { values: [...] } where each
// workspace has an id, a monitor, and toplevels with lastIpcObject geometry.
function workspace(id, monitorName, windows = []) {
  return {
    id,
    name: id < 0 ? `special:${id}` : String(id),
    monitor: monitorName ? { name: monitorName } : null,
    focused: false,
    toplevels: {
      values: windows.map((window, index) => ({
        title: window.title || `window ${index}`,
        wayland: null,
        lastIpcObject: {
          address: (0x1000 + index).toString(16).padStart(16, '0'),
          class: window.class || 'app',
          mapped: true,
          hidden: false,
          at: window.at || [0, 0],
          size: window.size || [800, 600],
          floating: false,
          fullscreen: 0,
          pinned: false,
          focusHistoryID: index,
        },
      })),
    },
  };
}

const FRAME = { x: 0, y: 0, width: 1920, height: 1200 };

// The scripts under test run in their own vm realm, so their arrays and
// objects have foreign prototypes and deepStrictEqual would reject them.
// Compare plain data through JSON instead, which is exactly what crosses the
// boundary in QML anyway.
function deep(actual, expected, message) {
  assert.deepEqual(JSON.parse(JSON.stringify(actual ?? null)),
    JSON.parse(JSON.stringify(expected ?? null)), message);
}

module.exports = { assert, deep, dir, groups, model, workspace, FRAME };
