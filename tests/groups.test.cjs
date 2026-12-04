const { describe, it } = require('node:test');
const { assert, deep, groups } = require('./harness.cjs');

const G = groups();

describe('sanitising', () => {
  it('strips control characters and quotes from labels', () => {
    assert.equal(G.sanitizeLabel('  Day\tjob  '), 'Dayjob');
    assert.equal(G.sanitizeLabel('say "hi"'), 'say hi');
    assert.equal(G.sanitizeLabel('a\x00b\x7fc'), 'abc');
  });

  it('truncates labels on codepoints, not bytes', () => {
    const long = G.sanitizeLabel('🦀'.repeat(40));
    assert.equal([...long].length, 32);
    assert.equal(long, '🦀'.repeat(32));
  });

  it('turns a label into a safe id', () => {
    assert.equal(G.sanitizeName('Day Job'), 'day-job');
    assert.equal(G.sanitizeName('../../etc/passwd'), 'etc-passwd');
    assert.equal(G.sanitizeName('$$$'), '');
  });

  it('accepts only real colours', () => {
    assert.equal(G.sanitizeColor('#7AA2F7', '#fff'), '#7aa2f7');
    assert.equal(G.sanitizeColor('#abc', ''), '#abc');
    assert.equal(G.sanitizeColor('red', '#123456'), '#123456');
    assert.equal(G.sanitizeColor('#12345', ''), '');
  });

  it('keeps only slots 1..10, unique and sorted', () => {
    deep(G.sanitizeSlots([3, '1', 3, 0, 11, 2.4, 'x']), [1, 2, 3]);
  });
});

describe('normalize', () => {
  it('accepts a hand-written config', () => {
    const result = G.normalize({
      settings: { previews: 'icons', minSpaces: 6, bogus: 1 },
      groups: [
        { name: 'work', label: 'Day job', slots: [1, 2, 3], color: '#7aa2f7', names: { 1: 'pi' } },
      ],
    });
    deep(result.problems, []);
    assert.equal(result.config.groups[0].name, 'work');
    assert.equal(result.config.settings.previews, 'icons');
    assert.equal(result.config.settings.minSpaces, 6);
    assert.equal(result.config.settings.density, 'comfortable');
    assert.equal(result.config.groups[0].names['1'], 'pi');
  });

  it('gives a group without a label a name and a slot', () => {
    const result = G.normalize({ groups: [{ slots: [4] }] });
    assert.equal(result.config.groups[0].name, 'group1');
    assert.equal(result.config.groups[0].label, 'group1');
  });

  it('refuses to let two groups own one slot', () => {
    const result = G.normalize({
      groups: [
        { name: 'a', label: 'A', slots: [1, 2] },
        { name: 'b', label: 'B', slots: [2, 3] },
      ],
    });
    assert.equal(result.config.groups.length, 2);
    deep(result.config.groups[1].slots, [3]);
    assert.equal(result.problems.length, 1);
    assert.match(result.problems[0], /already belongs to 'a'/);
  });

  it('drops a group whose slots are all taken', () => {
    const result = G.normalize({ groups: [{ name: 'a', slots: [1] }, { name: 'b', slots: [1] }] });
    assert.equal(result.config.groups.length, 1);
  });

  it('survives garbage', () => {
    deep(G.parseConfig('{ not json').config.groups, []);
    deep(G.parseConfig('null').config.groups, []);
    deep(G.parseConfig('[1,2]').config.groups, []);
    assert.equal(G.parseConfig('{"groups":"nope"}').problems.length, 1);
  });

  it('round-trips through serialize', () => {
    const original = G.normalize({
      groups: [{ name: 'work', label: 'Day job', slots: [1, 2], color: '#7aa2f7', names: { 2: 'mail' } }],
    }).config;
    const text = G.serializeConfig(original);
    const again = G.parseConfig(text);
    deep(again.problems, []);
    deep(again.config, original);
    assert.match(text, /\n$/);
  });
});

describe('lookups', () => {
  const config = G.normalize({
    groups: [
      { name: 'work', slots: [1, 2, 3], names: { 2: 'mail' } },
      { name: 'comms', slots: [5] },
    ],
  }).config;

  it('finds the group that owns a slot', () => {
    assert.equal(G.groupOfSlot(config, 3).name, 'work');
    assert.equal(G.groupOfSlot(config, 4), null);
  });

  it('lists free slots', () => {
    deep(G.freeSlots(config), [4, 6, 7, 8, 9, 10]);
  });

  it('names a space or falls back to its number', () => {
    assert.equal(G.spaceLabel(config, G.findGroup(config, 'work'), 2), 'mail');
    assert.equal(G.spaceLabel(config, G.findGroup(config, 'work'), 1), '');
  });
});

describe('operations', () => {
  const base = () => G.normalize({
    groups: [
      { name: 'work', label: 'Work', slots: [1, 2], color: '#7aa2f7' },
      { name: 'comms', label: 'Comms', slots: [3, 4], color: '#9ece6a' },
    ],
  }).config;

  // A fixture where one group is down to its last space.
  const tight = () => G.normalize({
    groups: [
      { name: 'work', label: 'Work', slots: [1] },
      { name: 'comms', label: 'Comms', slots: [3, 4] },
    ],
  }).config;

  it('adds a group on the lowest free slot with the next palette colour', () => {
    const result = G.addGroup(base(), { label: 'Side project' });
    assert.equal(result.problem, '');
    const added = result.config.groups[2];
    assert.equal(added.slots[0], 5);
    assert.equal(added.color, G.PALETTE[2]);
    assert.equal(added.name, 'group1'); // first unused id, not a count
    assert.equal(added.label, 'Side project');
  });

  it('refuses a group when every slot is claimed', () => {
    let config = base();
    for (const slot of G.freeSlots(config)) {
      config = G.addGroup(config, { label: 'Extra ' + slot, slots: [slot] }).config;
    }
    const result = G.addGroup(config, { label: 'Nowhere' });
    assert.match(result.problem, /every space is in a group/);
    assert.equal(result.config.groups.length, config.groups.length);
  });

  it('moves a slot between groups', () => {
    const result = G.assignSlot(base(), 4, 'work');
    deep(G.findGroup(result.config, 'work').slots, [1, 2, 4]);
    deep(G.findGroup(result.config, 'comms').slots, [3]);
  });

  it('will not strip the last space off a group', () => {
    const result = G.assignSlot(tight(), 1, 'comms');
    assert.match(result.problem, /keeps at least one space/);
    deep(result.config.groups[0].slots, [1]);
  });

  it('releasing a slot to the pool is allowed', () => {
    const result = G.assignSlot(base(), 2, '');
    deep(G.findGroup(result.config, 'work').slots, [1]);
    assert.equal(G.groupOfSlot(result.config, 2), null);
  });

  it('renames and recolours', () => {
    let result = G.renameGroup(base(), 'work', 'Day job');
    assert.equal(G.findGroup(result.config, 'work').label, 'Day job');
    result = G.recolorGroup(result.config, 'work', '#ff0000');
    assert.equal(G.findGroup(result.config, 'work').color, '#ff0000');
    assert.match(G.renameGroup(result.config, 'work', '   ').problem, /needs a name/);
  });

  it('removes a group and frees its slots', () => {
    const result = G.removeGroup(base(), 'work');
    assert.equal(result.config.groups.length, 1);
    assert.equal(G.groupOfSlot(result.config, 1), null);
  });

  it('adds and removes spaces', () => {
    let result = G.addSpace(base(), 'work');
    deep(G.findGroup(result.config, 'work').slots, [1, 2, 5]);
    result = G.removeSpace(result.config, 'work', 5);
    deep(G.findGroup(result.config, 'work').slots, [1, 2]);
    assert.match(G.removeSpace(tight(), 'work', 1).problem, /at least one space/);
  });

  it('names spaces inside a group and in the pool', () => {
    let result = G.setSpaceName(base(), 'work', 1, 'pi');
    assert.equal(G.spaceLabel(result.config, G.findGroup(result.config, 'work'), 1), 'pi');
    result = G.setSpaceName(result.config, '', 7, 'scratch');
    assert.equal(G.unassignedLabel(result.config, 7), 'scratch');
    assert.match(G.setSpaceName(base(), 'work', 9, 'x').problem, /not in the group/);
  });

  it('never mutates the config it was handed', () => {
    const config = base();
    const before = JSON.stringify(config);
    G.addGroup(config, { label: 'x' });
    G.assignSlot(config, 3, 'work');
    G.renameGroup(config, 'work', 'y');
    assert.equal(JSON.stringify(config), before);
  });
});
