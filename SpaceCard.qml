pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Model.js" as Model

/// One workspace slot: the card Mission Control is made of.
///
/// The strip across the top names the space and is the handle for dragging the
/// space itself from one group to another; the body below shows what is in it.
Rectangle {
  id: card

  required property var cardData
  required property int flatIndex
  required property var surface

  readonly property var overview: card.surface.overview
  readonly property var settings: card.overview.settings
  readonly property string accent: card.cardData.color !== "" ? card.cardData.color : Color.menu.text

  readonly property var windows: card.cardData.workspace
    ? Model.windowsOf(card.cardData.workspace, card.surface.frame)
    : []
  readonly property bool current: card.cardData.workspace !== null && card.cardData.workspace.focused
  readonly property bool selected: card.surface.rowIndex === card.cardData.row
    && card.surface.colIndex === card.cardData.col
  readonly property bool dropTarget: card.overview.dragging && card.overview.dropIndex === card.flatIndex
    && card.overview.dragKind === "window"
  readonly property bool spaceTarget: card.overview.dragging && card.overview.dropIndex === card.flatIndex
    && card.overview.dragKind === "space"
    && card.cardData.slot !== card.overview.dragSlot
  readonly property bool held: card.overview.dragKind === "space" && card.overview.dragSlot === card.cardData.slot
  readonly property bool renaming: card.surface.editingSpace === card.cardData.slot
    && card.surface.editingGroup === card.cardData.groupName

  readonly property real stripHeight: Math.max(Style.space(18), Style.font.body + Style.space(8))

  radius: Style.cornerRadius
  color: Util.alpha(Color.background, card.overview.settings.wallpaper ? 0.55 : 0.85)
  border.width: card.current || card.selected ? 2 : 1
  border.color: card.dropTarget || card.spaceTarget
    ? Color.accent
    : (card.current ? card.accent : (card.selected ? Color.accent : Util.alpha(Color.menu.text, 0.18)))
  opacity: card.held ? 0.4 : 1

  Behavior on border.color {
    ColorAnimation { duration: Style.duration(120) }
  }

  Behavior on opacity {
    NumberAnimation { duration: Style.duration(120) }
  }

  // ------------------------------------------------------------- the strip
  Rectangle {
    id: strip

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    height: card.stripHeight
    radius: Style.cornerRadius
    color: card.spaceTarget ? Color.accent : Util.alpha(card.accent, card.cardData.groupName === "" ? 0.10 : 0.28)

    // Squares off the bottom edge so the strip meets the body cleanly.
    Rectangle {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      height: Style.cornerRadius
      color: parent.color
    }

    Item {
      id: slotBadge

      readonly property real diameter: Math.max(Style.space(14), card.stripHeight - Style.space(6))

      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.sm
      anchors.verticalCenter: parent.verticalCenter
      width: diameter
      height: diameter

      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: Util.alpha(Color.background, 0.6)
      }

      Text {
        anchors.centerIn: parent
        text: card.cardData.special ? "\u{f690}" : String(card.cardData.slot)
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        textFormat: Text.PlainText
      }
    }

    Loader {
      id: nameField
      active: card.renaming
      anchors.left: slotBadge.right
      anchors.leftMargin: Style.spacing.sm
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter

      sourceComponent: TextField {
        id: editor
        text: card.cardData.label
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.body
        selectByMouse: true
        onAccepted: card.surface.commitSpaceName(text)
        onEditingFinished: card.surface.commitSpaceName(text)
        Keys.onEscapePressed: card.surface.cancelEdit()
        Component.onCompleted: forceActiveFocus()
      }
    }

    Text {
      visible: !card.renaming
      anchors.left: slotBadge.right
      anchors.leftMargin: Style.spacing.sm
      anchors.right: countText.left
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter
      text: card.cardData.label
      color: Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      textFormat: Text.PlainText
      elide: Text.ElideRight
    }

    Text {
      id: countText
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.sm
      anchors.verticalCenter: parent.verticalCenter
      text: card.windows.length > 0 ? String(card.windows.length) : ""
      color: Util.alpha(Color.menu.text, 0.6)
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.caption
      textFormat: Text.PlainText
    }

    // Dragging the strip moves the space itself from one group to another.
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.OpenHandCursor

      property point origin: Qt.point(0, 0)
      property bool dragging: false

      onPressed: function (mouse) {
        card.surface.selectSpace(card.cardData)
        origin = Qt.point(mouse.x, mouse.y)
        dragging = false
      }

      onPositionChanged: function (mouse) {
        if (!pressed || !(mouse.buttons & Qt.LeftButton)) return
        var point = mapToItem(null, mouse.x, mouse.y)

        if (!dragging) {
          if (Math.abs(mouse.x - origin.x) < 6 && Math.abs(mouse.y - origin.y) < 6) return
          dragging = true
          card.surface.overview.beginSpaceDrag(card.surface, card.cardData.groupName, card.cardData.slot, point)
          return
        }
        card.surface.overview.updateDrag(card.surface, point)
      }

      onReleased: if (dragging) card.surface.overview.endDrag()

      onCanceled: {
        if (!dragging) return
        dragging = false
        card.surface.overview.cancelDrag()
      }

      onDoubleClicked: card.surface.beginSpaceRename(card.cardData)
    }
  }

  // --------------------------------------------------------------- the body
  Item {
    id: body

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: strip.bottom
    anchors.bottom: parent.bottom
    anchors.margins: Style.spacing.xs
    clip: true

    // Live previews: each window drawn where it really sits.
    Repeater {
      model: card.settings.previews === "live" ? card.windows : []

      delegate: WindowTile {
        required property var modelData
        x: body.width * modelData.rect.x
        y: body.height * modelData.rect.y
        width: Math.max(Style.space(24), body.width * modelData.rect.width)
        height: Math.max(Style.space(16), body.height * modelData.rect.height)
        entry: modelData
        card: card.cardData
        surface: card.surface
      }
    }

    // Icons: a grid of whatever is open, no live capture.
    Grid {
      anchors.fill: parent
      anchors.margins: Style.spacing.xs
      visible: card.settings.previews !== "live"
      columns: Math.max(1, Math.floor(body.width / Style.space(40)))
      spacing: Style.spacing.sm

      Repeater {
        model: card.settings.previews === "live" ? [] : card.windows

        delegate: Image {
          required property var modelData
          width: Style.space(32)
          height: Style.space(32)
          source: tileIcon(modelData)
          sourceSize.width: width
          sourceSize.height: height
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          opacity: card.overview.filterText !== "" && !Model.matches(modelData, card.overview.filterText) ? 0.25 : 1

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: card.overview.activateWindow(modelData)
          }
        }
      }
    }

    Text {
      anchors.centerIn: parent
      visible: card.windows.length === 0
      text: "empty"
      color: Util.alpha(Color.menu.text, 0.35)
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.caption
      textFormat: Text.PlainText
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: card.overview.activateCard(card.cardData)
      onEntered: card.surface.selectSpace(card.cardData)
    }
  }

  /// Icons for the "icons" preview mode, which has no screencopy to show.
  function tileIcon(entry) {
    var desktop = entry.appId ? DesktopEntries.heuristicLookup(entry.appId) : null
    var name = desktop && desktop.icon ? desktop.icon : entry.appId
    var path = name ? Quickshell.iconPath(name, true) : ""
    return path !== "" ? path : Quickshell.iconPath("application-x-executable", true)
  }
}
