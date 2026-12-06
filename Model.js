// Model.js — turning live Hyprland state into Omission Control rows.
//
// Pure JavaScript (see Groups.js for why). The geometry and Hyprland-reading
// helpers are vendored from moorgrove.overview (MIT, Copyright 2026 moorgrove)
// under that licence; the row model below is original to Omission Control.
// Vendored parts are marked.
//
// Copyright 2026 Steve Runion. SPDX-License-Identifier: MIT

.pragma library

.import "Groups.js" as Groups

var ADDRESS_PATTERN = /^0x[0-9a-f]{1,16}$/
var WORKSPACE_PATTERN = /^-?[0-9]{1,4}$/
var SPECIAL_PATTERN = /^[A-Za-z0-9_-]{1,32}$/

var DENSITIES = { compact: 400, comfortable: 560, large: 760 }
var DIMS = { subtle: 0.62, medium: 0.85, strong: 0.97 }

// Hyprland numbers a monitor's spaces in a block of ten, so ten is the grid.
var MAX_SLOTS = 10

// Reference aspect the density presets were tuned against. Vendored.
var DENSITY_REFERENCE_ASPECT = 16 / 9

function densityWidth(name) {
  var value = DENSITIES[String(name)]
  return value === undefined ? DENSITIES.comfortable : value
}

function dimAlpha(name) {
  var value = DIMS[String(name)]
  return value === undefined ? DIMS.medium : value
}

function clamp01(value) {
  if (!isFinite(value)) return 0
  return value < 0 ? 0 : (value > 1 ? 1 : value)
}

function isAddress(value) {
  return ADDRESS_PATTERN.test(String(value === undefined ? "" : value).toLowerCase())
}

function isWorkspaceId(value) {
  // Hyprland accepts named and special workspaces; Omission Control only ever
  // dispatches a positive number, so anything else is refused here.
  var id = Number(value)
  return isFinite(id) && id >= 1 && WORKSPACE_PATTERN.test(String(id))
}

function isSpecialName(value) {
  return SPECIAL_PATTERN.test(String(value === undefined ? "" : value))
}

function normalizeAddress(value) {
  var text = String(value === undefined ? "" : value).toLowerCase()
  if (text.indexOf("0x") !== 0) text = "0x" + text
  return isAddress(text) ? text : ""
}

// ------------------------------------------------------- monitor geometry
// Everything below this line up to the row model is vendored from
// moorgrove.overview (MIT).

function reservedInsets(monitor) {
  var none = { left: 0, top: 0, right: 0, bottom: 0 }
  if (!monitor || !monitor.lastIpcObject) return none

  var reserved = monitor.lastIpcObject.reserved
  if (!reserved || reserved.length < 4) return none

  return {
    left: Math.max(0, Number(reserved[0]) || 0),
    top: Math.max(0, Number(reserved[1]) || 0),
    right: Math.max(0, Number(reserved[2]) || 0),
    bottom: Math.max(0, Number(reserved[3]) || 0)
  }
}

// Hyprland's monitor size is in physical pixels; Qt renders this overlay in
// logical ones. A scale below 1 cannot be rendered smaller than 1:1, so it is
// clamped: the panel then covers the screen at 1:1 and the layout is anchored
// from the top instead of overflowing off the bottom.
function monitorFrame(monitor) {
  if (!monitor) return null
  var scale = Number(monitor.scale) || 1
  if (scale < 1) scale = 1
  var width = Number(monitor.width) / scale
  var height = Number(monitor.height) / scale
  if (!(width > 0) || !(height > 0)) return null
  return { x: Number(monitor.x) || 0, y: Number(monitor.y) || 0, width: width, height: height }
}

function windowRect(ipcObject, frame) {
  if (!ipcObject || !frame) return null
  var at = ipcObject.at
  var size = ipcObject.size
  if (!at || !size || at.length < 2 || size.length < 2) return null

  var left = clamp01((Number(at[0]) - frame.x) / frame.width)
  var top = clamp01((Number(at[1]) - frame.y) / frame.height)
  var right = clamp01((Number(at[0]) + Number(size[0]) - frame.x) / frame.width)
  var bottom = clamp01((Number(at[1]) + Number(size[1]) - frame.y) / frame.height)

  if (right <= left || bottom <= top) return null
  return { x: left, y: top, width: right - left, height: bottom - top }
}

function toplevelEntry(toplevel, frame) {
  if (!toplevel) return null
  var ipcObject = toplevel.lastIpcObject
  if (!ipcObject) return null
  if (ipcObject.mapped === false || ipcObject.hidden === true) return null

  var address = normalizeAddress(ipcObject.address)
  if (!address) return null

  var rect = windowRect(ipcObject, frame)
  if (!rect) return null

  return {
    address: address,
    appId: String(ipcObject["class"] || ""),
    title: String(toplevel.title || ipcObject.title || ""),
    floating: ipcObject.floating === true,
    fullscreen: Number(ipcObject.fullscreen) > 0,
    pinned: ipcObject.pinned === true,
    order: Number(ipcObject.focusHistoryID),
    rect: rect,
    toplevel: toplevel
  }
}

function stackOrder(left, right) {
  if (left.floating !== right.floating) return left.floating ? 1 : -1
  var leftOrder = isFinite(left.order) ? left.order : 1e6
  var rightOrder = isFinite(right.order) ? right.order : 1e6
  return rightOrder - leftOrder
}

function windowsOf(workspace, frame) {
  var entries = []
  if (!workspace || !workspace.toplevels) return entries

  var values = workspace.toplevels.values || []
  for (var i = 0; i < values.length; i++) {
    var entry = toplevelEntry(values[i], frame)
    if (entry) entries.push(entry)
  }

  entries.sort(stackOrder)
  return entries
}

// Numeric workspace ids that Hyprland workspace rules bind to a monitor, per
// monitor name. Omarchy pins each monitor to its own block of ten this way.
function boundWorkspaceIds(rules) {
  var map = {}
  if (!Array.isArray(rules)) return map
  for (var i = 0; i < rules.length; i++) {
    var rule = rules[i]
    if (!rule || rule.enabled === false) continue
    var text = String(rule.workspaceString === undefined ? "" : rule.workspaceString)
    var monitor = String(rule.monitor === undefined ? "" : rule.monitor)
    if (!/^[0-9]{1,4}$/.test(text) || !monitor || monitor.indexOf("desc:") === 0) continue
    var id = Number(text)
    if (id <= 0) continue
    if (!map[monitor]) map[monitor] = []
    if (map[monitor].indexOf(id) === -1) map[monitor].push(id)
  }
  for (var name in map) map[name].sort(function (left, right) { return left - right })
  return map
}

function boundElsewhere(bound, screenName) {
  var set = {}
  for (var name in bound) {
    if (name === screenName) continue
    for (var i = 0; i < bound[name].length; i++) set[bound[name][i]] = true
  }
  return set
}

function frameIndexAt(frames, x, y) {
  if (!frames || !isFinite(x) || !isFinite(y)) return -1
  for (var i = 0; i < frames.length; i++) {
    var frame = frames[i]
    if (!frame) continue
    if (x >= frame.x && y >= frame.y && x < frame.x + frame.width && y < frame.y + frame.height) return i
  }
  return -1
}

function matches(entry, filter) {
  var needle = String(filter || "").trim().toLowerCase()
  if (!needle) return true
  return (entry.title || "").toLowerCase().indexOf(needle) !== -1
    || (entry.appId || "").toLowerCase().indexOf(needle) !== -1
}

// ------------------------------------------------------------- slot maths

// Omarchy gives every monitor a block of ten workspace numbers. The slot is
// the position inside that block, which is what a group owns.
function slotOf(workspaceId) {
  var id = Number(workspaceId)
  if (!isFinite(id) || id < 1) return 0
  return (id - 1) % 10 + 1
}

function workspaceIdForSlot(slot, blockStart) {
  slot = Groups.sanitizeSlot(slot)
  if (!slot) return 0
  return blockStart + slot - 1
}

// The block a monitor starts at, from the ids its rules bind (1, 11, 21...).
function monitorBlock(bound, monitorName) {
  var ids = bound && bound[monitorName] ? bound[monitorName] : []
  if (ids.length === 0) return 1
  var lowest = ids[0]
  for (var i = 1; i < ids.length; i++) if (ids[i] < lowest) lowest = ids[i]
  return Math.floor((lowest - 1) / 10) * 10 + 1
}

/// Omarchy gives every monitor its own block of ten and writes the hand-out to
/// a state file the bar reads too: one line per monitor, tab-separated
/// "index \t connector \t description". Hyprland's workspace rules say nothing
/// about it — on a real Omarchy box there are none — so this is where the
/// block actually comes from. Values are the block's first workspace id.
function parseMonitorBlocks(textValue) {
  var out = {}
  var lines = String(textValue || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var fields = lines[i].split("\t")
    if (fields.length < 3 || String(fields[1]) === "") continue
    var index = Number(fields[0])
    if (!isFinite(index) || index < 0) continue
    out[String(fields[1])] = Math.floor(index) * 10 + 1
  }
  return out
}

/// Where a monitor's ten ids start: what the state file says, failing that the
/// block its own focused workspace happens to be in while the file catches up,
/// failing that the first block.
function blockFor(blocks, monitorName, activeWorkspaceId) {
  var fromFile = blocks ? blocks[monitorName] : undefined
  if (fromFile !== undefined && fromFile !== null && Number(fromFile) > 0) return Number(fromFile)
  var id = Number(activeWorkspaceId)
  if (id > 0) return Math.floor((id - 1) / 10) * 10 + 1
  return 1
}

// ------------------------------------------------------------- IPC events
//
// Quickshell passes a Hyprland IPC event across as an object with a name and
// the raw payload; newer builds also offer parse(), which splits the payload
// for you. Omarchy's own shell tries parse first and falls back to splitting
// the payload itself, so this does the same rather than betting on one.

function eventArgs(event, count) {
  if (!event) return []
  if (typeof event.parse === "function") {
    try {
      var parsed = event.parse(count)
      if (Array.isArray(parsed) && parsed.length > 0) return parsed
    } catch (error) {
      // Whatever it was, the payload is still there to split.
    }
  }
  var parts = String(event.data === undefined ? "" : event.data).split(",")
  // The last field is whatever an app chooses to call itself and is full of
  // commas, so it keeps the remainder rather than being cut up.
  if (count > 0 && parts.length > count)
    parts = parts.slice(0, count - 1).concat([parts.slice(count - 1).join(",")])
  return parts
}

/// An openwindow event is "address,workspace id,class,title".
function openWindowArgs(event) {
  var parts = eventArgs(event, 4)
  return {
    address: normalizeAddress(parts[0]),
    workspace: Number(parts[1]) || 0,
    appId: String(parts[2] === undefined ? "" : parts[2]).trim(),
    title: String(parts[3] === undefined ? "" : parts[3]).trim(),
  }
}

// --------------------------------------------------------------- the rows

// Every workspace this monitor should offer: the live ones on it, plus empty
// slots up to the configured minimum so a group can always claim one.
function monitorSlots(workspaces, monitorName, isPrimary, options) {
  var settings = options || {}
  var bound = settings.boundIds || {}
  var reserved = boundElsewhere(bound, monitorName)
  var minimum = Math.max(0, Math.min(MAX_SLOTS, Number(settings.minSpaces) || 0))
  // Where this monitor's ten workspace ids start. The caller works this out the
  // way the Omarchy bar does; it is not something Hyprland's rules say.
  var block = Number(settings.block) > 0 ? Number(settings.block) : 1
  // Spaces this monitor is told to keep, whether or not Hyprland has them.
  var keep = Array.isArray(settings.keep) ? settings.keep : []
  // Slots the user closed on this monitor. The caller has already dropped any
  // of these that have windows on them: a space in use is never hidden.
  var hidden = Array.isArray(settings.hidden) ? settings.hidden : []

  var values = (workspaces && workspaces.values) || []
  var mine = []
  var specials = []
  var usedAnywhere = {}
  var usedSlots = {}

  for (var i = 0; i < values.length; i++) {
    var workspace = values[i]
    if (!workspace) continue
    var id = Number(workspace.id)
    if (!isFinite(id)) continue

    if (id > 0) usedAnywhere[id] = true

    var monitor = workspace.monitor
    var owner = monitor ? String(monitor.name) : ""
    if (monitorName && owner && owner !== monitorName) continue

    if (id < 0) {
      specials.push({
        id: id,
        slot: 0,
        label: specialLabel(workspace, id),
        workspace: workspace,
        special: true
      })
      continue
    }

    var slot = slotOf(id)
    usedSlots[slot] = true
    if (hidden.indexOf(slot) !== -1) continue
    mine.push({ id: id, slot: slot, label: String(slot), workspace: workspace, special: false })
  }

  var highest = 0
  for (var m = 0; m < mine.length; m++) highest = Math.max(highest, mine[m].slot)

  // An empty slot is offered because the plugin asked for it, not because
  // Hyprland leaves a gap: `keep` is the set of spaces the config lists, and
  // minSpaces is a spare-rooms setting on top of that, off by default.

  function offer(slot) {
    var wanted = Number(slot)
    if (!isFinite(wanted) || wanted < 1 || wanted > MAX_SLOTS) return
    if (usedSlots[wanted] || hidden.indexOf(wanted) !== -1) return
    var candidate = block + wanted - 1
    if (usedAnywhere[candidate] || reserved[candidate]) return
    usedSlots[wanted] = true
    mine.push({
      id: candidate, slot: wanted, label: String(wanted), workspace: null, special: false
    })
  }

  for (var k = 0; k < keep.length; k++) offer(keep[k])
  for (var slot2 = 1; slot2 <= MAX_SLOTS && mine.length < minimum; slot2++) offer(slot2)

  mine.sort(function (left, right) { return left.slot - right.slot })
  specials.sort(function (left, right) { return right.id - left.id })

  return { slots: mine, specials: specials }
}

function specialLabel(workspace, id) {
  var name = String(workspace && workspace.name ? workspace.name : "")
  var marker = name.indexOf("special:")
  return marker === 0 ? name.slice(8) : (name || "special" + id)
}

// The heart of the plugin: config + live workspaces -> rows of cards.
//
// One row per group (in config order), then one "Default" row holding every
// space no group owns, then the scratchpads. A group pinned to another monitor
// is not shown here at all.
function buildRows(config, workspaces, monitorName, isPrimary, options) {
  var settings = options || {}

  // The set this monitor offers: every space a group holds here, plus the spaces
  // the user put in Default. Hyprland's own idea of how many spaces there are
  // is not part of it; a live workspace still turns up, but nothing is invented.
  var keep = []
  var configured = Array.isArray(config.groups) ? config.groups : []
  for (var c = 0; c < configured.length; c++) {
    if (configured[c].monitor && configured[c].monitor !== monitorName) continue
    keep = keep.concat(configured[c].slots || [])
  }
  keep = keep.concat(Array.isArray(config.defaultSlots) ? config.defaultSlots : [])

  var collected = monitorSlots(workspaces, monitorName, isPrimary, {
    boundIds: settings.boundIds || {},
    block: settings.block,
    minSpaces: settings.minSpaces,
    keep: keep,
    hidden: settings.hidden || []
  })

  var slots = collected.slots
  var rows = []
  var byGroup = {}
  var groups = Array.isArray(config.groups) ? config.groups : []

  for (var g = 0; g < groups.length; g++) {
    var group = groups[g]
    if (group.monitor && group.monitor !== monitorName) continue
    var row = {
      kind: "group",
      name: group.name,
      label: group.label,
      color: group.color,
      monitor: group.monitor || "",
      // A group that has never been given a space is a row worth drawing: it is
      // the thing the user just made and is about to fill.
      fresh: (group.slots || []).length === 0,
      cards: []
    }
    byGroup[group.name] = row
    rows.push(row)
  }

  var loose = { kind: "unassigned", name: "", label: "Default", color: "", cards: [] }
  var showEmpty = settings.showEmpty !== false

  for (var s = 0; s < slots.length; s++) {
    var slot = slots[s]
    if (!slot.workspace && !showEmpty) continue
    var owner = Groups.groupOfSlot(config, slot.slot)
    var card = {
      slot: slot.slot,
      id: slot.id,
      workspace: slot.workspace,
      special: false,
      label: owner ? Groups.spaceLabel(config, owner, slot.slot) : Groups.unassignedLabel(config, slot.slot),
      groupName: owner ? owner.name : "",
      groupLabel: owner ? owner.label : "",
      color: owner ? owner.color : ""
    }

    if (owner && byGroup[owner.name]) byGroup[owner.name].cards.push(card)
    else loose.cards.push(card)
  }

  if (loose.cards.length > 0) rows.push(loose)

  // A group whose every space is deleted on this monitor draws nothing here.
  // It is not an empty picture frame; the space is still on the other screen,
  // and ↺ on this one brings it back.
  var visible = []
  for (var v = 0; v < rows.length; v++) {
    if (rows[v].kind === "group" && rows[v].cards.length === 0 && !rows[v].fresh) continue
    visible.push(rows[v])
  }
  rows = visible

  if (settings.showSpecial !== false && collected.specials.length > 0) {
    var specialRow = { kind: "special", name: "", label: "Scratchpads", color: "", cards: [] }
    for (var p = 0; p < collected.specials.length; p++) {
      var special = collected.specials[p]
      specialRow.cards.push({
        slot: 0,
        id: special.id,
        workspace: special.workspace,
        special: true,
        label: special.label,
        groupName: "",
        groupLabel: "",
        color: ""
      })
    }
    rows.push(specialRow)
  }

  return rows
}

// Card sizing for a whole screen. Every row shares one card width so the
// columns line up into a grid, the way Omission Control lays its windows out;
// a group with fewer spaces simply leaves the right-hand cells empty. If the
// rows do not fit vertically everything shrinks together, keeping the aspect.
function layoutFor(rows, areaWidth, areaHeight, aspect, gap, labelWidth, maxCardWidth) {
  var rowCount = rows.length
  var maxCards = 1
  for (var i = 0; i < rowCount; i++)
    maxCards = Math.max(maxCards, rows[i].cards.length)

  var fieldWidth = Math.max(1, areaWidth - labelWidth - gap)
  var cardWidth = (fieldWidth - gap * (maxCards - 1)) / maxCards
  if (maxCardWidth > 0 && cardWidth > maxCardWidth) cardWidth = maxCardWidth
  if (cardWidth < 1) cardWidth = 1

  var cardHeight = cardWidth / (aspect > 0 ? aspect : 16 / 10)
  var needed = rowCount * cardHeight + Math.max(0, rowCount - 1) * gap
  if (needed > areaHeight && needed > 0) {
    var shrink = areaHeight / needed
    cardWidth = cardWidth * shrink
    cardHeight = cardHeight * shrink
  }

  // A flat index over every card, in reading order, so a drag can hit-test one
  // list instead of walking rows.
  var count = 0
  for (var r = 0; r < rowCount; r++) {
    var cards = rows[r].cards
    for (var c = 0; c < cards.length; c++) {
      cards[c].flat = count++
      cards[c].row = r
      cards[c].col = c
    }
  }

  return {
    rows: rows,
    count: count,
    cardWidth: Math.max(1, cardWidth),
    cardHeight: Math.max(1, cardHeight)
  }
}

function rowCardCount(rows) {
  var total = 0
  for (var i = 0; i < rows.length; i++) total += rows[i].cards.length
  return total
}

function sameCard(left, right) {
  if (!left || !right) return false
  if (left.special !== right.special) return false
  return left.special ? left.label === right.label : Number(left.id) === Number(right.id)
}

// ------------------------------------------------------- dispatch commands
// Omarchy routes Hyprland dispatch through its Lua config, so a dispatcher
// call has to be written as the Lua expression rather than a bare name.

function focusCommand(card) {
  if (!card) return ""
  if (card.special) return isSpecialName(card.label) ? 'hl.dsp.workspace.toggle_special("' + card.label + '")' : ""
  return isWorkspaceId(card.id) ? 'hl.dsp.focus({ workspace = "' + card.id + '" })' : ""
}

function focusWindowCommand(address) {
  return isAddress(address) ? 'hl.dsp.focus({ window = "address:' + address + '" })' : ""
}

function closeWindowCommand(address) {
  return isAddress(address) ? 'hl.dsp.window.close({ window = "address:' + address + '" })' : ""
}

function moveWindowCommand(address, workspaceId) {
  if (!isAddress(address) || !isWorkspaceId(workspaceId)) return ""
  return 'hl.dsp.window.move({ window = "address:' + address + '", workspace = "' + workspaceId + '", follow = false })'
}

function moveWindowToSpecialCommand(address, name) {
  if (!isAddress(address) || !isSpecialName(name)) return ""
  return 'hl.dsp.window.move({ window = "address:' + address + '", workspace = "special:' + name + '", follow = false })'
}

// Commands that send each dragged window to the drop card. Dropping back onto
// the card the drag came from is a no-op.
function moveCommands(addresses, from, target) {
  if (!target || sameCard(from, target) || !addresses) return []
  var commands = []
  for (var i = 0; i < addresses.length; i++) {
    var command = target.special
      ? moveWindowToSpecialCommand(addresses[i], target.label)
      : moveWindowCommand(addresses[i], target.id)
    if (command) commands.push(command)
  }
  return commands
}
