pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Commons
import "Model.js" as Model

// One monitor's Omission Control: a full-screen overlay layer whose rows are
/// groups and whose cards are the spaces inside them.
///
/// There is one of these per screen (the shell makes them from
/// Quickshell.screens). Anything that has to survive crossing a screen — the
/// drag, mostly — lives on the overview object instead of here.
PanelWindow {
  id: surface

  required property var overview

  // ---------------------------------------------------------------- identity

  readonly property var hyprMonitor: Hyprland.monitorFor(surface.screen)
  readonly property var frame: Model.monitorFrame(surface.hyprMonitor)
  readonly property string monitorName: surface.hyprMonitor ? String(surface.hyprMonitor.name) : ""

  readonly property bool focusedMonitor: Hyprland.focusedMonitor !== null && surface.hyprMonitor !== null
    && Hyprland.focusedMonitor.id === surface.hyprMonitor.id

  /// Frozen at drag start so the keyboard does not hop monitors mid-drag.
  property bool primaryAtDragStart: false
  readonly property bool primary: surface.overview.dragging ? surface.primaryAtDragStart : surface.focusedMonitor

  // ------------------------------------------------------------------- model

  readonly property var settings: surface.overview.config.settings
  readonly property real aspect: surface.frame && surface.frame.height > 0
    ? surface.frame.width / surface.frame.height
    : 16 / 10
  readonly property var insets: Model.reservedInsets(surface.hyprMonitor)

  /// Spaces the user closed on this monitor — but only while they are empty. A
  /// space with a window in it is never hidden, so nothing can vanish with work
  /// still inside it.
  readonly property var hiddenSlots: {
    var map = surface.overview.config.hidden
    var closed = map && Array.isArray(map[surface.monitorName]) ? map[surface.monitorName] : []
    if (closed.length === 0) return []

    // A workspace that has windows on it is not closed, whatever the config says.
    var busy = ({})
    var workspaces = Hyprland.workspaces.values
    for (var i = 0; i < workspaces.length; i++) {
      var workspace = workspaces[i]
      if (!workspace) continue
      var toplevels = workspace.toplevels && workspace.toplevels.values
        ? workspace.toplevels.values : []
      if (toplevels.length > 0) busy[Number(workspace.id)] = true
    }
    var block = surface.overview.blockForMonitor(surface.monitorName)
    return closed.filter(function (slot) { return !busy[block + Number(slot) - 1] })
  }

  readonly property real chromeMargin: Style.spacing.lg
  readonly property real gap: Style.spacing.md
  readonly property real labelWidth: Style.space(176)
  readonly property string wallpaperUrl: "file://" + Quickshell.env("HOME") + "/.local/state/omarchy/current/background"

  readonly property var rows: Model.buildRows(surface.overview.config, Hyprland.workspaces,
    surface.monitorName, surface.primary, {
      boundIds: surface.overview.boundIds,
      block: surface.overview.blockForMonitor(surface.monitorName),
      minSpaces: surface.settings.minSpaces,
      showEmpty: surface.settings.empty,
      showSpecial: surface.settings.special,
      hidden: surface.hiddenSlots
    })

  // The room the rows get, worked out from the monitor rather than from the
  // item that holds them: a binding that reached through an id declared further
  // down the file ran before that item existed.
  readonly property real headerHeight: Style.font.title + Style.font.caption + Style.space(14)
  readonly property real footerHeight: Style.font.caption + Style.space(10)
  readonly property real areaWidth: (surface.frame ? surface.frame.width : 1280)
    - 2 * surface.chromeMargin - surface.insets.left - surface.insets.right
  readonly property real areaHeight: (surface.frame ? surface.frame.height : 800)
    - 2 * surface.chromeMargin - surface.insets.top - surface.insets.bottom
    - surface.headerHeight - surface.footerHeight - 2 * Style.spacing.panelGap

  readonly property var layout: Model.layoutFor(surface.rows,
    Math.max(1, surface.areaWidth), Math.max(1, surface.areaHeight), surface.aspect, surface.gap,
    surface.labelWidth, Model.densityWidth(surface.settings.density))

  readonly property string summary: {
    var groups = 0
    var spaces = 0
    var windows = 0
    for (var i = 0; i < surface.rows.length; i++) {
      var row = surface.rows[i]
      if (row.kind === "group") groups++
      for (var j = 0; j < row.cards.length; j++) {
        spaces++
        var workspace = row.cards[j].workspace
        if (workspace) windows += Model.windowsOf(workspace, surface.frame).length
      }
    }
    return groups + " groups · " + spaces + " spaces · " + windows + " windows"
  }

  // --------------------------------------------------------------- selection

  property int rowIndex: 0
  property int colIndex: 0

  /// The rename field, if one is open. A group is named and a space is numbered,
  /// and Default is a row named "" like any other, so "nothing is being
  /// renamed" needs its own flag rather than a sentinel a real row could also
  /// have had — which made Default and Scratchpads look permanently mid-rename.
  property bool editing: false
  /// "group" or "space".
  property string editingKind: ""
  property string editingGroup: ""
  property int editingSpace: 0
  /// What has been typed so far. Rows are rebuilt whenever a window opens or
  /// closes, and a field rebuilt from the stored name would lose the half of the
  /// name being typed, and the cursor with it.
  property string editingText: ""

  /// Which space has its "move to another group" menu open (0 means none).
  property int movingSlot: 0
  property string movingGroup: ""
  property int moveChoice: 0

  /// Which space has its "which apps live here" menu open (0 means none), the
  /// claims it holds, and the apps that were standing in it when the menu was
  /// opened — captured then, because the menu is a moment, not a live view.
  property int pinningSlot: 0
  property string pinningGroup: ""
  property var pinList: []
  property var pinOpen: []
  property int pinChoice: 0

  property var cards: []

  function registerCard(index, item) {
    var next = surface.cards.slice()
    next[index] = item
    surface.cards = next
  }

  /// A card being torn down has to leave, or the hit test walks a destroyed
  /// object the first time a drag crosses a rebuilt row.
  function deregisterCard(index, item) {
    if (surface.cards[index] !== item) return
    var next = surface.cards.slice()
    delete next[index]
    surface.cards = next
  }

  function cardAt(index) {
    var rows = surface.layout ? surface.layout.rows : []
    for (var r = 0; r < rows.length; r++) {
      var cards = rows[r].cards
      for (var c = 0; c < cards.length; c++)
        if (cards[c].flat === index) return cards[c]
    }
    return null
  }

  /// Which card sits under a point in this surface's own coordinates. Cards
  /// register themselves, so the hit test follows what is actually drawn.
  function cardIndexAt(point) {
    for (var i = 0; i < surface.cards.length; i++) {
      var item = surface.cards[i]
      if (!item || item.cardData === undefined) continue
      var local = item.mapFromItem(null, point.x, point.y)
      if (local.x >= 0 && local.y >= 0 && local.x < item.width && local.y < item.height)
        return item.flatIndex
    }
    return -1
  }

  function clampSelection() {
    var rows = surface.layout ? surface.layout.rows : []
    if (rows.length === 0) {
      surface.rowIndex = 0
      surface.colIndex = 0
      return
    }
    if (surface.rowIndex >= rows.length) surface.rowIndex = rows.length - 1
    if (surface.rowIndex < 0) surface.rowIndex = 0
    var count = rows[surface.rowIndex].cards.length
    if (surface.colIndex >= count) surface.colIndex = Math.max(0, count - 1)
    if (surface.colIndex < 0) surface.colIndex = 0
  }

  function currentCard() {
    var rows = surface.layout ? surface.layout.rows : []
    if (surface.rowIndex >= rows.length) return null
    var cards = rows[surface.rowIndex].cards
    return surface.colIndex < cards.length ? cards[surface.colIndex] : null
  }

  /// The row the selection is on, or nothing when the selection has fallen off
  /// the end of a list that has just been rebuilt.
  function currentRow() {
    var rows = surface.layout ? surface.layout.rows : []
    return surface.rowIndex < rows.length ? rows[surface.rowIndex] : null
  }

  function selectRow(index) {
    surface.rowIndex = index
    surface.colIndex = 0
    surface.clampSelection()
  }

  function selectSpace(cardData) {
    if (!cardData) return
    surface.rowIndex = cardData.row
    surface.colIndex = cardData.col
    surface.clampSelection()
  }

  function moveRow(delta) {
    var rows = surface.layout ? surface.layout.rows : []
    if (rows.length === 0) return
    var next = surface.rowIndex + delta
    if (next < 0 || next >= rows.length) return
    surface.rowIndex = next
    surface.clampSelection()
  }

  function moveColumn(delta) {
    var rows = surface.layout ? surface.layout.rows : []
    if (surface.rowIndex >= rows.length) return
    var count = rows[surface.rowIndex].cards.length
    var next = surface.colIndex + delta
    if (next < 0 || next >= count) return
    surface.colIndex = next
  }

  /// Tab walks the whole grid in reading order and wraps.
  function moveCard(delta) {
    var rows = surface.layout ? surface.layout.rows : []
    var total = Model.rowCardCount(rows)
    if (total === 0) return

    var flat = 0
    for (var r = 0; r < surface.rowIndex; r++) flat += rows[r].cards.length
    flat += surface.colIndex

    var next = (flat + delta + total) % total
    for (var i = 0; i < rows.length; i++) {
      if (next < rows[i].cards.length) {
        surface.rowIndex = i
        surface.colIndex = next
        return
      }
      next -= rows[i].cards.length
    }
  }

  /// Number keys jump to the space with that slot number, preferring the row
  /// the selection is already in.
  function jumpToSlot(slot) {
    var rows = surface.layout ? surface.layout.rows : []
    for (var pass = 0; pass < 2; pass++) {
      var start = pass === 0 ? surface.rowIndex : 0
      var stop = pass === 0 ? surface.rowIndex + 1 : rows.length
      for (var r = start; r < stop; r++) {
        var cards = rows[r].cards
        for (var c = 0; c < cards.length; c++) {
          if (!cards[c].special && cards[c].slot === slot) {
            surface.rowIndex = r
            surface.colIndex = c
            return true
          }
        }
      }
    }
    return false
  }

  function activateCurrent() {
    surface.overview.activateCard(surface.currentCard())
  }

  // ------------------------------------------------------------------ editing

  function beginGroupRename(rowData) {
    if (!rowData || rowData.kind !== "group") return
    // Clear the previous target before the new field is built, but leave the
    // keyboard where the new field is putting it.
    surface.cancelEdit(true)
    // Everything the field reads has to be in place before `editing` flips:
    // that is the property the row's rename Loader watches, and a Loader builds
    // its item the moment it turns true, in this same statement. Fill the buffer
    // afterwards and the field is built reading the empty buffer the clear just
    // left behind, which shows as a rename field with nothing in it.
    surface.editingKind = "group"
    surface.editingGroup = rowData.name
    surface.editingText = rowData.label
    surface.editing = true
  }

  function beginSpaceRename(cardData) {
    if (!cardData || cardData.special) return
    surface.cancelEdit(true)
    // Same order as a group rename: the buffer first, then the flag that builds
    // the field.
    surface.editingKind = "space"
    surface.editingGroup = cardData.groupName
    surface.editingSpace = cardData.slot
    surface.editingText = cardData.label
    surface.editing = true
  }

  /// Closing a rename hands the keyboard back to the arrow-key handler, which
  /// is what a finished or abandoned name means. When a rename is opening, though,
  /// that hand-back must not happen: it is deferred, and by the time it runs the
  /// new field has taken focus, so it would yank the keyboard away from the field
  /// being opened and the field would cancel its own edit.
  function cancelEdit(keepFocusAway) {
    surface.editing = false
    surface.editingKind = ""
    surface.editingGroup = ""
    surface.editingSpace = 0
    surface.editingText = ""
    if (keepFocusAway === true) return
    Qt.callLater(function () { keys.forceActiveFocus() })
  }

  /// Clicking anything that is not the field being edited abandons the edit,
  /// the way a rename behaves on a Mac. Returns true when there was one.
  function cancelEditIfAny() {
    if (!surface.editing) return false
    surface.cancelEdit()
    return true
  }

  /// Same, but a click on the card whose own field is open is left alone so the
  /// field can still be double-clicked or dragged. Returns true when the click
  /// was spent abandoning somebody else's edit.
  function abandonEditUnless(slot, group) {
    if (!surface.editing) return false
    if (surface.editingKind === "space" && surface.editingSpace === Number(slot)
        && surface.editingGroup === group) return false
    if (surface.editingKind === "group" && surface.editingGroup === group) return false
    return surface.cancelEditIfAny()
  }

  function beginMoveMenu(cardData) {
    if (!cardData || cardData.special) return
    surface.movingSlot = cardData.slot
    surface.movingGroup = cardData.groupName

    // Start on the group the space is already in: the arrow keys then walk to
    // the one beside it, which is the common case.
    var choices = surface.moveChoices()
    surface.moveChoice = 0
    for (var i = 0; i < choices.length; i++)
      if (choices[i].name === cardData.groupName) surface.moveChoice = i
  }

  function closeMoveMenu() {
    surface.movingSlot = 0
    surface.movingGroup = ""
    surface.moveChoice = 0
  }

  /// Where a space can go: every group, plus Default for a space that is not in
  /// one. The list is the same on every monitor, so the menu offers the same
  /// names whichever screen you opened it from.
  function moveChoices() {
    return surface.overview.groupChoices()
  }

  function moveStep(delta) {
    var count = surface.moveChoices().length
    if (count === 0) return
    surface.moveChoice = (surface.moveChoice + delta + count) % count
  }

  function moveAccept() {
    var choices = surface.moveChoices()
    var choice = choices[surface.moveChoice]
    if (choice) surface.overview.moveSpace(surface.movingSlot, choice.name)
    surface.closeMoveMenu()
  }

  function isMoving(cardData) {
    return surface.movingSlot !== 0 && cardData !== undefined
      && surface.movingSlot === cardData.slot && surface.movingGroup === cardData.groupName
  }

  // ------------------------------------------------------------- app claims
  //
  // "Which apps live in this space?" The list is what the space claims plus
  // what is standing in it, so the same menu pins a window that is already
  // there and unpins one that was claimed earlier.

  function beginPinMenu(cardData) {
    if (!cardData || cardData.special) return
    surface.pinningSlot = cardData.slot
    surface.pinningGroup = cardData.groupName
    surface.pinOpen = surface.openApps(cardData)
    surface.pinList = surface.pinChoices(cardData.groupName, cardData.slot, surface.pinOpen)
    surface.pinChoice = 0
  }

  function closePinMenu() {
    surface.pinningSlot = 0
    surface.pinningGroup = ""
    surface.pinList = []
    surface.pinOpen = []
    surface.pinChoice = 0
  }

  /// The classes of the windows in a space, lowercased and in order.
  function openApps(cardData) {
    var out = []
    if (!cardData || !cardData.workspace) return out
    var windows = Model.windowsOf(cardData.workspace, surface.frame)
    for (var i = 0; i < windows.length; i++) {
      var appId = String(windows[i].appId || "").toLowerCase()
      if (appId !== "" && out.indexOf(appId) === -1) out.push(appId)
    }
    return out
  }

  function pinChoices(groupName, slot, openApps) {
    var claimed = surface.overview.pinnedApps(groupName, slot)
    var out = []
    for (var i = 0; i < claimed.length; i++) out.push({ app: claimed[i], pinned: true })

    // Unclaimed apps after the claimed ones: the deliberate answers first, and
    // an alphabetised list of what else is here to be asked about.
    var loose = (openApps || []).slice()
    loose.sort(function (left, right) { return left < right ? -1 : 1 })
    for (var l = 0; l < loose.length; l++) {
      if (claimed.indexOf(loose[l]) === -1) out.push({ app: loose[l], pinned: false })
    }
    return out
  }

  function pinStep(delta) {
    var count = surface.pinList.length
    if (count === 0) return
    surface.pinChoice = (surface.pinChoice + delta + count) % count
  }

  /// Toggle one claim and rebuild the list from the config, which has just
  /// changed. The menu stays open: a space usually claims more than one app.
  function pinToggle(index) {
    var entry = surface.pinList[index]
    if (!entry) return
    surface.overview.togglePin(surface.pinningGroup, surface.pinningSlot, entry.app)
    surface.pinList = surface.pinChoices(surface.pinningGroup, surface.pinningSlot, surface.pinOpen)
    surface.pinChoice = index < surface.pinList.length ? index : 0
  }

  function isPinning(cardData) {
    return surface.pinningSlot !== 0 && cardData !== undefined
      && surface.pinningSlot === cardData.slot && surface.pinningGroup === cardData.groupName
  }

  /// Delete the selected space, warning first if it is not empty.
  function requestDeleteSpace(cardData) {
    if (!cardData || cardData.special) return
    surface.overview.requestDeleteSpace(cardData.slot, surface.monitorName)
  }

  function commitGroupName(label) {
    var name = surface.editingGroup
    var mine = surface.editing && surface.editingKind === "group"
    surface.cancelEdit()
    if (mine) surface.overview.renameGroup(name, label)
  }

  function commitSpaceName(label) {
    var group = surface.editingGroup
    var slot = surface.editingSpace
    var mine = surface.editing && surface.editingKind === "space"
    surface.cancelEdit()
    if (mine && slot !== 0) surface.overview.setSpaceName(group, slot, label)
  }

  // ------------------------------------------------------------- window state

  visible: surface.overview.opened
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.namespace: "omarchy-omission-control"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: surface.primary ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  anchors {
    top: true
    bottom: true
    left: true
    right: true
  }

  Component.onCompleted: surface.overview.registerSurface(surface)
  Component.onDestruction: surface.overview.deregisterSurface(surface)

  onVisibleChanged: {
    if (!surface.visible) {
      surface.overview.cancelDrag()
      surface.cancelEdit()
      surface.closeMoveMenu()
      surface.closePinMenu()
      return
    }

    surface.editingGroup = ""
    surface.editingSpace = 0
    surface.closeMoveMenu()
    surface.closePinMenu()
    surface.cards = []
    surface.placeOnCurrentWorkspace()
    Qt.callLater(function () { keys.forceActiveFocus() })
  }

  onRowsChanged: surface.clampSelection()

  /// Open with the cursor on the space the user is standing in.
  function placeOnCurrentWorkspace() {
    var rows = surface.layout ? surface.layout.rows : []
    for (var r = 0; r < rows.length; r++) {
      var cards = rows[r].cards
      for (var c = 0; c < cards.length; c++) {
        if (cards[c].workspace && cards[c].workspace.focused) {
          surface.rowIndex = r
          surface.colIndex = c
          return
        }
      }
    }
    surface.rowIndex = 0
    surface.colIndex = 0
  }

  // --------------------------------------------------------------- the layers

  /// The desktop behind, then the dim on top of it. Omission Control is a look
  /// at the whole desktop, so the wallpaper stays visible rather than a flat
  /// black wall — but it sits under the dim, not over it.
  Image {
    anchors.fill: parent
    visible: surface.settings.wallpaper
    source: surface.visible && surface.settings.wallpaper ? surface.wallpaperUrl : ""
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    opacity: 0.55
  }

  Rectangle {
    anchors.fill: parent
    color: Util.alpha(Color.background, Model.dimAlpha(surface.settings.dim))
  }

  Rectangle {
    anchors.fill: parent
    color: "transparent"

    MouseArea {
      anchors.fill: parent
      onClicked: {
        surface.closeMoveMenu()
        surface.closePinMenu()
        if (surface.cancelEditIfAny()) return
        surface.overview.dismiss()
      }
    }
  }

  Item {
    id: field

    anchors.fill: parent
    anchors.topMargin: surface.chromeMargin + surface.insets.top
    anchors.bottomMargin: surface.chromeMargin + surface.insets.bottom
    anchors.leftMargin: surface.chromeMargin + surface.insets.left
    anchors.rightMargin: surface.chromeMargin + surface.insets.right

    Header {
      id: header
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      surface: surface
    }

    Footer {
      id: footer
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      surface: surface
    }

    Item {
      id: rowsArea

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: header.bottom
      anchors.bottom: footer.top
      anchors.topMargin: Style.spacing.panelGap
      anchors.bottomMargin: Style.spacing.panelGap

      Column {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: surface.gap

        Repeater {
          model: surface.layout.rows

          delegate: GroupRow {
            required property var modelData
            required property int index
            rowIndex: index
            rowData: modelData
            surface: surface
            cardWidth: surface.layout.cardWidth
            cardHeight: surface.layout.cardHeight
          }
        }
      }
    }
  }

  // --------------------------------------------------------------- the ghost

  /// What is being carried, drawn under the pointer on whichever monitor the
  /// pointer is over.
  Rectangle {
    id: ghost

    readonly property string text: surface.overview.dragKind === "space"
      ? (surface.overview.dragGroup === "" ? "space " + surface.overview.dragSlot : surface.overview.dragGroup)
      : surface.overview.dragLabel

    visible: surface.overview.dragging && surface.overview.dropSurface === surface
    x: Math.min(surface.width - width, surface.overview.dropX + Style.space(14))
    y: Math.min(surface.height - height, surface.overview.dropY + Style.space(14))
    width: Math.min(surface.width * 0.6, ghostText.implicitWidth + Style.space(16))
    height: ghostText.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: Util.alpha(Color.background, 0.92)
    border.width: 1
    border.color: Color.accent
    z: 10

    Text {
      id: ghostText
      anchors.centerIn: parent
      anchors.leftMargin: Style.spacing.sm
      anchors.rightMargin: Style.spacing.sm
      text: ghost.text
      color: Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      textFormat: Text.PlainText
      elide: Text.ElideRight
    }
  }

  // -------------------------------------------------------------- the dialog

  /// "This will close windows, are you sure?" — only on the monitor that asked,
  /// and it covers everything, because there is nothing else to do meanwhile.
  Item {
    id: confirmLayer

    anchors.fill: parent
    visible: surface.overview.confirm !== null && surface.primary
    z: 30

    MouseArea {
      anchors.fill: parent
      onClicked: surface.overview.answerConfirm(false)
    }

    Confirm {
      anchors.centerIn: parent
      request: surface.overview.confirm
      onAccepted: surface.overview.answerConfirm(true)
      onRejected: surface.overview.answerConfirm(false)
    }
  }

  // --------------------------------------------------------------- keyboard

  Item {
    id: keys

    width: 0
    height: 0

    Keys.onPressed: function (event) {
      var overview = surface.overview

      // A question asked first: yes or no, nothing else is read.
      if (overview.confirm !== null) {
        if (event.key === Qt.Key_Escape) {
          overview.answerConfirm(false)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          overview.answerConfirm(true)
          event.accepted = true
        }
        return
      }

      if (surface.movingSlot !== 0) {
        if (event.key === Qt.Key_Escape) {
          surface.closeMoveMenu()
          event.accepted = true
        } else if (event.key === Qt.Key_Down) {
          surface.moveStep(1)
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          surface.moveStep(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          surface.moveAccept()
          event.accepted = true
        }
        return
      }

      if (surface.pinningSlot !== 0) {
        if (event.key === Qt.Key_Escape) {
          surface.closePinMenu()
          event.accepted = true
        } else if (event.key === Qt.Key_Down) {
          surface.pinStep(1)
          event.accepted = true
        } else if (event.key === Qt.Key_Up) {
          surface.pinStep(-1)
          event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          surface.pinToggle(surface.pinChoice)
          event.accepted = true
        } else if (event.key === Qt.Key_P) {
          surface.closePinMenu()
          event.accepted = true
        }
        return
      }

      if (event.key === Qt.Key_Escape) {
        if (overview.filtering) {
          overview.filtering = false
          overview.filterText = ""
        } else {
          overview.dismiss()
        }
        event.accepted = true
        return
      }

      if (overview.filtering) {
        // The filter is typed through here rather than into the field in the
        // header, which is only a display: a field that took focus would eat
        // every arrow key and the overlay would go dead.
        if (event.key === Qt.Key_Backspace) {
          overview.filterText = overview.filterText.slice(0, -1)
          if (overview.filterText === "") overview.filtering = false
        } else if (event.text !== "" && !(event.modifiers & Qt.ControlModifier)) {
          overview.filterText += event.text
        }
        event.accepted = true
        return
      }

      switch (event.key) {
      case Qt.Key_Return:
      case Qt.Key_Enter:
        surface.activateCurrent()
        event.accepted = true
        break
      case Qt.Key_Left:
        surface.moveColumn(-1)
        event.accepted = true
        break
      case Qt.Key_Right:
        surface.moveColumn(1)
        event.accepted = true
        break
      case Qt.Key_Up:
        surface.moveRow(-1)
        event.accepted = true
        break
      case Qt.Key_Down:
        surface.moveRow(1)
        event.accepted = true
        break
      case Qt.Key_Tab:
        surface.moveCard(event.modifiers & Qt.ShiftModifier ? -1 : 1)
        event.accepted = true
        break
      case Qt.Key_N:
        overview.newGroup("")
        event.accepted = true
        break
      case Qt.Key_R: {
        var renameRow = surface.currentRow()
        if (renameRow && renameRow.kind === "group") surface.beginGroupRename(renameRow)
        event.accepted = true
        break
      }
      case Qt.Key_M:
        if (surface.isMoving(surface.currentCard())) surface.closeMoveMenu()
        else surface.beginMoveMenu(surface.currentCard())
        event.accepted = true
        break
      case Qt.Key_P:
        if (surface.isPinning(surface.currentCard())) surface.closePinMenu()
        else surface.beginPinMenu(surface.currentCard())
        event.accepted = true
        break
      case Qt.Key_X: {
        // Delete the whole group, but only when the selection is on one: on the
        // Default row or the Scratchpads row there is no group to delete, and
        // reaching past the end of the list would throw.
        var groupRow = surface.currentRow()
        if (groupRow && groupRow.kind === "group")
          overview.requestRemoveGroup(groupRow.name, surface.monitorName)
        event.accepted = true
        break
      }
      case Qt.Key_Delete:
        // Delete only. Backspace is taken by the filter, and a key that both
        // deleted a space and erased filter text would be a bad bargain.
        surface.requestDeleteSpace(surface.currentCard())
        event.accepted = true
        break
      case Qt.Key_Slash:
        overview.filtering = true
        overview.filterText = ""
        event.accepted = true
        break
      default:
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
          surface.jumpToSlot(event.key - Qt.Key_0)
          event.accepted = true
        } else if (event.key === Qt.Key_0) {
          surface.jumpToSlot(10)
          event.accepted = true
        }
        break
      }
    }
  }
}
