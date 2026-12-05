// Groups.js — the workspace-group model for Omission Control.
//
// Pure JavaScript: no QML, no Quickshell, no I/O. Everything here takes plain
// data and returns plain data, which is what lets the whole model be unit
// tested in node (see tests/). The QML side owns the file; this file owns the
// meaning of a group.
//
// A group is a named mode of operation that owns workspace *slots*. A slot is
// the number Omarchy gives a workspace within its monitor's block of ten, so
// slot 3 means workspace 3 on the first monitor and 13 on the second. That is
// what makes one group read the same on every screen.
//
// Copyright 2026 Steve Runion. SPDX-License-Identifier: MIT

.pragma library

var VERSION = 1

var PALETTE = [
  "#7aa2f7", "#9ece6a", "#e0af68", "#f7768e", "#bb9af7",
  "#2ac3de", "#73daca", "#ff9e64", "#c0caf5", "#41a6b6"
]

var MAX_GROUPS = 12
var MAX_SLOTS = 10
var MAX_LABEL = 32
var MAX_NAME = 32

var SETTINGS = {
  previews: ["live", "icon", "off"],
  titles: [true, false],
  wallpaper: [true, false],
  empty: [true, false],
  special: [true, false],
  dim: ["subtle", "medium", "strong"],
  density: ["compact", "comfortable", "large"]
}

var SETTINGS_DEFAULTS = {
  previews: "live",
  titles: true,
  wallpaper: true,
  empty: true,
  special: true,
  dim: "medium",
  density: "comfortable",
  minSpaces: 0
}

// ---------------------------------------------------------------- sanitising

function text(value) {
  return value === undefined || value === null ? "" : String(value)
}

/// A name handed in on the command line arrives either bare (group2) or still
/// wearing the quotes it was written with ("group2"). Both mean the same thing,
/// and only the shell knows which one it sent, so names used as lookups get
/// undressed here rather than at every call site.
function bare(value) {
  return text(value).trim().replace(/^["']+/, "").replace(/["']+$/, "").trim()
}

function codepoints(value) {
  // Array.from splits on codepoints, so an emoji in a group label survives as
  // one character instead of a broken surrogate pair.
  var out = []
  var s = text(value)
  for (var i = 0; i < s.length; i++) {
    var code = s.charCodeAt(i)
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < s.length) {
      out.push(s.slice(i, i + 2))
      i++
    } else {
      out.push(s[i])
    }
  }
  return out
}

function truncate(value, limit) {
  var parts = codepoints(value)
  return parts.length <= limit ? parts.join("") : parts.slice(0, limit).join("")
}

function stripControl(value) {
  var out = ""
  var s = text(value)
  for (var i = 0; i < s.length; i++) {
    var code = s.charCodeAt(i)
    if (code < 32 || code === 127) continue
    if (code === 34 || code === 39 || code === 96) continue
    out += s[i]
  }
  return out.trim()
}

function sanitizeLabel(value) {
  return truncate(stripControl(value), MAX_LABEL)
}

function sanitizeName(value) {
  var s = stripControl(value).toLowerCase().replace(/[^a-z0-9._-]+/g, "-")
  // Leading dots would make a name path-shaped; ids are never allowed to be.
  s = s.replace(/^[-.]+|[-.]+$/g, "")
  return truncate(s, MAX_NAME)
}

function sanitizeColor(value, fallback) {
  var s = text(value).trim().toLowerCase()
  if (/^#[0-9a-f]{6}$/.test(s) || /^#[0-9a-f]{3}$/.test(s)) return s
  return text(fallback)
}

function sanitizeSlot(value) {
  var n = Math.round(Number(value))
  if (!isFinite(n) || n < 1 || n > MAX_SLOTS) return 0
  return n
}

function sanitizeSlots(list) {
  var out = []
  if (!Array.isArray(list)) return out
  for (var i = 0; i < list.length; i++) {
    var slot = sanitizeSlot(list[i])
    if (slot && out.indexOf(slot) === -1) out.push(slot)
  }
  out.sort(function (a, b) { return a - b })
  return out
}

function sanitizeNames(map) {
  var out = {}
  if (!map || typeof map !== "object") return out
  var keys = Object.keys(map)
  for (var i = 0; i < keys.length; i++) {
    var slot = sanitizeSlot(keys[i])
    var label = sanitizeLabel(map[keys[i]])
    if (slot && label) out[String(slot)] = label
  }
  return out
}

function sanitizeMonitor(value) {
  var s = stripControl(bare(value))
  // A connector name, nothing else: no spaces, no shell metacharacters.
  if (!/^[A-Za-z0-9._-]{1,32}$/.test(s)) return ""
  return s
}

// Spaces the user closed on one monitor. Keys are connector names, values are
// slot numbers. See hideSlot for what "closed" means.
function sanitizeHidden(raw) {
  var out = {}
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return out
  var keys = Object.keys(raw)
  for (var i = 0; i < keys.length; i++) {
    var monitor = sanitizeMonitor(keys[i])
    if (!monitor) continue
    var slots = sanitizeSlots(raw[keys[i]])
    if (slots.length > 0) out[monitor] = slots
  }
  return out
}

function clone(value) {
  return JSON.parse(JSON.stringify(value))
}

// ------------------------------------------------------------------- config

function defaultSettings() {
  return clone(SETTINGS_DEFAULTS)
}

function defaultConfig() {
  return {
    version: VERSION,
    settings: defaultSettings(),
    groups: [],
    spaces: {},
    defaultSlots: [],
    hidden: {}
  }
}

function sanitizeSettings(raw) {
  var out = defaultSettings()
  if (!raw || typeof raw !== "object") return out
  var keys = Object.keys(SETTINGS)
  for (var i = 0; i < keys.length; i++) {
    var key = keys[i]
    var value = raw[key]
    if (value === undefined) continue
    // Settings also arrive from the CLI, where everything is a string.
    if (value === "true") value = true
    else if (value === "false") value = false
    // "icons" was the value for a while and is in people's configs and shell
    // history; it means the same thing.
    if (key === "previews" && value === "icons") value = "icon"
    if (SETTINGS[key].indexOf(value) !== -1) out[key] = value
  }
  var min = Math.round(Number(raw.minSpaces))
  if (isFinite(min) && min >= 0 && min <= MAX_SLOTS) out.minSpaces = min
  return out
}

function sanitizeGroup(raw, index, problems) {
  if (!raw || typeof raw !== "object") {
    problems.push("group " + index + ": not an object, skipped")
    return null
  }

  var name = sanitizeName(raw.name || raw.label)
  var label = sanitizeLabel(raw.label || raw.name)
  if (!name) name = "group" + (index + 1)
  if (!label) label = name

  var slots = sanitizeSlots(raw.slots)
  if (slots.length === 0) {
    problems.push("group '" + name + "': no usable slots (1-" + MAX_SLOTS + "), skipped")
    return null
  }

  return {
    name: name,
    label: label,
    color: sanitizeColor(raw.color, PALETTE[index % PALETTE.length]),
    monitor: sanitizeMonitor(raw.monitor),
    slots: slots,
    names: sanitizeNames(raw.names)
  }
}

// normalize(raw) -> { config, problems }. Never throws, never trusts: a config
// written by hand, half-written by a crash, or edited by another program all
// produce something usable plus a list of what was dropped.
function normalize(raw) {
  var problems = []
  // An array parses as an object in JavaScript, and a config that is an array
  // is a broken file rather than an empty one: saying so is the difference
  // between "the plugin could not read your groups" and quietly drawing none.
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) {
    return {
      config: defaultConfig(),
      problems: ["config is not a JSON object; keeping the file alone"],
      usable: false
    }
  }

  var config = {
    version: VERSION,
    settings: sanitizeSettings(raw.settings),
    groups: [],
    spaces: sanitizeNames(raw.spaces),
    defaultSlots: sanitizeSlots(raw.defaultSlots),
    hidden: sanitizeHidden(raw.hidden)
  }

  var claimed = {}
  var used = {}
  var list = Array.isArray(raw.groups) ? raw.groups : []
  if (!Array.isArray(raw.groups) && raw.groups !== undefined) {
    problems.push("groups is not a list; ignored")
  }

  for (var i = 0; i < list.length && config.groups.length < MAX_GROUPS; i++) {
    var group = sanitizeGroup(list[i], i, problems)
    if (!group) continue

    if (used[group.name]) {
      problems.push("group '" + group.name + "': duplicate name, later one skipped")
      continue
    }

    var kept = []
    for (var s = 0; s < group.slots.length; s++) {
      var slot = group.slots[s]
      if (claimed[slot]) {
        problems.push("group '" + group.name + "': slot " + slot
          + " already belongs to '" + claimed[slot] + "', dropped")
        continue
      }
      claimed[slot] = group.name
      kept.push(slot)
    }

    if (kept.length === 0) {
      problems.push("group '" + group.name + "': every slot was already claimed, skipped")
      continue
    }

    group.slots = kept
    used[group.name] = true
    config.groups.push(group)
  }

  if (list.length > MAX_GROUPS) {
    problems.push("more groups than " + MAX_GROUPS + "; the extras were dropped")
  }

  // Nothing here forgets a deleted space: a slot a group holds may still be
  // deleted on one monitor, and clearing hidden entries that look claimed would
  // undo that on every read. Claiming a slot clears its deletion where it
  // happens, in assignSlot and addSpace.
  return { config: config, problems: problems, usable: true }
}

function parseConfig(textValue) {
  var raw = null
  try {
    raw = JSON.parse(textValue)
  } catch (error) {
    return {
      config: defaultConfig(),
      problems: ["config is not valid JSON; keeping the file alone"],
      usable: false
    }
  }
  return normalize(raw)
}

function serializeConfig(config) {
  var out = {
    version: VERSION,
    settings: sanitizeSettings(config.settings),
    groups: [],
    spaces: sanitizeNames(config.spaces),
    defaultSlots: sanitizeSlots(config.defaultSlots),
    hidden: sanitizeHidden(config.hidden)
  }
  var groups = Array.isArray(config.groups) ? config.groups : []
  for (var i = 0; i < groups.length; i++) {
    var group = groups[i]
    out.groups.push({
      name: group.name,
      label: group.label,
      color: group.color,
      monitor: group.monitor || "",
      slots: group.slots,
      names: group.names || {}
    })
  }
  return JSON.stringify(out, null, 2) + "\n"
}

// ---------------------------------------------------------------- lookups

function findGroup(config, name) {
  var groups = Array.isArray(config.groups) ? config.groups : []
  var want = text(bare(name)).toLowerCase()
  for (var i = 0; i < groups.length; i++) {
    if (groups[i].name === want) return groups[i]
  }
  return null
}

function groupOfSlot(config, slot) {
  var groups = Array.isArray(config.groups) ? config.groups : []
  for (var i = 0; i < groups.length; i++) {
    if (groups[i].slots.indexOf(Number(slot)) !== -1) return groups[i]
  }
  return null
}

function claimedSlots(config) {
  var out = {}
  var groups = Array.isArray(config.groups) ? config.groups : []
  for (var i = 0; i < groups.length; i++) {
    var slots = groups[i].slots
    for (var s = 0; s < slots.length; s++) out[slots[s]] = groups[i].name
  }
  return out
}

function freeSlots(config) {
  var claimed = claimedSlots(config)
  var spare = sanitizeSlots(config.defaultSlots)
  var out = []
  for (var slot = 1; slot <= MAX_SLOTS; slot++) {
    if (claimed[slot] || spare.indexOf(slot) !== -1) continue
    out.push(slot)
  }
  return out
}

function nextGroupName(config) {
  var taken = {}
  var groups = Array.isArray(config.groups) ? config.groups : []
  for (var i = 0; i < groups.length; i++) taken[groups[i].name] = true
  for (var n = 1; n <= 999; n++) {
    var candidate = "group" + n
    if (!taken[candidate]) return candidate
  }
  return "group" + Date.now()
}

function nextColor(config) {
  var used = {}
  var groups = Array.isArray(config.groups) ? config.groups : []
  for (var i = 0; i < groups.length; i++) used[text(groups[i].color).toLowerCase()] = true
  for (var p = 0; p < PALETTE.length; p++) {
    if (!used[PALETTE[p]]) return PALETTE[p]
  }
  return PALETTE[groups.length % PALETTE.length]
}

function spaceLabel(config, group, slot) {
  // The card already wears its slot number in the badge; the label is only for
  // a name a person chose.
  if (group && group.names && group.names[String(slot)]) return group.names[String(slot)]
  return ""
}

// -------------------------------------------------------------- operations
// Every operation returns { config, problem }. A problem means nothing
// changed; the caller shows it and keeps the old model.

function setSetting(config, key, value) {
  if (!SETTINGS[key] && key !== "minSpaces") return { config: config, problem: "unknown setting" }
  var next = clone(config)
  next.settings = sanitizeSettings(Object.assign({}, config.settings || {}, named(key, value)))
  return { config: next, problem: "" }
}

function named(key, value) {
  var out = {}
  out[key] = value
  return out
}

// Add a group. slots optional: without it the lowest free slot is taken.
function addGroup(config, spec) {
  if (Array.isArray(config.groups) && config.groups.length >= MAX_GROUPS) {
    return { config: config, problem: "Omission Control groups top out at " + MAX_GROUPS }
  }

  var request = spec || {}
  var label = sanitizeLabel(request.label) || "Group " + (config.groups.length + 1)
  var slots = sanitizeSlots(request.slots)

  if (slots.length === 0) {
    var free = freeSlots(config)
    if (free.length === 0) return { config: config, problem: "every space is in a group already" }
    slots = [free[0]]
  } else {
    var claimed = claimedSlots(config)
    var kept = []
    for (var i = 0; i < slots.length; i++) {
      if (!claimed[slots[i]]) kept.push(slots[i])
    }
    if (kept.length === 0) return { config: config, problem: "those spaces already belong to a group" }
    slots = kept
  }

  var next = clone(config)
  next.groups.push({
    name: sanitizeName(request.name) || nextGroupName(config),
    label: label,
    color: sanitizeColor(request.color, nextColor(config)),
    monitor: sanitizeMonitor(request.monitor),
    slots: slots,
    names: sanitizeNames(request.names)
  })
  return { config: next, problem: "" }
}

function renameGroup(config, name, label) {
  var group = findGroup(config, name)
  if (!group) return { config: config, problem: "no such group" }
  var clean = sanitizeLabel(label)
  if (!clean) return { config: config, problem: "a group needs a name" }

  var next = clone(config)
  findGroup(next, name).label = clean
  return { config: next, problem: "" }
}

function recolorGroup(config, name, color) {
  var group = findGroup(config, name)
  if (!group) return { config: config, problem: "no such group" }
  var clean = sanitizeColor(color, "")
  if (!clean) return { config: config, problem: "not a colour" }

  var next = clone(config)
  findGroup(next, name).color = clean
  return { config: next, problem: "" }
}

function removeGroup(config, name) {
  var group = findGroup(config, name)
  if (!group) return { config: config, problem: "no such group" }

  var next = clone(config)
  var keep = []
  for (var i = 0; i < next.groups.length; i++) {
    if (next.groups[i].name !== group.name) keep.push(next.groups[i])
  }
  next.groups = keep
  return { config: next, problem: "" }
}

// Give a slot to a group (groupName "" means the unassigned pool). The slot
// leaves whatever group held it before; a group never ends up empty, so the
// last space of a group cannot be dragged out.
function assignSlot(config, slot, groupName) {
  slot = sanitizeSlot(slot)
  if (!slot) return { config: config, problem: "not a space number" }

  var target = groupName ? findGroup(config, groupName) : null
  if (groupName && !target) return { config: config, problem: "no such group" }

  var owner = groupOfSlot(config, slot)
  if (target && owner && owner.name === target.name) return { config: config, problem: "" }
  if (!target && !owner) return { config: config, problem: "" }

  var next = clone(config)
  if (owner) detach(next, owner.name, slot)
  if (target) {
    var to = findGroup(next, target.name)
    to.slots.push(slot)
    to.slots.sort(function (a, b) { return a - b })
    reveal(next, slot)
    dropFromDefault(next, slot)
  } else {
    // Released to Default: it stays a space of the set even after its last
    // window closes, which is the difference between a set this plugin owns
    // and one that evaporates whenever Hyprland feels like it.
    keepInDefault(next, slot)
  }
  return { config: next, problem: "" }
}

/// Default is a row of its own, so a space in it is listed, not inferred.
function keepInDefault(next, slot) {
  var spare = sanitizeSlots(next.defaultSlots)
  if (spare.indexOf(slot) === -1) {
    spare.push(slot)
    spare.sort(function (a, b) { return a - b })
  }
  next.defaultSlots = spare
}

function dropFromDefault(next, slot) {
  next.defaultSlots = sanitizeSlots(next.defaultSlots).filter(function (value) {
    return value !== slot
  })
}

/// A slot a group has taken is on the grid again, so no monitor keeps it hidden.
function reveal(next, slot) {
  var hidden = next.hidden || {}
  var monitors = Object.keys(hidden)
  for (var i = 0; i < monitors.length; i++) {
    var left = hidden[monitors[i]].filter(function (value) { return value !== slot })
    if (left.length > 0) hidden[monitors[i]] = left
    else delete hidden[monitors[i]]
  }
}

/// Take a space out of the group that holds it.
///
/// A group that loses its last space does not stay behind as an empty row: it
/// goes with the space, the same way it goes when its last space is deleted. A
/// group is a mode of operation, and a mode with no room in it is not a mode.
function detach(next, ownerName, slot) {
  var from = findGroup(next, ownerName)
  if (!from) return
  from.slots = from.slots.filter(function (value) { return value !== slot })
  if (from.names) delete from.names[String(slot)]
  if (from.slots.length === 0)
    next.groups = next.groups.filter(function (group) { return group.name !== from.name })
}

/// Give a group another space.
///
/// `occupied` lists the slot numbers that already have windows in them. A plus
/// button means "another room, empty", so an empty slot is preferred; only when
/// every free slot is lived in does a space with windows in it get pulled in.
function addSpace(config, name, occupied) {
  var toDefault = !name || bare(name) === ""
  var group = findGroup(config, name)
  if (!toDefault && !group) return { config: config, problem: "no such group" }
  var free = freeSlots(config)
  if (free.length === 0) return { config: config, problem: "all " + MAX_SLOTS + " spaces are in a group" }

  // An empty room if there is one. Every free slot has windows in it only when
  // the whole grid is busy, and then moving one in is the only thing to do.
  var slot = free[0]
  var busy = {}
  if (Array.isArray(occupied)) {
    for (var o = 0; o < occupied.length; o++) busy[Number(occupied[o])] = true
    for (var f = 0; f < free.length; f++) {
      if (!busy[free[f]]) { slot = free[f]; break }
    }
  }

  var next = clone(config)
  if (toDefault) {
    keepInDefault(next, slot)
  } else {
    var target = findGroup(next, name)
    target.slots.push(slot)
    target.slots.sort(function (a, b) { return a - b })
  }
  reveal(next, slot)
  return { config: next, problem: "" }
}

/// Take a space out of the group that lists it, or out of Default.
function removeSpace(config, name, slot) {
  slot = sanitizeSlot(slot)
  if (!slot) return { config: config, problem: "not a space number" }

  if (!name || bare(name) === "") {
    if (sanitizeSlots(config.defaultSlots).indexOf(slot) === -1)
      return { config: config, problem: "that space is not in Default" }
    var pool = clone(config)
    dropFromDefault(pool, slot)
    return { config: pool, problem: "" }
  }

  var group = findGroup(config, name)
  if (!group) return { config: config, problem: "no such group" }
  if (group.slots.indexOf(slot) === -1) return { config: config, problem: "that space is not in the group" }

  var next = clone(config)
  detach(next, group.name, slot)
  return { config: next, problem: "" }
}

// Name one space. groupName "" names a slot in the unassigned pool, which is
// kept in a group-less "spaces" map on the config.
function setSpaceName(config, groupName, slot, label) {
  slot = sanitizeSlot(slot)
  if (!slot) return { config: config, problem: "not a space number" }
  var clean = sanitizeLabel(label)

  var next = clone(config)
  var group = groupName ? findGroup(next, groupName) : null
  if (group) {
    if (group.slots.indexOf(slot) === -1) return { config: config, problem: "that space is not in the group" }
    if (!next.groups) next.groups = []
    var target = findGroup(next, groupName)
    if (!target.names) target.names = {}
    if (clean) target.names[String(slot)] = clean
    else delete target.names[String(slot)]
    return { config: next, problem: "" }
  }

  if (!next.spaces) next.spaces = {}
  if (clean) next.spaces[String(slot)] = clean
  else delete next.spaces[String(slot)]
  return { config: next, problem: "" }
}

function unassignedLabel(config, slot) {
  if (config.spaces && config.spaces[String(slot)]) return config.spaces[String(slot)]
  return ""
}

// ------------------------------------------------------------ closing spaces
//
// Hyprland has no "delete workspace": Omarchy pins a block of ten to every
// monitor, so the workspace is always there whether it is used or not. What a
// user means by deleting one is: close what is in it and stop showing it. That
// is what `hidden` records, per monitor, and it is only ever a suppression —
// the view drops a hidden slot while it is empty and shows it again the moment
// something is open on it, so nothing can be hidden away with windows in it.

function hiddenSlots(config, monitorName) {
  var hidden = config && config.hidden ? config.hidden[monitorName] : null
  return Array.isArray(hidden) ? hidden.slice() : []
}

function isHidden(config, monitorName, slot) {
  return hiddenSlots(config, monitorName).indexOf(Number(slot)) !== -1
}

function addHidden(next, monitorName, slot) {
  if (!next.hidden || typeof next.hidden !== "object") next.hidden = {}
  var list = Array.isArray(next.hidden[monitorName]) ? next.hidden[monitorName] : []
  if (list.indexOf(slot) === -1) list.push(slot)
  next.hidden[monitorName] = sanitizeSlots(list)
}

/// Take a slot out of its group (deleting the group if that was its last space)
/// and hide it on one monitor.
function hideSlot(config, monitorName, slot) {
  var monitor = sanitizeMonitor(monitorName)
  if (!monitor) return { config: config, problem: "not a monitor name" }
  slot = sanitizeSlot(slot)
  if (!slot) return { config: config, problem: "not a space number" }

  var next = clone(config)
  var keep = []
  var groups = Array.isArray(next.groups) ? next.groups : []
  for (var i = 0; i < groups.length; i++) {
    var group = groups[i]
    if (group.slots.indexOf(slot) === -1) {
      keep.push(group)
      continue
    }
    // Deleting a space on one screen does not take it away from another. A
    // group pinned to this monitor loses the slot for good (and dissolves if
    // that was its last); a group that belongs to every monitor keeps it and
    // simply does not draw it here, which is what the hidden list is for.
    if (group.monitor !== monitor) {
      keep.push(group)
      continue
    }
    group.slots = group.slots.filter(function (value) { return value !== slot })
    if (group.names) delete group.names[String(slot)]
    // A group with no spaces left is not a mode of operation any more.
    if (group.slots.length > 0) keep.push(group)
  }
  next.groups = keep
  addHidden(next, monitor, slot)
  return { config: next, problem: "" }
}

/// Bring a closed space back: it shows again as an empty space in Default.
function showSlot(config, monitorName, slot) {
  var monitor = sanitizeMonitor(monitorName)
  if (!monitor) return { config: config, problem: "not a monitor name" }
  slot = sanitizeSlot(slot)
  if (!slot) return { config: config, problem: "not a space number" }
  if (!isHidden(config, monitor, slot)) return { config: config, problem: "" }

  var next = clone(config)
  next.hidden[monitor] = next.hidden[monitor].filter(function (value) { return value !== slot })
  if (next.hidden[monitor].length === 0) delete next.hidden[monitor]
  // It comes back where it was put: Default, as a space of the set rather than
  // a gap Hyprland happens to be leaving open.
  keepInDefault(next, slot)
  return { config: next, problem: "" }
}

/// Delete a whole group by deleting every space in it. The caller closes the
/// windows first; this only moves the model.
function removeGroupAndSpaces(config, name, monitorName) {
  var group = findGroup(config, name)
  if (!group) return { config: config, problem: "no such group" }
  var monitor = sanitizeMonitor(monitorName)

  var next = clone(config)
  var slots = findGroup(next, group.name).slots.slice()
  next.groups = (next.groups || []).filter(function (value) { return value.name !== group.name })
  if (monitor) {
    for (var i = 0; i < slots.length; i++) addHidden(next, monitor, slots[i])
  }
  return { config: next, problem: "" }
}
