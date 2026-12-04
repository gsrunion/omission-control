pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "Groups.js" as Groups
import "Model.js" as Model

/// Mission Control — overlay entry point and single source of truth.
///
/// Everything the view can change lives here: the group table (mirrored to
/// mission-control.json), the drag state (which has to survive a drag crossing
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

    readonly property string pluginId: "gsrunion.mission-control"
    /// Helper scripts live next to this file. __sourceDir is the plugin's own
    /// folder as resolved by the shell's PluginRegistry; the fallback covers a
    /// manifest handed over without it.
    readonly property string helper: (root.manifest && root.manifest.__sourceDir
        ? String(root.manifest.__sourceDir).replace(/\/$/, "")
        : Quickshell.env("HOME") + "/.config/omarchy/plugins/" + root.pluginId) + "/bin/mc-config"
    readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/mission-control.json"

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

    readonly property var settings: root.config.settings

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        printErrors: false

        onLoaded: root.readConfig(text())

        onLoadFailed: {
            // No file yet is the normal state right after install.
            root.config = Groups.defaultConfig()
            root.configProblems = []
            root.configReady = true
        }
    }

    Process {
        id: writer
        command: [root.helper, "write", root.configPath]

        stdout: StdioCollector {
            onStreamFinished: {
                var line = text.trim()
                if (line !== "" && line.indexOf('\"status\": \"ok\"') === -1)
                    console.warn("[mission-control] config write: " + line)
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "") console.warn("[mission-control] mc-config: " + text.trim())
            }
        }
    }

    Process {
        id: notifier
        property string title: "Mission Control"
    }

    function readConfig(text) {
        var parsed = Groups.parseConfig(text)
        root.config = parsed.config
        root.configProblems = parsed.problems
        root.configReady = true
    }

    function saveConfig() {
        var text = Groups.serializeConfig(root.config)
        if (text === root.lastWritten) return
        root.lastWritten = text
        writer.stdinEnabled = true
        writer.running = true
        writer.write(text)
        writer.stdinEnabled = false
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
        notifier.command = ["notify-send", "-a", "Mission Control", "Mission Control", String(message)]
        notifier.running = true
    }

    // --------------------------------------------------------------- overlay

    /// Workspace numbers Hyprland pins to each monitor (Omarchy gives every
    /// screen its own block of ten). Read on open; rules only change when the
    /// Hyprland config does.
    property var boundIds: ({})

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
        rulesProcess.running = true
        root.opened = true
    }

    function close() {
        root.opened = false
        root.settingsOpen = false
        root.filtering = false
        root.filterText = ""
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

    function activateCard(card) {
        if (!card) return
        var command = Model.focusCommand(card)
        if (command === "") return
        Hyprland.dispatch(command)
        if (!root.settings.stayOpen) root.dismiss()
    }

    function activateWindow(entry) {
        if (!entry) return
        var command = Model.focusWindowCommand(entry.address)
        if (command === "") return
        Hyprland.dispatch(command)
        if (!root.settings.stayOpen) root.dismiss()
    }

    function closeWindow(entry) {
        if (!entry) return
        var command = Model.closeWindowCommand(entry.address)
        if (command !== "") Hyprland.dispatch(command)
    }

    /// The workspace id a slot maps to on a given monitor, from the workspace
    /// rules Omarchy uses to pin a block of ten to each screen.
    function workspaceIdForSlot(slot, monitorName) {
        var bound = Model.boundWorkspaceIds(Hyprland.workspaceRules)
        return Model.workspaceIdForSlot(slot, Model.monitorBlock(bound, monitorName))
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

    function addSpace(name) {
        return root.apply(Groups.addSpace(root.config, name))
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
    // `omarchy-shell gsrunion.mission-control <method> [args]`.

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

        function renameGroup(group: string, label: string): boolean {
            return root.renameGroup(group, label)
        }

        function recolorGroup(group: string, color: string): boolean {
            return root.recolorGroup(group, color)
        }

        function addSpace(group: string): boolean {
            return root.addSpace(group)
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
    }
}
