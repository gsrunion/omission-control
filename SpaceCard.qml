pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Model.js" as Model

/// One workspace slot: the card Omission Control is made of.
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
  readonly property bool renaming: card.surface.editing
    && card.surface.editingKind === "space"
    && card.surface.editingSpace === card.cardData.slot
    && card.surface.editingGroup === card.cardData.groupName

  /// The apps this space claims, and whether its "which apps live here" menu is
  /// the one that is open.
  readonly property var pinnedApps: card.overview.pinnedApps(
    card.cardData.groupName, card.cardData.slot)
  readonly property bool pinning: card.surface.isPinning(card.cardData)

  readonly property real stripHeight: Math.max(Style.space(18), Style.font.body + Style.space(8))

  z: card.surface.isMoving(card.cardData) ? 20 : 0

  // A drag has to be able to ask what is under the pointer, and the only list
  // worth walking is the cards this surface has drawn. A rebuilt model reuses
  // delegates with new numbers, so the registration follows the number.
  Component.onCompleted: card.surface.registerCard(card.flatIndex, card)
  onFlatIndexChanged: card.surface.registerCard(card.flatIndex, card)
  Component.onDestruction: card.surface.deregisterCard(card.flatIndex, card)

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
      // Above the strip's own MouseArea, which covers the whole strip to drag
      // the space: a click in the field has to land in the field.
      z: 2
      anchors.left: slotBadge.right
      anchors.leftMargin: Style.spacing.sm
      anchors.right: actions.left
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter

      sourceComponent: TextField {
        id: editor
        // What has been typed, not what is stored: the rows are rebuilt when a
        // window opens or closes and the field is rebuilt with them.
        text: card.surface.editingText
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.body
        selectByMouse: true

        // Qt emits editingFinished *before* accepted, so the commit lives in
        // accepted alone. Losing focus is what a click outside amounts to, and
        // that is the only thing left to cancel the name.
        property bool done: false
        onTextEdited: card.surface.editingText = text
        onAccepted: {
          done = true
          card.surface.commitSpaceName(text)
        }
        Keys.onEscapePressed: {
          done = true
          card.surface.cancelEdit()
        }
        // Losing focus is what a click outside looks like, but only this field
        // may cancel its own edit: when another field opens the field being torn
        // down loses focus as part of that, and cancelling there would close the
        // field that was just opened and loop the card's binding.
        onActiveFocusChanged: {
          if (activeFocus || done) return
          // Only this field may cancel this edit: when another field opens, the
          // one being torn down loses focus as part of that, and cancelling
          // there would close the field that was just opened and loop the
          // card's binding.
          if (card.renaming)
            card.surface.cancelEdit()
        }
        Component.onCompleted: {
          card.surface.registerCard(card.flatIndex, card)
          forceActiveFocus()
          // Select the whole name so typing replaces it, which is what a rename
          // on a Mac does; a bare cursor just inserts.
          Qt.callLater(selectAll)
        }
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
      anchors.right: actions.left
      anchors.rightMargin: Style.spacing.xs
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
        if (card.surface.abandonEditUnless(card.cardData.slot, card.cardData.groupName)) return
        card.surface.closeMoveMenu()
        card.surface.closePinMenu()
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

    // Declared after the drag area so the buttons sit on top of it: a press on
    // one of these is a press on the button, not the start of a drag.
    Row {
      id: actions

      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xxs
      visible: !card.cardData.special

      StripButton {
        glyph: "\u{f044}"
        active: card.renaming
        onClicked: card.surface.beginSpaceRename(card.cardData)
      }

      StripButton {
        glyph: "\u{f08d}"
        active: card.pinning || card.pinnedApps.length > 0
        onClicked: {
          if (card.pinning) card.surface.closePinMenu()
          else card.surface.beginPinMenu(card.cardData)
        }
      }

      StripButton {
        glyph: "\u{f0b2}"
        active: card.surface.isMoving(card.cardData)
        onClicked: {
          if (card.surface.isMoving(card.cardData)) card.surface.closeMoveMenu()
          else card.surface.beginMoveMenu(card.cardData)
        }
      }

      StripButton {
        glyph: "\u{f00d}"
        danger: true
        onClicked: card.surface.requestDeleteSpace(card.cardData)
      }
    }
  }

  /// The little glyph buttons in a space's strip: move it, delete it.
  component StripButton: Rectangle {
    id: stripButton

    required property string glyph
    property bool danger: false
    property bool active: false
    signal clicked()

    width: Style.space(16)
    height: Style.space(16)
    radius: Style.cornerRadius
    color: stripButton.active
      ? Style.selectedFill
      : (stripArea.containsMouse
        ? (stripButton.danger ? Util.alpha(Color.urgent, 0.30) : Style.hoverFill)
        : "transparent")
    border.width: 1
    border.color: stripButton.active
      ? Color.accent
      : Util.alpha(Color.menu.text, stripArea.containsMouse ? 0.35 : 0.18)

    Behavior on color {
      ColorAnimation { duration: Style.duration(120) }
    }

    Text {
      anchors.centerIn: parent
      text: stripButton.glyph
      color: stripButton.danger && stripArea.containsMouse ? Color.urgent : Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.caption
      renderType: Text.NativeRendering
    }

    MouseArea {
      id: stripArea
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: stripButton.clicked()
    }
  }

  // ------------------------------------------------------------- the move menu

  /// "Which group should this space belong to?" Dragging the strip does the same
  /// thing, but nothing about a strip says that, so the button says it.
  Rectangle {
    id: moveMenu

    visible: card.surface.isMoving(card.cardData)
    z: 40
    anchors.top: strip.bottom
    anchors.left: parent.left
    anchors.leftMargin: Style.space(6)
    width: Math.max(card.width * 0.8, Style.space(150))
    height: moveColumn.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: Util.alpha(Color.background, 0.98)
    border.width: 1
    border.color: Color.accent

    Column {
      id: moveColumn

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.spacing.xs
      anchors.rightMargin: Style.spacing.xs
      anchors.topMargin: Style.spacing.xs
      spacing: Style.spacing.xxs

      Repeater {
        model: card.overview.groupChoices()

        delegate: Rectangle {
          required property var modelData
          required property int index

          readonly property bool here: modelData.name === card.cardData.groupName
          readonly property bool chosen: card.surface.moveChoice === index

          width: moveColumn.width
          height: moveRowLabel.implicitHeight + Style.space(8)
          radius: Style.cornerRadius
          color: chosen ? Style.selectedFill
            : (moveRowArea.containsMouse ? Style.hoverFill : "transparent")
          enabled: !here
          opacity: here ? 0.4 : 1

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.xs
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.xs

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(4)
              height: parent.implicitHeight
              radius: Style.cornerRadius
              color: modelData.color !== "" ? modelData.color : Util.alpha(Color.menu.text, 0.3)
            }

            Text {
              id: moveRowLabel
              text: modelData.label + (here ? " (here)" : "")
              color: Color.menu.text
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              textFormat: Text.PlainText
            }
          }

          MouseArea {
            id: moveRowArea
            anchors.fill: parent
            enabled: parent.enabled
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: card.surface.moveChoice = parent.index
            onClicked: {
              card.overview.moveSpace(card.cardData.slot, modelData.name)
              card.surface.closeMoveMenu()
            }
          }
        }
      }
    }
  }

  // ------------------------------------------------------------- the pins menu

  /// "Which apps live here?" One line for everything the space claims and one
  /// for everything standing in it, so the same menu pins what is already there
  /// and lets go of what was claimed before. It stays open after a choice: a
  /// space usually claims more than one app.
  Rectangle {
    id: pinsMenu

    visible: card.pinning
    z: 40
    anchors.top: strip.bottom
    anchors.left: parent.left
    anchors.leftMargin: Style.space(6)
    width: Math.max(card.width * 0.8, Style.space(160))
    height: pinColumn.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: Util.alpha(Color.background, 0.98)
    border.width: 1
    border.color: card.accent

    Column {
      id: pinColumn

      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.spacing.xs
      anchors.rightMargin: Style.spacing.xs
      anchors.topMargin: Style.spacing.xs
      spacing: Style.spacing.xxs

      Repeater {
        model: card.pinning ? card.surface.pinList : []

        delegate: Rectangle {
          required property var modelData
          required property int index

          readonly property bool chosen: card.surface.pinChoice === index

          width: pinColumn.width
          height: pinLabel.implicitHeight + Style.space(8)
          radius: Style.cornerRadius
          color: chosen ? Style.selectedFill : (pinArea.containsMouse ? Style.hoverFill : "transparent")

          Row {
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.xs
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.xs

            Text {
              text: modelData.pinned ? "\u{f00c}" : "\u{f10c}"
              color: modelData.pinned ? card.accent : Util.alpha(Color.menu.text, 0.35)
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              renderType: Text.NativeRendering
            }

            Text {
              id: pinLabel
              text: modelData.app
              color: modelData.pinned ? Color.menu.text : Util.alpha(Color.menu.text, 0.7)
              font.family: Style.font.menuFamily
              font.pixelSize: Style.font.caption
              textFormat: Text.PlainText
              elide: Text.ElideRight
            }
          }

          MouseArea {
            id: pinArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: card.surface.pinChoice = index
            onClicked: card.surface.pinToggle(index)
          }
        }
      }

      Text {
        visible: card.pinning && card.surface.pinList.length === 0
        text: "nothing here to claim"
        color: Util.alpha(Color.menu.text, 0.5)
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        textFormat: Text.PlainText
      }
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

    // Icons: a grid of whatever is open, no live capture. With previews off the
    // card is the strip and nothing more, which is what makes a screenful of
    // groups readable.
    Grid {
      anchors.fill: parent
      anchors.margins: Style.spacing.xs
      visible: card.settings.previews === "icon"
      columns: Math.max(1, Math.floor(body.width / Style.space(40)))
      spacing: Style.spacing.sm

      Repeater {
        model: card.settings.previews === "icon" ? card.windows : []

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
      onClicked: {
        if (card.surface.abandonEditUnless(card.cardData.slot, card.cardData.groupName)) return
        card.surface.closeMoveMenu()
        card.surface.closePinMenu()
        card.overview.activateCard(card.cardData)
      }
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
