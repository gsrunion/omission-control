const { describe, it } = require('node:test');
const { assert, deep, groups, model, workspace, FRAME } = require('./harness.cjs');

const M = model();
const G = groups();

function config(spec) {
  return G.normalize(spec).config;
}

describe('slots', () => {
  it('maps a workspace id to its place in the monitor block of ten', () => {
    assert.equal(M.slotOf(1), 1);
    assert.equal(M.slotOf(10), 10);
    assert.equal(M.slotOf(11), 1);
    assert.equal(M.slotOf(24), 4);
    assert.equal(M.slotOf(-1), 0);
  });

  it('reads a monitor block from the ids its rules bind', () => {
    const bound = { 'eDP-1': [1, 2, 3], 'HDMI-A-1': [11, 12] };
    assert.equal(M.monitorBlock(bound, 'eDP-1'), 1);
    assert.equal(M.monitorBlock(bound, 'HDMI-A-1'), 11);
    assert.equal(M.monitorBlock(bound, 'DP-3'), 1);
    assert.equal(M.workspaceIdForSlot(3, 11), 13);
  });

  it('parses only numeric workspace rules into the bound map', () => {
    const bound = M.boundWorkspaceIds([
      { enabled: true, workspaceString: '11', monitor: 'HDMI-A-1' },
      { enabled: true, workspaceString: '12', monitor: 'HDMI-A-1' },
      { enabled: false, workspaceString: '13', monitor: 'HDMI-A-1' },
      { enabled: true, workspaceString: 'r[1-5]', monitor: 'eDP-1' },
      { enabled: true, workspaceString: '5', monitor: 'desc:Lenovo' },
    ]);
    deep(bound, { 'HDMI-A-1': [11, 12] });
  });
});

describe('monitorSlots', () => {
  const workspaces = { values: [workspace(2, 'eDP-1'), workspace(5, 'eDP-1'), workspace(12, 'HDMI-A-1')] };

  it('keeps this monitor and pads empty slots up to the minimum', () => {
    const result = M.monitorSlots(workspaces, 'eDP-1', true, { minSpaces: 4 });
    deep(result.slots.map(s => s.slot), [1, 2, 3, 5]);
    assert.equal(result.slots[0].workspace, null);
    assert.equal(result.slots[1].workspace !== null, true);
  });

  it('invents nothing when the minimum is off', () => {
    const result = M.monitorSlots(workspaces, 'eDP-1', true, {});
    deep(result.slots.map(s => s.slot), [2, 5]);
  });

  it('offers the spaces the set lists, empty or not', () => {
    const result = M.monitorSlots(workspaces, 'eDP-1', true, { keep: [7, 8] });
    deep(result.slots.map(s => s.slot), [2, 5, 7, 8]);
    assert.equal(result.slots[2].workspace, null);
  });

  it('never offers a space that was closed on this monitor', () => {
    const result = M.monitorSlots(workspaces, 'eDP-1', true, { keep: [5, 7], hidden: [5, 7] });
    deep(result.slots.map(s => s.slot), [2]);
  });

  it('never offers a slot whose real id another monitor already holds', () => {
    const result = M.monitorSlots({ values: [workspace(3, 'HDMI-A-1')] }, 'eDP-1', true, { minSpaces: 3 });
    deep(result.slots.map(s => s.slot), [1, 2, 4]);
  });

  it('collects scratchpads separately', () => {
    const result = M.monitorSlots({ values: [workspace(1, 'eDP-1'), workspace(-96, 'eDP-1')] }, 'eDP-1', true, {});
    assert.equal(result.specials.length, 1);
    assert.equal(result.specials[0].label, '-96');
  });
});

describe('buildRows', () => {
  const workspaces = { values: [workspace(1, 'eDP-1'), workspace(2, 'eDP-1'), workspace(4, 'eDP-1')] };

  it('makes one row per group in config order, then the leftovers', () => {
    const rows = M.buildRows(config({
      settings: { minSpaces: 4 },
      groups: [
        { name: 'comms', label: 'Comms', slots: [4], color: '#9ece6a' },
        { name: 'work', label: 'Day job', slots: [1, 2], color: '#7aa2f7', names: { 1: 'pi' } },
      ],
    }), workspaces, 'eDP-1', true, { minSpaces: 4 });

    deep(rows.map(r => r.label), ['Comms', 'Day job', 'Default']);
    // Slot 2 has no name of its own; the number lives in the card's badge.
    deep(rows[1].cards.map(c => c.label), ['pi', '']);
    assert.equal(rows[1].color, '#7aa2f7');
    deep(rows[2].cards.map(c => c.slot), [3]);
  });

  it('skips a group pinned to another monitor', () => {
    const rows = M.buildRows(config({
      groups: [{ name: 'big', label: 'Big screen', slots: [1], monitor: 'HDMI-A-1' }],
    }), workspaces, 'eDP-1', true, { minSpaces: 4 });

    assert.equal(rows.length, 1);
    assert.equal(rows[0].kind, 'unassigned');
    deep(rows[0].cards.map(c => c.slot), [1, 2, 3, 4]);
  });

  it('marks the current workspace and counts windows', () => {
    const live = workspace(1, 'eDP-1', [{ title: 'pi' }, { title: 'mail' }]);
    live.focused = true;
    const rows = M.buildRows(config({ groups: [{ name: 'a', slots: [1] }] }),
      { values: [live] }, 'eDP-1', true, { minSpaces: 1 });

    const card = rows[0].cards[0];
    assert.equal(M.windowsOf(card.workspace, FRAME).length, 2);
  });

  it('adds a scratchpad row when there are scratchpads', () => {
    const rows = M.buildRows(G.defaultConfig(),
      { values: [workspace(1, 'eDP-1'), workspace(-96, 'eDP-1')] }, 'eDP-1', true, { minSpaces: 1 });
    assert.equal(rows[rows.length - 1].kind, 'special');
    assert.equal(rows[rows.length - 1].cards[0].special, true);
  });

  it('counts cards across rows', () => {
    const rows = M.buildRows(config({ groups: [{ name: 'a', slots: [1, 2] }] }), workspaces, 'eDP-1', true, { minSpaces: 4 });
    assert.equal(M.rowCardCount(rows), 4);
  });

  it('keeps a Default space that has no windows and no workspace yet', () => {
    const rows = M.buildRows(config({ defaultSlots: [7] }), workspaces, 'eDP-1', true, {});
    deep(rows[0].cards.map(c => c.slot), [1, 2, 4, 7]);
  });
});

describe('dispatch commands', () => {
  it('builds Omarchy Lua dispatchers and refuses junk', () => {
    assert.equal(M.focusCommand({ id: 3, special: false }), 'hl.dsp.focus({ workspace = "3" })');
    assert.equal(M.focusCommand({ id: 0, special: false }), '');
    assert.equal(M.focusWindowCommand('0x1a2b'), 'hl.dsp.focus({ window = "address:0x1a2b" })');
    assert.equal(M.focusWindowCommand('0xZZ'), '');
    assert.equal(M.closeWindowCommand('rm -rf'), '');
  });

  it('does nothing when a window is dropped where it already is', () => {
    const from = { id: 2, special: false };
    deep(M.moveCommands(['0x1'], from, { id: 2, special: false }), []);
    deep(M.moveCommands(['0x1'], from, { id: 5, special: false }),
      ['hl.dsp.window.move({ window = "address:0x1", workspace = "5", follow = false })']);
  });
});

describe('geometry', () => {
  it('clamps a scale below 1 so the panel cannot overflow', () => {
    const frame = M.monitorFrame({ x: 0, y: 0, width: 3840, height: 1080, scale: 0.75 });
    assert.equal(frame.width, 3840);
    assert.equal(frame.height, 1080);
  });

  it('converts physical geometry to 0..1 rect inside a monitor', () => {
    const rect = M.windowRect({ at: [960, 600], size: [960, 600] }, FRAME);
    assert.equal(rect.x, 0.5);
    assert.equal(rect.y, 0.5);
    assert.equal(rect.width, 0.5);
  });

  it('reads the block Omarchy handed each monitor', () => {
    // The state file the bar reads too: index, connector, description, tabs.
    const blocks = M.parseMonitorBlocks(
      '0\teDP-1\tBuilt-in display\n1\tHDMI-A-1\tUltrawide\n2\t\t\n');
    deep(blocks, { 'eDP-1': 1, 'HDMI-A-1': 11 });

    // A monitor the file has not reached yet falls back to where its own
    // workspace happens to be, and only then to the first block.
    assert.equal(M.blockFor(blocks, 'eDP-1', 99), 1);
    assert.equal(M.blockFor(blocks, 'HDMI-A-1', 99), 11);
    assert.equal(M.blockFor(blocks, 'DP-1', 24), 21);
    assert.equal(M.blockFor(blocks, 'DP-1', 0), 1);
    assert.equal(M.blockFor(null, 'DP-1', undefined), 1);
  });

  it('uses the block it is given for a monitor', () => {
    const workspaces = { values: [workspace(12, 'HDMI-A-1')] };
    const slots = M.monitorSlots(workspaces, 'HDMI-A-1', false, { block: 11 }).slots;
    deep(slots.map(s => s.slot), [2]);
    deep(slots.map(s => s.id), [12]);
  });
});

describe('closed spaces', () => {
  const workspaces = { values: [workspace(2, 'eDP-1'), workspace(5, 'eDP-1')] };

  it('drops a slot the monitor closed', () => {
    const open = M.monitorSlots(workspaces, 'eDP-1', true, { minSpaces: 4 });
    deep(open.slots.map(s => s.slot), [1, 2, 3, 5]);

    const closed = M.monitorSlots(workspaces, 'eDP-1', true, { minSpaces: 4, hidden: [2, 6] });
    deep(closed.slots.map(s => s.slot), [1, 3, 4, 5]);
  });

  it('never hides a space that is in a group on the row it belongs to', () => {
    const config = G.normalize({ groups: [{ name: 'work', label: 'Day job', slots: [1, 2, 3] }] }).config;
    const rows = M.buildRows(config, workspaces, 'eDP-1', true, { minSpaces: 3, hidden: [2] });
    deep(rows.map(r => r.label), ['Day job', 'Default']);
    deep(rows[0].cards.map(c => c.slot), [1, 3]);
  });

  it('hides nothing when nothing was closed', () => {
    const rows = M.buildRows(G.defaultConfig(), workspaces, 'eDP-1', true, { minSpaces: 2 });
    deep(rows.map(r => r.label), ['Default']);
  });
});

describe('IPC events', () => {
  it('splits a payload, preferring parse() when the build has it', () => {
    deep(M.eventArgs({ data: '0x1,7,blender,Title' }, 4), ['0x1', '7', 'blender', 'Title']);
    deep(M.eventArgs({ parse: () => ['0x1', '7'], data: 'ignored' }, 2), ['0x1', '7']);
    deep(M.eventArgs({ parse: () => { throw new Error('nope'); }, data: 'a,b' }, 2), ['a', 'b']);
    deep(M.eventArgs(null, 2), []);
    deep(M.eventArgs({}, 2), ['']);
  });

  it('reads an openwindow, keeping a title that has commas in it', () => {
    const args = M.openWindowArgs({ data: '0xABC,7,blender,Scene - cut, then render' });
    assert.equal(args.address, '0xabc');
    assert.equal(args.workspace, 7);
    assert.equal(args.appId, 'blender');
    assert.equal(args.title, 'Scene - cut, then render');
  });

  it('shrugs at an event that says nothing', () => {
    const args = M.openWindowArgs({ data: '' });
    assert.equal(args.address, '');
    assert.equal(args.workspace, 0);
    assert.equal(args.appId, '');
  });
});
