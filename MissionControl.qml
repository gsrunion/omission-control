pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "Groups.js" as Groups
import "Model.js" as Model

/// Omission Control — overlay entry point and single source of truth.
///
/// Everything the view can change lives here: the group table (mirrored to
/// omission-control.json), the drag state (which has to survive a drag crossing
/// monitors), and the actions that dispatch to Hyprland. Surfaces are dumb
/// projections of this object, one per monitor.
Item {
  id: root

  // The overlay itself is a set of PanelWindows, one per screen; this object
  // is only their model and does not draw anything of its own.
  visible: false

  /// Injected by the shell's plugin loader.
  property var shell
  property var manifest

  readonly property string pluginId: "gsrunion.omission-control"
  /// Helper scripts live next to this file. __sourceDir is the plugin's own
  /// folder as resolved by the shell's PluginRegistry; the fallback covers a
  /// manifest handed over without it.
  readonly property string helper: (root.manifest && root.manifest.__sourceDir
      ? String(root.manifest.__sourceDir).replace(/\/$/, "")
      : Quickshell.env("HOME") + "/.config/omarchy/plugins/" + root.pluginId) + "/bin/mc-config"
  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/omission-control.json"

  /// Where Omarchy records which block of ten workspace numbers each monitor was
  /// handed. The bar reads the same file; Hyprland's workspace rules say nothing
  /// about it, and on a real Omarchy box there are none.
  readonly property string monitorStatePath: (Quickshell.env("XDG_STATE_HOME")
    || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/monitor-workspaces"

  // ---------------------------------------------------------------- config

  /// The group table, in the shape Groups.js documents.
  property var config: Groups.defaultConfig()

  /// Human-readable notes from the last parse, e.g. a slot two groups claimed.
  property var configProblems: []

  /// True once the file has been read or found missing, so the first frame is
  /// not drawn from a half-known model.
  property bool configReady: false

  /// Last text we wrote, so the watcher does not re-read our own save.
  property string lastWritten: ""

  /// Text parked because a write was already in flight.
  property string queuedText: ""

  /// False while the file on disk is not a config at all. Reading a file that
  /// is not one leaves the in-memory table alone and stops writes until it is
  /// fixed: writing an empty table over a good one is how groups disappear.
  property bool configUsable: true
  property bool configBroken: false

  readonly property var settings: root.config.settings

  FileView {
      id: configFile
      path: root.configPath
      watchChanges: true
      printErrors: false

      /// An atomic write replaces the file, which is exactly the case a watcher
      /// tends to miss, so the reload is asked for rather than trusted to
      /// arrive. The text is only fresh after reload(), which is what this does.
      onFileChanged: reload()

      onLoaded: root.readConfig(text())

      onLoadFailed: {
          // No file yet is the normal state right after install. Once a good
          // read has happened a later failure is a hiccup, not a reason to
          // forget every group.
          if (root.configReady) return
          root.config = Groups.defaultConfig()
          root.configProblems = []
          root.configUsable = true
          root.configReady = true
      }
  }

  FileView {
      id: monitorState
      path: root.monitorStatePath
      watchChanges: true
      printErrors: false
      onFileChanged: reload()
      onLoaded: root.monitorBlocks = Model.parseMonitorBlocks(text())
      onLoadFailed: root.monitorBlocks = ({})
  }

  Process {
      id: writer
      command: [root.helper, "write", root.configPath]

      /// The write only counts when the helper says so. Marking it done before
      /// the process ran meant a failed write was never tried again, because the
      /// plugin believed the file already said what the config did.
      onExited: function (code) {
          root.writeFinished(code)
      }

      stdout: StdioCollector {
          onStreamFinished: {
              var line = text.trim()
              if (line !== "" && line.indexOf('\"status\": \"ok\"') === -1)
                  console.warn("[omission-control] config write: " + line)
          }
      }

      stderr: StdioCollector {
          onStreamFinished: {
              if (text.trim() !== "") console.warn("[omission-control] mc-config: " + text.trim())
          }
      }
  }

  Process {
      id: notifier
      property string title: "Omission Control"
  }

  function readConfig(text) {
      // Our own save comes back through the watcher; nothing to learn from it.
      if (text === root.lastWritten) return
      var parsed = Groups.parseConfig(text)
      if (!parsed.usable) {
          root.configProblems = parsed.problems
          if (!root.configReady) root.config = parsed.config
          root.configUsable = false
          if (!root.configBroken) {
              root.configBroken = true
              notify("The config file could not be read, so nothing will be written over it. "
                + "The copy in " + root.configPath + ".bak can be restored.")
          }
          return
      }
      root.config = parsed.config
      root.configProblems = parsed.problems
      root.configUsable = true
      root.configBroken = false
      root.configReady = true
  }

  function saveConfig() {
      // Nothing may be written before the file has been read. A reload that
      // has not loaded yet holds the empty default config, and writing that
      // out would erase every group.
      if (!root.configReady || !root.configUsable) {
          console.warn("[omission-control] refused to write the config before reading it")
          return
      }
      writeText(Groups.serializeConfig(root.config))
  }

  /// Writes are serialised through one process. Mutations can pile up in a
  /// single turn (deleting a group deletes its spaces first), and starting a
  /// second write while the first is running would be thrown away, so the text
  /// is parked and written when the writer comes free.
  function writeText(text) {
      if (text === root.lastWritten) return
      if (writer.running) {
          root.queuedText = text
          return
      }
      root.lastWritten = text
      writer.stdinEnabled = true
      writer.running = true
      writer.write(text)
      writer.stdinEnabled = false
  }

  function writeFinished(code) {
      if (Number(code) !== 0) {
          // The file was not replaced, so the next save has to try again.
          root.lastWritten = ""
          console.warn("[omission-control] config write failed with code " + code)
      }
      if (root.queuedText !== "") {
          var next = root.queuedText
          root.queuedText = ""
          writeText(next)
      }
  }

  /// Every mutation goes through here so a refused operation is reported the
  /// same way everywhere and a successful one is always persisted.
  function apply(result) {
      if (result.problem && result.problem !== "") {
          notify(result.problem)
          return false
      }
      root.config = result.config
      saveConfig()
      return true
  }

  function notify(message) {
      if (String(message || "") === "") return
      notifier.command = ["notify-send", "-a", "Omission Control", "Omission Control", String(message)]
      notifier.running = true
  }

  // --------------------------------------------------------------- overlay

  /// Workspace ids bound to each monitor, from Hyprland's rules. Empty on
  /// Omarchy, where nothing is bound; kept because ids a user did bind should
  /// not be offered as empty spaces.
  property var boundIds: ({})

  /// Where each monitor's ten ids start, read from Omarchy's own state file.
  property var monitorBlocks: ({})

  Process {
      id: rulesProcess
      command: ["hyprctl", "-j", "workspacerules"]

      stdout: StdioCollector {
          onStreamFinished: {
              var rules = null
              try {
                  rules = text.length <= 1048576 ? JSON.parse(text) : null
              } catch (error) {
                  rules = null
              }
              root.boundIds = Model.boundWorkspaceIds(rules)
          }
      }
  }

  property bool opened: false
  property bool settingsOpen: false
  property bool filtering: false
  property string filterText: ""

  function open(payloadJson) {
      root.opened = true
      rulesProcess.running = true
  }

  function close() {
      root.opened = false
      root.settingsOpen = false
      root.filtering = false
      root.filterText = ""
      root.confirm = null
      root.cancelDrag()
  }

  function toggle(payloadJson) {
      if (root.opened) root.close()
      else root.open()
  }

  function openSettings() {
      root.opened = true
      root.settingsOpen = true
  }

  /// Hides the overlay through the shell so its own state stays in step.
  function dismiss() {
      if (root.shell && root.shell.hide) root.shell.hide(root.pluginId)
      else root.close()
  }

  // ------------------------------------------------------------- surfaces

  /// Live Surface.qml instances, registered on component completion. Drag
  /// hit-testing walks this list so a window can leave one monitor and land
  /// on a card on another.
  property var surfaces: []

  function registerSurface(surface) {
      var list = root.surfaces.slice()
      if (list.indexOf(surface) === -1) list.push(surface)
      root.surfaces = list
  }

  function deregisterSurface(surface) {
      var list = root.surfaces.slice()
      var index = list.indexOf(surface)
      if (index !== -1) {
          list.splice(index, 1)
          root.surfaces = list
      }
  }

  // ----------------------------------------------------------------- drag
  //
  // The drag lives here rather than on a surface: every monitor has its own
  // layer surface, and a space picked up on one screen has to be droppable on
  // a card of another. Hyprland keeps delivering pointer motion to the
  // surface that took the press, so positions arrive local to the source
  // surface and are lifted into compositor layout coordinates.

  property string dragKind: ""
  property string dragLabel: ""
  property var dragAddresses: []
  property int dragWorkspaceId: 0
  property int dragSlot: 0
  property string dragGroup: ""
  property var dropSurface: null
  property int dropIndex: -1
  property real dropX: 0
  property real dropY: 0

  readonly property bool dragging: root.dragKind !== ""

  function beginWindowDrag(surface, addresses, workspaceId, label, point) {
      var valid = (addresses || []).filter(function (address) { return Model.isAddress(address) })
      if (!surface || valid.length === 0) return
      root.freezePrimary()
      root.dragKind = "window"
      root.dragLabel = Groups.sanitizeLabel(label)
      root.dragAddresses = valid
      root.dragWorkspaceId = Number(workspaceId) || 0
      root.dragSlot = 0
      root.dragGroup = ""
      root.updateDrag(surface, point)
  }

  function beginSpaceDrag(surface, group, slot, point) {
      if (!surface) return
      root.freezePrimary()
      root.dragKind = "space"
      root.dragAddresses = []
      root.dragWorkspaceId = 0
      root.dragSlot = Groups.sanitizeSlot(slot)
      root.dragGroup = Groups.sanitizeName(group)
      root.updateDrag(surface, point)
  }

  /// Carrying a space to another screen moves Hyprland's focused monitor with
  /// the pointer, which would hand the keyboard over mid-drag. Freeze the
  /// surface that holds it until the drag ends.
  function freezePrimary() {
      for (var i = 0; i < root.surfaces.length; i++)
          root.surfaces[i].primaryAtDragStart = root.surfaces[i].focusedMonitor
  }

  function updateDrag(surface, point) {
      if (root.dragKind === "" || !surface || !surface.frame) return

      var x = surface.frame.x + point.x
      var y = surface.frame.y + point.y
      var frames = root.surfaces.map(function (item) { return item.frame })
      var index = Model.frameIndexAt(frames, x, y)
      var target = index >= 0 ? root.surfaces[index] : null

      root.dropSurface = target
      if (!target) {
          root.dropIndex = -1
          return
      }

      root.dropX = x - target.frame.x
      root.dropY = y - target.frame.y
      root.dropIndex = target.cardIndexAt(Qt.point(root.dropX, root.dropY))
  }

  function cancelDrag() {
      root.dragKind = ""
      root.dragLabel = ""
      root.dragAddresses = []
      root.dragWorkspaceId = 0
      root.dragSlot = 0
      root.dragGroup = ""
      root.dropSurface = null
      root.dropIndex = -1
  }

  function endDrag() {
      if (root.dragKind === "") return

      var kind = root.dragKind
      var addresses = root.dragAddresses
      var fromId = root.dragWorkspaceId
      var dragGroup = root.dragGroup
      var dragSlot = root.dragSlot
      var surface = root.dropSurface
      var index = root.dropIndex
      root.cancelDrag()

      if (!surface || index < 0) return
      var target = surface.cardAt(index)
      if (!target) return

      if (kind === "window") {
          var commands = Model.moveCommands(addresses, { id: fromId, special: false }, target)
          for (var i = 0; i < commands.length; i++) Hyprland.dispatch(commands[i])
      } else if (kind === "space" && !target.special && target.slot !== dragSlot) {
          root.assignSlot(dragSlot, target.groupName)
      }
  }

  // -------------------------------------------------------------- actions

  /// Where a monitor's ten workspace ids start.
  ///
  /// Omarchy hands each monitor a block of ten and records the hand-out in a
  /// state file the bar reads too. Hyprland's workspace rules say nothing about
  /// it — on an Omarchy box there are none — so believing the rules is what put
  /// every monitor in block 1 and made the whole right-hand screen invisible.
  /// Failing the file, the block the monitor's own workspace sits in is the
  /// best answer there is.
  function blockForMonitor(monitorName) {
      var active = 0
      var values = Hyprland.monitors && Hyprland.monitors.values ? Hyprland.monitors.values : []
      for (var i = 0; i < values.length; i++) {
          if (!values[i] || String(values[i].name) !== String(monitorName)) continue
          active = values[i].activeWorkspace ? Number(values[i].activeWorkspace.id) : 0
          break
      }
      return Model.blockFor(root.monitorBlocks, String(monitorName), active)
  }

  function activateCard(card) {
      if (!card) return
      var command = Model.focusCommand(card)
      if (command === "") return
      Hyprland.dispatch(command)
      root.dismiss()
  }

  function activateWindow(entry) {
      if (!entry) return
      var command = Model.focusWindowCommand(entry.address)
      if (command === "") return
      Hyprland.dispatch(command)
      root.dismiss()
  }

  function closeWindow(entry) {
      if (!entry) return
      var command = Model.closeWindowCommand(entry.address)
      if (command !== "") Hyprland.dispatch(command)
  }

  // --------------------------------------------------- closing and deleting
  //
  // Hyprland workspaces are persistent, so deleting a space means closing
  // what is in it and hiding the slot (Groups.hideSlot). Anything that closes
  // windows asks first — see askConfirm.

  /// Every window sitting on a workspace id, wherever it is stacked.
  function clientsOn(workspaceId) {
      var out = []
      var workspaces = Hyprland.workspaces && Hyprland.workspaces.values
        ? Hyprland.workspaces.values : []
      for (var i = 0; i < workspaces.length; i++) {
          var workspace = workspaces[i]
          if (!workspace || Number(workspace.id) !== Number(workspaceId)) continue
          var toplevels = workspace.toplevels && workspace.toplevels.values
            ? workspace.toplevels.values : []
          for (var j = 0; j < toplevels.length; j++) {
              var toplevel = toplevels[j]
              var ipc = toplevel && toplevel.lastIpcObject ? toplevel.lastIpcObject : null
              if (!ipc || ipc.mapped === false || ipc.hidden === true) continue
              var address = Model.normalizeAddress(ipc.address)
              if (address !== "") out.push({ address: address })
          }
      }
      return out
  }

  /// Close every window on a workspace and say how many there were.
  function closeWorkspace(workspaceId) {
      var clients = root.clientsOn(workspaceId)
      for (var i = 0; i < clients.length; i++) {
          var command = Model.closeWindowCommand(clients[i].address)
          if (command !== "") Hyprland.dispatch(command)
      }
      return clients.length
  }

  function monitorNameOr(monitorName) {
      var clean = Groups.sanitizeMonitor(monitorName)
      if (clean !== "") return clean
      return Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : ""
  }

  function spaceWindowCount(slot, monitorName) {
      var monitor = root.monitorNameOr(monitorName)
      if (!monitor) return 0
      var id = root.workspaceIdForSlot(Groups.sanitizeSlot(slot), monitor)
      return id > 0 ? root.clientsOn(id).length : 0
  }

  /// The workspace being looked at on a monitor, or 0 when it is another one.
  function focusedWorkspaceId(monitorName) {
      var monitor = Hyprland.focusedMonitor
      if (!monitor || String(monitor.name) !== String(monitorName)) return 0
      return monitor.activeWorkspace ? Number(monitor.activeWorkspace.id) : 0
  }

  /// Somewhere to stand while the space under you is deleted.
  function fallbackWorkspaceId(monitorName, avoidSlot) {
      var block = root.blockForMonitor(monitorName)
      var hidden = Groups.hiddenSlots(root.config, monitorName)
      for (var slot = 1; slot <= Groups.MAX_SLOTS; slot++) {
          if (slot === avoidSlot || hidden.indexOf(slot) !== -1) continue
          var id = Model.workspaceIdForSlot(slot, block)
          if (id > 0 && root.clientsOn(id).length > 0) return id
      }
      return Model.workspaceIdForSlot(avoidSlot === 1 ? 2 : 1, block)
  }

  function deleteSpace(slot, monitorName) {
      slot = Groups.sanitizeSlot(slot)
      if (!slot) return false
      var monitor = root.monitorNameOr(monitorName)
      if (!monitor) return false

      var id = root.workspaceIdForSlot(slot, monitor)
      if (id > 0 && root.focusedWorkspaceId(monitor) === id) {
          var away = root.fallbackWorkspaceId(monitor, slot)
          if (away > 0) Hyprland.dispatch('hl.dsp.focus({ workspace = "' + away + '" })')
      }
      if (id > 0) root.closeWorkspace(id)
      return root.apply(Groups.hideSlot(root.config, monitor, slot))
  }

  /// The one the UI calls: warns first when the space is not empty.
  function requestDeleteSpace(slot, monitorName) {
      slot = Groups.sanitizeSlot(slot)
      if (!slot) return false
      var count = root.spaceWindowCount(slot, monitorName)
      if (count === 0) return root.deleteSpace(slot, monitorName)

      root.askConfirm("Delete space " + slot + "?",
        count + (count === 1 ? " window is" : " windows are") + " open on it. "
          + "Closing them cannot be undone.",
        "Delete space",
        function () { root.deleteSpace(slot, monitorName) })
      return true
  }

  function removeGroupWithSpaces(name, monitorName) {
      var group = Groups.findGroup(root.config, name)
      if (!group) return false
      var monitor = root.monitorNameOr(monitorName !== undefined ? monitorName : group.monitor)
      var block = root.blockForMonitor(monitor)
      var standing = root.focusedWorkspaceId(monitor)

      for (var i = 0; i < group.slots.length; i++) {
          var id = Model.workspaceIdForSlot(group.slots[i], block)
          if (id > 0) root.closeWorkspace(id)
      }
      for (var j = 0; j < group.slots.length; j++) {
          if (Model.workspaceIdForSlot(group.slots[j], block) === standing && standing > 0) {
              var away = root.fallbackWorkspaceId(monitor, group.slots[j])
              if (away > 0) Hyprland.dispatch('hl.dsp.focus({ workspace = "' + away + '" })')
              break
          }
      }
      return root.apply(Groups.removeGroupAndSpaces(root.config, name, monitor))
  }

  function requestRemoveGroup(name, monitorName) {
      var group = Groups.findGroup(root.config, name)
      if (!group) return false
      var monitor = root.monitorNameOr(monitorName !== undefined ? monitorName : group.monitor)
      var block = root.blockForMonitor(monitor)

      var windows = 0
      for (var i = 0; i < group.slots.length; i++)
          windows += root.clientsOn(Model.workspaceIdForSlot(group.slots[i], block)).length

      if (windows === 0) return root.removeGroupWithSpaces(name, monitor)

      root.askConfirm("Delete " + group.label + "?",
        group.slots.length + (group.slots.length === 1 ? " space" : " spaces") + " and " + windows
          + (windows === 1 ? " window" : " windows") + " will go. Closing them cannot be undone.",
        "Delete " + group.label,
        function () { root.removeGroupWithSpaces(name, monitor) })
      return true
  }

  /// Move a space to another group ("" sends it back to Default).
  function moveSpace(slot, groupName) {
      return root.apply(Groups.assignSlot(root.config, slot, groupName))
  }

  /// Bring a closed space back as an empty one.
  function showSpace(slot, monitorName) {
      return root.apply(Groups.showSlot(root.config, monitorName, slot))
  }

  /// ... or all of them at once, which is what the Default row's button does.
  function showAllHidden(monitorName) {
      var monitor = root.monitorNameOr(monitorName)
      var hidden = Groups.hiddenSlots(root.config, monitor)
      if (!monitor || hidden.length === 0) return false

      var result = { config: root.config, problem: "" }
      for (var i = 0; i < hidden.length; i++)
          result = Groups.showSlot(result.config, monitor, hidden[i])
      return root.apply(result)
  }

  /// What the move menu offers: every group plus the Default row.
  function groupChoices() {
      var out = [{ name: "", label: "Default", color: "" }]
      var groups = Array.isArray(root.config.groups) ? root.config.groups : []
      for (var i = 0; i < groups.length; i++)
          out.push({ name: groups[i].name, label: groups[i].label, color: groups[i].color })
      return out
  }

  // -------------------------------------------------------------- confirming
  //
  // A request to destroy something lives here rather than on a surface, so
  // there is one dialog, on the monitor that asked for it.

  property var confirm: null

  function askConfirm(title, body, label, callback) {
      // Nobody can answer a question they cannot see, so a delete asked from a
      // script or a key while the overlay is down brings the overlay up first.
      if (!root.opened) root.open("{}")
      root.confirm = { title: title, body: body, label: label, callback: callback }
  }

  function answerConfirm(accepted) {
      var request = root.confirm
      root.confirm = null
      if (accepted && request && request.callback) request.callback()
  }

  /// The workspace id a slot maps to on a given monitor.
  function workspaceIdForSlot(slot, monitorName) {
      return Model.workspaceIdForSlot(slot, root.blockForMonitor(monitorName))
  }

  function focusGroup(name) {
      var group = Groups.findGroup(root.config, name)
      if (!group || group.slots.length === 0) {
          notify("No group named " + name)
          return false
      }
      var monitor = group.monitor || (Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : "")
      var id = root.workspaceIdForSlot(group.slots[0], monitor)
      if (id <= 0) return false
      Hyprland.dispatch('hl.dsp.focus({ workspace = "' + id + '" })')
      return true
  }

  function focusSpace(group, slot) {
      slot = Groups.sanitizeSlot(slot)
      if (!slot) return false

      var name = Groups.sanitizeName(group)
      var owner = name === "" ? null : Groups.groupOfSlot(root.config, slot)
      if (name !== "" && (!owner || owner.name !== name)) {
          notify("Space " + slot + " is not in " + name)
          return false
      }

      var monitor = owner && owner.monitor ? owner.monitor
          : (Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : "")
      var id = root.workspaceIdForSlot(slot, monitor)
      if (id <= 0) return false
      Hyprland.dispatch('hl.dsp.focus({ workspace = "' + id + '" })')
      return true
  }

  // -------------------------------------------------------- group commands

  function newGroup(label) {
      return root.apply(Groups.addGroup(root.config, { label: label }))
  }

  function removeGroup(name) {
      return root.apply(Groups.removeGroup(root.config, name))
  }

  function renameGroup(name, label) {
      return root.apply(Groups.renameGroup(root.config, name, label))
  }

  function recolorGroup(name, color) {
      return root.apply(Groups.recolorGroup(root.config, name, color))
  }

  /// Which of a monitor's ten spaces already have windows in them.
  ///
  /// The plus button asks for this so a group is handed an empty room instead
  /// of a workspace lifted out of Default with everything still in it.
  function busySlots(monitorName) {
      var monitor = root.monitorNameOr(monitorName)
      var block = root.blockForMonitor(monitor)
      var out = []
      var workspaces = Hyprland.workspaces && Hyprland.workspaces.values
        ? Hyprland.workspaces.values : []
      for (var i = 0; i < workspaces.length; i++) {
          var workspace = workspaces[i]
          if (!workspace) continue
          var id = Number(workspace.id)
          if (id < block || id > block + 9) continue
          if (root.clientsOn(id).length > 0) out.push(Model.slotOf(id))
      }
      return out
  }

  function addSpace(name, monitorName) {
      // Busy spaces and spaces this monitor has deleted are both passed as
      // "occupied": the space a plus button adds should be one the screen is
      // actually showing room for, not one lifted out of Default or dragged back
      // from the deleted list.
      var occupied = root.busySlots(monitorName)
      var hidden = Groups.hiddenSlots(root.config, root.monitorNameOr(monitorName))
      return root.apply(Groups.addSpace(root.config, name, occupied.concat(hidden)))
  }

  function removeSpace(name, slot) {
      return root.apply(Groups.removeSpace(root.config, name, slot))
  }

  function assignSlot(slot, group) {
      return root.apply(Groups.assignSlot(root.config, slot, group))
  }

  function setSpaceName(group, slot, label) {
      return root.apply(Groups.setSpaceName(root.config, group, slot, label))
  }

  function setSetting(key, value) {
      return root.apply(Groups.setSetting(root.config, key, value))
  }

  /// JSON the CLI and other plugins can read.
  function groupsJson() {
      return JSON.parse(Groups.serializeConfig(root.config))
  }

  // --------------------------------------------------------- app placement
  //
  // A space can claim an app: "Blender lives in CAD, space 7". Hyprland has no
  // such rule, and this plugin does not write Hyprland's config, so the claim
  // is enforced as windows appear — every openwindow is asked what it is, and
  // one whose class a space claims is sent there. That is also the whole of
  // restoring a layout after a reboot: whatever autostarts arrives here.
  //
  // Windows already open when the shell starts are left where they are. A claim
  // says where an app belongs, not that it should be chased; `applyRules` is
  // the manual version, for a window that arrived before the shell did.

  property Connections hyprlandEvents: Connections {
      target: Hyprland

      function onRawEvent(event) {
          if (!event || !event.name) return
          if (String(event.name) === "openwindow") root.placeWindow(event)
      }
  }

  function placeWindow(event) {
      var args = Model.openWindowArgs(event)
      if (args.address === "" || args.appId === "") return
      root.placeApp(args.address, args.appId, args.workspace)
  }

  /// Send one window to the space that claims it. False when nothing claims it,
  /// when that space is not on a screen that is plugged in, or when the window
  /// is already standing in it.
  function placeApp(address, appId, fromWorkspace) {
      var rule = Groups.ruleForApp(root.config, appId)
      if (!rule) return false

      var monitor = root.monitorForRule(rule, root.monitorOwningWorkspace(fromWorkspace))
      if (monitor === "") return false
      // A space this monitor closed is not a destination: a window sent there
      // is a window that has vanished.
      if (Groups.isHidden(root.config, monitor, rule.slot)) return false

      var id = root.workspaceIdForSlot(rule.slot, monitor)
      if (id <= 0 || id === Number(fromWorkspace)) return false

      var command = Model.moveWindowCommand(address, id)
      if (command === "") return false
      // Later in the same pass through the event loop: an openwindow is Hyprland
      // still building the window, and a move issued in the same breath as a
      // window's birth is a move it can drop.
      Qt.callLater(function () { Hyprland.dispatch(command) })
      return true
  }

  /// Ask every open window who it is, and move the ones a space claims.
  function applyRules() {
      var values = Hyprland.toplevels && Hyprland.toplevels.values ? Hyprland.toplevels.values : []
      var moved = 0
      for (var i = 0; i < values.length; i++) {
          var toplevel = values[i]
          var ipc = toplevel && toplevel.lastIpcObject ? toplevel.lastIpcObject : null
          if (!ipc || ipc.mapped === false || ipc.hidden === true) continue
          var address = Model.normalizeAddress(ipc.address)
          var appId = String(ipc["class"] || "")
          if (address === "" || appId === "") continue
          if (root.placeApp(address, appId, root.workspaceIdOf(toplevel))) moved++
      }
      return moved
  }

  function workspaceIdOf(toplevel) {
      var workspace = toplevel ? toplevel.workspace : null
      return workspace ? Number(workspace.id) : 0
  }

  /// Which monitor a workspace id belongs to, from the block of ten it sits in.
  function monitorOwningWorkspace(id) {
      var values = Hyprland.monitors && Hyprland.monitors.values ? Hyprland.monitors.values : []
      for (var i = 0; i < values.length; i++) {
          var monitor = values[i]
          if (!monitor) continue
          var block = root.blockForMonitor(String(monitor.name))
          if (Number(id) >= block && Number(id) <= block + 9) return String(monitor.name)
      }
      return ""
  }

  /// Where the space a rule points at really is: the monitor its group is
  /// pinned to, failing that the monitor the window arrived on, failing that
  /// the one being looked at. A group pinned to a screen that is switched off
  /// has nowhere to send anything, and saying so is better than dropping the
  /// window into the wrong block.
  function monitorForRule(rule, fromMonitor) {
      var group = rule.group ? Groups.findGroup(root.config, rule.group) : null
      var wanted = group && group.monitor ? String(group.monitor) : String(fromMonitor || "")
      if (wanted === "") wanted = Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : ""

      var values = Hyprland.monitors && Hyprland.monitors.values ? Hyprland.monitors.values : []
      for (var i = 0; i < values.length; i++) {
          if (values[i] && String(values[i].name) === wanted) return wanted
      }
      return ""
  }

  // ------------------------------------------------------------- app claims

  function pinnedApps(groupName, slot) {
      return Groups.appsOf(root.config, groupName, slot)
  }

  function isPinned(groupName, slot, appId) {
      return Groups.isPinned(root.config, groupName, slot, appId)
  }

  /// One button for both halves, so a 📌 can be a toggle.
  function togglePin(groupName, slot, appId) {
      if (root.isPinned(groupName, slot, appId))
          return root.apply(Groups.unpinApp(root.config, groupName, slot, appId))
      return root.apply(Groups.pinApp(root.config, groupName, slot, appId))
  }

  // -------------------------------------------------------------- surfaces
  // One overlay per screen; Quickshell adds and removes these as monitors
  // come and go.

  Variants {
      model: Quickshell.screens

      Surface {
          required property var modelData
          screen: modelData
          overview: root
      }
  }

  // ------------------------------------------------------------------ ipc
  //
  // Everything here is also reachable from the shell with
  // `omarchy-shell gsrunion.omission-control <method> [args]`.

  IpcHandler {
      target: root.pluginId

      function open(): void {
          root.open("{}")
      }

      function close(): void {
          root.dismiss()
      }

      function toggle(): void {
          if (root.shell && typeof root.shell.toggle === "function") root.shell.toggle(root.pluginId, "{}")
          else root.toggle()
      }

      function settings(): void {
          root.openSettings()
      }

      /// The group table as it is right now, as JSON.
      function config(): string {
          return Groups.serializeConfig(root.config)
      }

      function focusGroup(group: string): boolean {
          return root.focusGroup(group)
      }

      function focusSpace(group: string, slot: int): boolean {
          return root.focusSpace(group, slot)
      }

      function newGroup(label: string): boolean {
          return root.newGroup(label)
      }

      function removeGroup(group: string): boolean {
          return root.removeGroup(group)
      }

      /// Delete a group the way the trash button does: its spaces go too.
      function deleteGroup(group: string): boolean {
          return root.requestRemoveGroup(group, "")
      }

      function moveSpace(slot: int, group: string): boolean {
          return root.moveSpace(slot, group)
      }

      function deleteSpace(slot: int, monitor: string): boolean {
          return root.requestDeleteSpace(slot, monitor)
      }

      function showSpace(slot: int, monitor: string): boolean {
          return root.showSpace(slot, monitor)
      }

      function showAllHidden(monitor: string): boolean {
          return root.showAllHidden(monitor)
      }

      /// Answer the question the overlay is asking, if it is asking one.
      function answerConfirm(accepted: bool): void {
          root.answerConfirm(accepted)
      }

      function renameGroup(group: string, label: string): boolean {
          return root.renameGroup(group, label)
      }

      function recolorGroup(group: string, color: string): boolean {
          return root.recolorGroup(group, color)
      }

      function addSpace(group: string, monitor: string): boolean {
          return root.addSpace(group, monitor)
      }

      function removeSpace(group: string, slot: int): boolean {
          return root.removeSpace(group, slot)
      }

      function assignSlot(slot: int, group: string): boolean {
          return root.assignSlot(slot, group)
      }

      function nameSpace(group: string, slot: int, label: string): boolean {
          return root.setSpaceName(group, slot, label)
      }

      function set(key: string, value: string): boolean {
          return root.setSetting(key, value)
      }

      /// Claim an app for a space (group "" is Default), or stop claiming it.
      function pin(group: string, slot: int, app: string): boolean {
          return root.apply(Groups.pinApp(root.config, Groups.bare(group), slot, app))
      }

      function unpin(group: string, slot: int, app: string): boolean {
          return root.apply(Groups.unpinApp(root.config, Groups.bare(group), slot, app))
      }

      /// What a space claims, as JSON.
      function pinned(group: string, slot: int): string {
          return JSON.stringify(root.pinnedApps(Groups.bare(group), slot))
      }

      /// Place the windows that were already open when the shell started.
      function applyRules(): int {
          return root.applyRules()
      }
  }
}
