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
    // "icons" was the old spelling and is in people's configs; it means icon.
    assert.equal(result.config.settings.previews, 'icon');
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

  // A file the plugin cannot read is not the same as a file with nothing in it,
  // and saying so is what keeps a broken file from being overwritten with an
  // empty group table.
  it('says which files it cannot read at all', () => {
    assert.equal(G.parseConfig('{ not json').usable, false);
    assert.equal(G.parseConfig('[1,2]').usable, false);
    assert.equal(G.parseConfig('{}').usable, true);
    assert.equal(G.parseConfig('{"groups":[]}').usable, true);
    assert.equal(G.parseConfig('{"groups":"nope"}').usable, true);
    assert.ok(G.parseConfig('[1,2]').problems.length > 0);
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

  it('takes the group with it when its last space moves out', () => {
    const result = G.assignSlot(tight(), 1, 'comms');
    assert.equal(result.problem, '');
    assert.equal(G.findGroup(result.config, 'work'), null);
    deep(G.findGroup(result.config, 'comms').slots, [1, 3, 4]);
  });

  it('a group emptied into Default goes too, which is how a mode ends', () => {
    const result = G.assignSlot(tight(), 1, '');
    assert.equal(result.problem, '');
    assert.equal(G.findGroup(result.config, 'work'), null);
    assert.equal(G.groupOfSlot(result.config, 1), null);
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
    // Taking the only space a group has back ends the group.
    const dissolved = G.removeSpace(tight(), 'work', 1);
    assert.equal(dissolved.problem, '');
    assert.equal(G.findGroup(dissolved.config, 'work'), null);
    assert.equal(G.groupOfSlot(dissolved.config, 1), null);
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

describe('closing spaces', () => {
  const base = () => G.normalize({
    groups: [
      { name: 'work', label: 'Day job', slots: [1, 2, 3] },
      { name: 'comms', label: 'Comms', slots: [4] }
    ],
    spaces: { '7': 'the CAD one' }
  }).config;

  // Deleting a space on one screen does not take it away from the other, so
  // the slot stays in the set and the monitor's hidden list is what hides it.
  // Only a group pinned to the monitor it was deleted on loses it for good.
  it('hides the space on that monitor and leaves the group alone', () => {
    const result = G.hideSlot(base(), 'eDP-1', 2);
    assert.equal(result.problem, '');
    deep(G.findGroup(result.config, 'work').slots, [1, 2, 3]);
    deep(G.hiddenSlots(result.config, 'eDP-1'), [2]);
    deep(G.hiddenSlots(result.config, 'HDMI-A-1'), []);
  });

  it('dissolves a group pinned to that monitor when its last space goes', () => {
    const pinned = G.normalize({
      groups: [{ name: 'comms', label: 'Comms', slots: [4], monitor: 'eDP-1' }]
    }).config
    const result = G.hideSlot(pinned, 'eDP-1', 4);
    assert.equal(G.findGroup(result.config, 'comms'), null);
    deep(G.hiddenSlots(result.config, 'eDP-1'), [4]);
  });

  it('keeps a group that belongs to every monitor, and its space with it', () => {
    const result = G.hideSlot(base(), 'eDP-1', 4);
    deep(G.findGroup(result.config, 'comms').slots, [4]);
    deep(G.hiddenSlots(result.config, 'eDP-1'), [4]);
  });

  it('keeps the name a deleted space was given', () => {
    const named = G.setSpaceName(base(), '', 7, 'the CAD one').config;
    const result = G.hideSlot(named, 'eDP-1', 7);
    assert.equal(G.unassignedLabel(result.config, 7), 'the CAD one');
    assert.equal(G.unassignedLabel(G.showSlot(result.config, 'eDP-1', 7).config, 7), 'the CAD one');
  });

  it('refuses a monitor it cannot name and a slot that is not one', () => {
    assert.match(G.hideSlot(base(), '', 1).problem, /monitor/);
    assert.match(G.hideSlot(base(), 'eDP-1; rm -rf /', 1).problem, /monitor/);
    assert.match(G.hideSlot(base(), 'eDP-1', 0).problem, /space number/);
    assert.match(G.hideSlot(base(), 'eDP-1', 11).problem, /space number/);
  });

  it('brings a space back and stops recording it', () => {
    const closed = G.hideSlot(base(), 'eDP-1', 2).config;
    const open = G.showSlot(closed, 'eDP-1', 2).config;
    deep(G.hiddenSlots(open, 'eDP-1'), []);
    assert.equal(open.hidden['eDP-1'], undefined);
    assert.equal(G.showSlot(base(), 'eDP-1', 2).problem, '');
  });

  it('deletes a group and every space in it at once', () => {
    const result = G.removeGroupAndSpaces(base(), 'work', 'eDP-1');
    assert.equal(result.problem, '');
    assert.equal(G.findGroup(result.config, 'work'), null);
    assert.equal(G.findGroup(result.config, 'comms') !== null, true);
    deep(G.hiddenSlots(result.config, 'eDP-1'), [1, 2, 3]);
    assert.match(G.removeGroupAndSpaces(base(), 'nope', 'eDP-1').problem, /no such group/);
  });

  it('survives a round trip through the file', () => {
    const closed = G.hideSlot(base(), 'HDMI-A-1', 3).config;
    const again = G.parseConfig(G.serializeConfig(closed));
    deep(again.config.hidden, { 'HDMI-A-1': [3] });
    assert.equal(again.problems.length, 0);
    deep(again.config.groups.map(g => g.name), ['work', 'comms']);
  });

  it('drops junk out of the hidden map', () => {
    const messy = G.normalize({
      groups: [{ name: 'work', slots: [1] }],
      hidden: { 'eDP-1': [3, 3, 0, 99, '2'], 'bad name!': [1], 'HDMI-A-1': 'nope' }
    }).config;
    deep(messy.hidden, { 'eDP-1': [2, 3] });
  });

  it('keeps unassigned space names across a reload', () => {
    const named = G.setSpaceName(base(), '', 7, 'the CAD one').config;
    const again = G.parseConfig(G.serializeConfig(named));
    assert.equal(G.unassignedLabel(again.config, 7), 'the CAD one');
  });
});

describe('names from the command line', () => {
  const base = () => G.normalize({ groups: [{ name: 'work', label: 'Day job', slots: [1] }] }).config;

  // omarchy-shell passes each argument as it was typed, so a group named with
  // quotes reaches the plugin still wearing them.
  it('finds a group whatever the shell spelled its name with', () => {
    assert.equal(G.findGroup(base(), '"work"').label, 'Day job');
    assert.equal(G.findGroup(base(), ' WORK ').name, 'work');
    assert.equal(G.findGroup(base(), 'nope'), null);
    assert.equal(G.addSpace(base(), '"work"').problem, '');
  });

  it('reads a quoted connector name as the connector it names', () => {
    assert.equal(G.sanitizeMonitor('"eDP-1"'), 'eDP-1');
    assert.equal(G.sanitizeMonitor('eDP-1'), 'eDP-1');
    assert.equal(G.sanitizeMonitor('"eDP-1; rm -rf /"'), '');
  });
});

describe('a claimed space and a deleted space', () => {
  const base = () => G.normalize({
    groups: [{ name: 'work', label: 'Work', slots: [1] }],
    hidden: { 'eDP-1': [1, 2, 6], 'HDMI-A-1': [1] }
  }).config;

  // Reading the file is not allowed to change what the user deleted: a group
  // may hold a space that is deleted on one monitor, and the hidden list is
  // what keeps it off that one screen.
  it('leaves deletions alone when it reads', () => {
    deep(base().hidden, { 'eDP-1': [1, 2, 6], 'HDMI-A-1': [1] });
  });

  // Claiming a space is different: it is put back on every screen at once.
  it('reveals a space that is moved into a group', () => {
    deep(G.assignSlot(base(), 2, 'work').config.hidden, { 'eDP-1': [1, 6], 'HDMI-A-1': [1] });
  });

  it('reveals the space a plus button hands to a group', () => {
    deep(G.addSpace(base(), 'work').config.hidden, { 'eDP-1': [1, 6], 'HDMI-A-1': [1] });
  });

  it('leaves a deleted space deleted while nothing claims it', () => {
    const config = G.normalize({ groups: [], hidden: { 'eDP-1': [6] } }).config;
    deep(config.hidden, { 'eDP-1': [6] });
  });

  it('does not hand the monitor back a space it deleted', () => {
    // The plus button passes the deleted slots in with the busy ones so the
    // space it adds is one the screen is not hiding.
    const config = G.normalize({ groups: [], defaultSlots: [], hidden: { 'eDP-1': [1, 2] } }).config;
    deep(G.addSpace(config, '', [1, 2]).config.defaultSlots, [3]);
    deep(G.addSpace(config, '', [1, 2]).config.hidden, { 'eDP-1': [1, 2] });
  });
});

describe('a plus button adds an empty space', () => {
  const one = (slots) => G.normalize({
    groups: [{ name: 'work', label: 'Work', slots: slots }]
  }).config;

  it('skips a free slot that already has windows in it', () => {
    const result = G.addSpace(one([1]), 'work', [2, 3]);
    deep(G.findGroup(result.config, 'work').slots, [1, 4]);
  });

  it('takes a busy space when every free one is lived in', () => {
    const busy = [4, 5, 6, 7, 8, 9, 10];
    const result = G.addSpace(one([1, 2, 3]), 'work', busy);
    deep(G.findGroup(result.config, 'work').slots, [1, 2, 3, 4]);
  });

  it('still works when nothing is said about windows', () => {
    deep(G.findGroup(G.addSpace(one([1]), 'work').config, 'work').slots, [1, 2]);
  });
});

describe('the set of spaces is the plugin\'s, not Hyprland\'s', () => {
  const base = () => G.normalize({
    groups: [{ name: 'work', label: 'Work', slots: [1, 2] }],
    defaultSlots: [6],
  }).config;

  it('starts with no padding: an empty config offers no spaces of its own', () => {
    assert.equal(G.defaultConfig().settings.minSpaces, 0);
    deep(G.defaultConfig().defaultSlots, []);
  });

  it('keeps minSpaces at zero when the file says zero', () => {
    assert.equal(G.normalize({ settings: { minSpaces: 0 } }).config.settings.minSpaces, 0);
  });

  it('adds a space to Default when asked for a space in no group', () => {
    const result = G.addSpace(base(), '', [1, 2, 6]);
    deep(result.config.defaultSlots, [3, 6]);
    assert.equal(result.problem, '');
  });

  it('will not hand out a slot a group or Default already holds', () => {
    const result = G.addSpace(base(), '');
    deep(result.config.defaultSlots, [3, 6]);
    deep(G.freeSlots(result.config), [4, 5, 7, 8, 9, 10]);
  });

  it('takes a space out of Default again', () => {
    const result = G.removeSpace(base(), '', 6);
    deep(result.config.defaultSlots, []);
    assert.equal(G.removeSpace(base(), '', 7).problem, 'that space is not in Default');
  });

  it('a space released from a group lands in Default', () => {
    const result = G.assignSlot(base(), 2, '');
    deep(G.findGroup(result.config, 'work').slots, [1]);
    deep(result.config.defaultSlots, [2, 6]);
  });

  it('a space taken by a group leaves Default', () => {
    const result = G.assignSlot(base(), 6, 'work');
    deep(G.findGroup(result.config, 'work').slots, [1, 2, 6]);
    deep(result.config.defaultSlots, []);
  });

  it('deleting a space hides it on that monitor and keeps it in the set', () => {
    // Deleting on one screen must not take the space away from another, so the
    // slot stays where it is and the monitor's hidden list is what hides it.
    const gone = G.hideSlot(base(), 'eDP-1', 6);
    deep(gone.config.defaultSlots, [6]);
    deep(gone.config.hidden['eDP-1'], [6]);

    const back = G.showSlot(gone.config, 'eDP-1', 6);
    deep(back.config.defaultSlots, [6]);
    deep(back.config.hidden, {});
  });

  it('takes a space out of a group pinned to that monitor, and dissolves it', () => {
    const config = G.normalize({
      groups: [{ name: 'cad', label: 'CAD', slots: [4], monitor: 'eDP-1' }]
    }).config;
    const gone = G.hideSlot(config, 'eDP-1', 4);
    deep(gone.config.groups, []);
    deep(gone.config.hidden['eDP-1'], [4]);
  });

  it('leaves a group pinned to another monitor alone', () => {
    const config = G.normalize({
      groups: [{ name: 'cad', label: 'CAD', slots: [4], monitor: 'HDMI-A-1' }]
    }).config;
    const gone = G.hideSlot(config, 'eDP-1', 4);
    deep(G.findGroup(gone.config, 'cad').slots, [4]);
    deep(gone.config.hidden['eDP-1'], [4]);
    deep(gone.config.hidden['HDMI-A-1'], undefined);
  });

  it('round-trips Default through the file', () => {
    const text = G.serializeConfig(base());
    deep(G.normalize(JSON.parse(text)).config.defaultSlots, [6]);
  });

  it('drops junk from the list the same way it does from a group', () => {
    deep(G.normalize({ defaultSlots: [3, '4', 0, -2, 99, 1.5, 7] }).config.defaultSlots, [2, 3, 4, 7]);
  });
});

describe('app claims', () => {
  it('keeps a window class and nothing wilder', () => {
    assert.equal(G.sanitizeApp(' Blender '), 'blender');
    assert.equal(G.sanitizeApp('org.wezfurlong.wezterm'), 'org.wezfurlong.wezterm');
    assert.equal(G.sanitizeApp('fire*fox?'), 'fire*fox?');
    assert.equal(G.sanitizeApp('rm -rf $(x)'), 'rm-rfx');
    assert.equal(G.sanitizeApp('1234'), '');
    assert.equal(G.sanitizeApp('a"b`c'), 'abc');
    assert.equal(G.sanitizeApp('   '), '');
    assert.equal([...G.sanitizeApp('x'.repeat(200))].length, G.MAX_APP);
  });

  it('takes a list of classes, or one bare string', () => {
    deep(G.sanitizeApps(['Blender', 'blender', '', 3, 'freecad']), ['blender', 'freecad']);
    deep(G.sanitizeApps('blender'), ['blender']);
    // A class has no spaces in it; a hand-written one that does is sanitised
    // rather than dropped, which is what a paste of a window title amounts to.
    deep(G.sanitizeApps('two words'), ['twowords']);
    deep(G.sanitizeApps(3), []);
    assert.equal(G.sanitizeApps(Array.from({ length: 30 }, (_, i) => 'app' + i)).length, G.MAX_APPS);
  });

  it('keys claims by slot and drops the junk around them', () => {
    deep(G.sanitizeAppMap({ 7: ['blender'], '0': ['x'], 11: ['y'], 3: [], 9: 'freecad' }),
      { 7: ['blender'], 9: ['freecad'] });
  });

  it('matches a class case-insensitively, with * and ?', () => {
    assert.equal(G.appMatches('blender', 'Blender'), true);
    assert.equal(G.appMatches('blender', 'blender-bin'), false);
    assert.equal(G.appMatches('org.kde.*', 'org.kde.dolphin'), true);
    assert.equal(G.appMatches('kitty?', 'kitty2'), true);
    assert.equal(G.appMatches('kitty?', 'kitty'), false);
    assert.equal(G.appMatches('*', 'anything'), true);
    assert.equal(G.appMatches('blender', ''), false);
    assert.equal(G.appMatches('', 'blender'), false);
    // A claim is not a regular expression, and must not be able to act like one.
    assert.equal(G.appMatches('^(a+)+$', 'aaaaaaaaaa'), false);
  });

  const claims = () => G.normalize({
    groups: [
      { name: 'cad', label: 'CAD', slots: [7, 9], apps: { 7: ['blender', 'FreeCAD'] } },
      { name: 'comms', label: 'Comms', slots: [3], apps: { 3: ['firefox'] } },
    ],
    apps: { 5: ['steam'] },
  }).config;

  it('reads claims back out of a hand-written config', () => {
    deep(G.appsOf(claims(), 'cad', 7), ['blender', 'freecad']);
    deep(G.appsOf(claims(), '', 5), ['steam']);
    deep(G.appsOf(claims(), 'cad', 3), []);
    assert.equal(G.appsOf(claims(), 'nope', 7).length, 0);
  });

  it('drops a claim for a space the group does not hold', () => {
    const result = G.normalize({ groups: [{ name: 'cad', slots: [7], apps: { 7: ['blender'], 8: ['x'] } }] });
    deep(G.findGroup(result.config, 'cad').apps, { 7: ['blender'] });
    assert.match(result.problems[0], /spaces it does not hold/);
  });

  it('round-trips claims through the file', () => {
    const text = G.serializeConfig(claims());
    const again = G.parseConfig(text);
    deep(again.problems, []);
    deep(again.config, claims());
  });

  it('pins and unpins, and says nothing when asked twice', () => {
    const config = claims();
    const pinned = G.pinApp(config, 'cad', 9, 'FreeCAD');
    deep(G.appsOf(pinned.config, 'cad', 9), ['freecad']);
    assert.equal(pinned.problem, '');
    assert.equal(G.pinApp(config, 'cad', 7, 'blender').problem, '');
    assert.equal(G.pinApp(config, 'cad', 7, 'blender').config, config,
      'already claimed: the same config back, so nothing is written');
    assert.match(G.pinApp(config, 'cad', 3, 'x').problem, /not in the group/);
    assert.match(G.pinApp(config, 'nope', 7, 'x').problem, /no such group/);
    assert.match(G.pinApp(config, 'cad', 0, 'x').problem, /not a space number/);
    assert.match(G.pinApp(config, 'cad', 7, '$$$').problem, /not an app name/);

    const freed = G.unpinApp(config, 'cad', 7, 'blender');
    deep(G.appsOf(freed.config, 'cad', 7), ['freecad']);
    assert.equal(G.unpinApp(config, 'cad', 7, 'nothing').problem, '');
    assert.equal(G.unpinApp(config, 'cad', 7, 'nothing').config, config);
  });

  it('refuses a space that claims too many apps', () => {
    let config = G.defaultConfig();
    const many = Array.from({ length: G.MAX_APPS }, (_, i) => 'app' + i);
    config = G.normalize({ groups: [{ name: 'a', slots: [1], apps: { 1: many } }] }).config;
    assert.equal(G.appsOf(config, 'a', 1).length, G.MAX_APPS);
    assert.match(G.pinApp(config, 'a', 1, 'one more').problem, /at most/);
  });

  it('says which space wants an app, groups first and Default last', () => {
    deep(G.ruleForApp(claims(), 'blender'), { group: 'cad', slot: 7, claim: 'blender' });
    deep(G.ruleForApp(claims(), 'FREECAD'), { group: 'cad', slot: 7, claim: 'freecad' });
    deep(G.ruleForApp(claims(), 'steam'), { group: '', slot: 5, claim: 'steam' });
    assert.equal(G.ruleForApp(claims(), 'nothing'), null);
    assert.equal(G.ruleForApp(claims(), ''), null);
  });

  it('a claim walks with the space it belongs to', () => {
    const moved = G.assignSlot(claims(), 7, 'comms');
    deep(G.appsOf(moved.config, 'comms', 7), ['blender', 'freecad']);
    deep(G.appsOf(moved.config, 'cad', 7), []);

    const released = G.assignSlot(claims(), 7, '');
    deep(G.appsOf(released.config, '', 7), ['blender', 'freecad']);

    const ungrouped = G.removeGroup(claims(), 'cad');
    deep(G.appsOf(ungrouped.config, '', 7), ['blender', 'freecad']);
    deep(G.appsOf(ungrouped.config, '', 9), []);

    const removed = G.removeSpace(claims(), 'cad', 7);
    deep(G.appsOf(removed.config, '', 7), ['blender', 'freecad']);
  });

  it('a deleted space stops claiming apps', () => {
    const gone = G.hideSlot(claims(), 'eDP-1', 5);
    deep(G.appsOf(gone.config, '', 5), []);
    deep(gone.config.hidden['eDP-1'], [5]);

    const pinned = G.normalize({ groups: [{ name: 'cad', slots: [7], monitor: 'eDP-1', apps: { 7: ['blender'] } }] }).config;
    deep(G.appsOf(G.hideSlot(pinned, 'eDP-1', 7).config, '', 7), []);
  });

  it('flattens every claim for the sweep', () => {
    deep(G.appRules(claims()), [
      { group: 'cad', slot: 7, claim: 'blender' },
      { group: 'cad', slot: 7, claim: 'freecad' },
      { group: 'comms', slot: 3, claim: 'firefox' },
      { group: '', slot: 5, claim: 'steam' },
    ]);
  });
  it('knows whether a space claims an app, glob and all', () => {
    assert.equal(G.isPinned(claims(), 'cad', 7, 'Blender'), true);
    assert.equal(G.isPinned(claims(), 'cad', 9, 'blender'), false);
    assert.equal(G.isPinned(claims(), '', 5, 'steam'), true);
    const glob = G.normalize({ groups: [{ name: 'a', slots: [1], apps: { 1: ['org.kde.*'] } }] }).config;
    assert.equal(G.isPinned(glob, 'a', 1, 'org.kde.dolphin'), true);
    assert.equal(G.isPinned(claims(), 'cad', 7, ''), false);
  });
});
