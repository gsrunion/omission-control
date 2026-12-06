pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import "Model.js" as Model

/// One window inside a space card.
///
/// In "live" previews this is a screencopy of the real window placed where it
/// actually sits on the workspace; in "icons" it is just the app icon. Left-drag
/// picks it up to move it to another space, click focuses it, middle-click
/// closes it.
Item {
  id: tile

  required property var entry
  required property var card
  required property var surface

  readonly property var overview: tile.surface.overview
  readonly property var settings: tile.overview.settings

  readonly property bool live: tile.settings.previews === "live"
    && tile.entry.toplevel !== null
    && tile.entry.toplevel.wayland !== null
    && !tile.overview.dragging
  readonly property bool matched: Model.matches(tile.entry, tile.overview.filterText)
  readonly property bool dimmed: tile.overview.filterText !== "" && !tile.matched
  readonly property bool held: tile.overview.dragKind === "window"
    && tile.overview.dragAddresses.indexOf(tile.entry.address) !== -1
  readonly property string label: tile.entry.title || tile.entry.appId || "window"

  readonly property var desktopEntry: tile.entry.appId
    ? DesktopEntries.heuristicLookup(tile.entry.appId)
    : null
  readonly property string iconSource: {
    var name = tile.desktopEntry && tile.desktopEntry.icon ? tile.desktopEntry.icon : tile.entry.appId
    var path = name ? Quickshell.iconPath(name, true) : ""
    return path !== "" ? path : Quickshell.iconPath("application-x-executable", true)
  }

  opacity: tile.held ? 0.25 : (tile.dimmed ? 0.25 : 1)

  Behavior on opacity {
    NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
  }

  Rectangle {
    id: frame

    anchors.fill: parent
    anchors.margins: 1
    radius: Style.cornerRadius > 0 ? Style.cornerRadius : 3
    color: Util.alpha(Color.background, 0.92)
    clip: true
    border.width: hover.containsMouse ? 2 : 1
    border.color: hover.containsMouse ? Color.accent : Util.alpha(Color.menu.text, 0.22)

    Loader {
      anchors.fill: parent
      active: tile.live && tile.surface.visible
      sourceComponent: ScreencopyView {
        captureSource: tile.entry.toplevel.wayland
        live: true
        paintCursor: false
      }
    }

    Image {
      id: appIcon

      // One number drives the icon and its decode size; binding one to the
      // other makes Qt report a loop.
      readonly property real side: Math.max(8, Math.min(Style.space(48), Math.min(parent.width, parent.height) * 0.55))

      anchors.centerIn: parent
      visible: !tile.live
      source: tile.live ? "" : tile.iconSource
      sourceSize.width: appIcon.side
      sourceSize.height: appIcon.side
      width: appIcon.side
      height: appIcon.side
      fillMode: Image.PreserveAspectFit
      asynchronous: true
      smooth: true
    }

    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Math.min(Style.space(18), frame.height * 0.3)
      visible: tile.settings.titles && frame.height > Style.space(34)
      color: Util.alpha(Color.background, 0.85)

      Text {
        anchors.fill: parent
        anchors.leftMargin: Style.spacing.sm
        anchors.rightMargin: Style.spacing.sm
        text: tile.label
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        textFormat: Text.PlainText
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
      }
    }
  }

  MouseArea {
    id: hover

    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    property point origin: Qt.point(0, 0)
    property bool dragging: false

    onPressed: function (mouse) {
      origin = Qt.point(mouse.x, mouse.y)
      dragging = false
    }

    onPositionChanged: function (mouse) {
      if (!pressed || !(mouse.buttons & Qt.LeftButton)) return
      var point = mapToItem(null, mouse.x, mouse.y)

      if (!dragging) {
        if (Math.abs(mouse.x - origin.x) < 8 && Math.abs(mouse.y - origin.y) < 8) return
        dragging = true
        tile.surface.overview.beginWindowDrag(tile.surface, [tile.entry.address], tile.card.id, tile.label, point)
        return
      }
      tile.surface.overview.updateDrag(tile.surface, point)
    }

    onReleased: if (dragging) tile.surface.overview.endDrag()

    onCanceled: {
      if (!dragging) return
      dragging = false
      tile.surface.overview.cancelDrag()
    }

    onClicked: function (mouse) {
      if (dragging) return
      if (mouse.button === Qt.MiddleButton) tile.overview.closeWindow(tile.entry)
      else tile.overview.activateWindow(tile.entry)
    }
  }

  /// Two little buttons that only appear when the pointer is over the tile: pin
  /// this app to this space, and close the window. The pin is the whole feature
  /// in one glyph — pin Blender here and every future Blender window lands
  /// here, which is also how a layout comes back on its own after a reboot.
  Row {
    id: actions

    readonly property string appId: String(tile.entry.appId || "")
    readonly property bool claimable: !tile.card.special && actions.appId !== ""
    readonly property bool claimed: actions.claimable
      && tile.overview.isPinned(tile.card.groupName, tile.card.slot, actions.appId)

    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Style.spacing.xs
    visible: hover.containsMouse && tile.width > Style.space(56) && tile.height > Style.space(40)
    spacing: Style.spacing.xxs
    z: 3

    Rectangle {
      id: pinButton

      visible: actions.claimable
      width: closeButton.diameter
      height: closeButton.diameter
      radius: width / 2
      color: actions.claimed || pinHover.containsMouse ? Color.accent : Util.alpha(Color.background, 0.9)
      border.width: 1
      border.color: Util.alpha(Color.menu.text, 0.35)

      Text {
        anchors.centerIn: parent
        text: "\u{f08d}"
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: pinHover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.overview.togglePin(tile.card.groupName, tile.card.slot, actions.appId)
      }
    }

    /// The little ✕ that only appears when the pointer is over the tile.
    Rectangle {
      id: closeButton

      readonly property real diameter: Style.space(18)

      width: closeButton.diameter
      height: closeButton.diameter
      radius: closeButton.diameter / 2
      color: closeHover.containsMouse ? Color.urgent : Util.alpha(Color.background, 0.9)
      border.width: 1
      border.color: Util.alpha(Color.menu.text, 0.35)

      Text {
        anchors.centerIn: parent
        text: "\u{f00d}"
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
      }

      MouseArea {
        id: closeHover
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.overview.closeWindow(tile.entry)
      }
    }
  }
}
