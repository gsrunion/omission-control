pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

/// One row of Mission Control: a group on the left, its spaces to the right.
///
/// The label box is also where the group is edited — renamed in place, given
/// another space, or deleted — so a group never needs a dialog of its own.
Item {
  id: row

  required property var rowData
  required property int rowIndex
  required property var surface

  property real cardWidth: 100
  property real cardHeight: 60

  readonly property real gap: Style.spacing.md
  readonly property real labelWidth: Style.space(176)
  readonly property var overview: row.surface.overview

  readonly property bool isGroup: row.rowData.kind === "group"
  readonly property bool renaming: row.surface.editingGroup === row.rowData.name
    && row.surface.editingSpace === ""
  readonly property bool dropRow: row.overview.dragging && row.overview.dragKind === "space"
    && row.overview.dropSurface === row.surface && row.overview.dropIndex >= 0

  // A group whose spaces all live on another monitor still gets a row, but a
  // slim one: it is a place to drop a space, not an empty picture frame.
  readonly property real compactHeight: Math.max(Style.space(44), buttons.implicitHeight + Style.space(10))
  readonly property real rowHeight: row.rowData.cards.length > 0 ? row.cardHeight : row.compactHeight

  height: row.rowHeight
  width: parent ? parent.width : 0

  // ----------------------------------------------------------- the label box
  Rectangle {
    id: label

    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    width: row.labelWidth
    radius: Style.cornerRadius
    color: Util.alpha(Color.background, 0.75)
    border.width: row.surface.rowIndex === row.rowIndex ? 2 : 1
    border.color: row.surface.rowIndex === row.rowIndex
      ? Color.accent : Util.alpha(Color.menu.text, 0.15)

    Rectangle {
      id: swatch
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.margins: Style.spacing.xs
      width: Style.space(4)
      radius: Style.cornerRadius
      color: row.rowData.color !== "" ? row.rowData.color : Util.alpha(Color.menu.text, 0.3)
    }

    Column {
      anchors.left: swatch.right
      anchors.leftMargin: Style.spacing.sm
      anchors.right: buttons.left
      anchors.rightMargin: Style.spacing.sm
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xxs

      Loader {
        active: row.renaming
        width: parent.width
        sourceComponent: TextField {
          id: editor
          width: parent ? parent.width : 0
          text: row.rowData.label
          color: Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.body
          font.bold: true
          selectByMouse: true
          onAccepted: row.surface.commitGroupName(text)
          onEditingFinished: row.surface.commitGroupName(text)
          Keys.onEscapePressed: row.surface.cancelEdit()
          Component.onCompleted: forceActiveFocus()
        }
      }

      Text {
        visible: !row.renaming
        width: parent.width
        text: row.rowData.label
        color: Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.body
        font.bold: true
        textFormat: Text.PlainText
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        text: row.rowData.kind !== "group" ? String(row.rowData.cards.length)
          : row.rowData.cards.length + (row.rowData.cards.length === 1 ? " space" : " spaces")
        color: Util.alpha(Color.menu.text, 0.5)
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        textFormat: Text.PlainText
      }
    }

    Row {
      id: buttons
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.xs
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xxs
      visible: row.isGroup

      IconButton {
        glyph: "\u{f067}"
        tip: "Add a space to this group"
        onClicked: row.overview.addSpace(row.rowData.name)
      }

      IconButton {
        glyph: "\u{f068}"
        tip: "Take this group's last space back"
        enabled: row.rowData.cards.length > 1
        onClicked: row.overview.removeSpace(row.rowData.name, row.rowData.cards[row.rowData.cards.length - 1].slot)
      }

      IconButton {
        glyph: "\u{f1f8}"
        danger: true
        tip: "Delete this group (its spaces stay)"
        onClicked: row.overview.removeGroup(row.rowData.name)
      }
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: row.surface.selectRow(row.rowIndex)
      onDoubleClicked: if (row.isGroup) row.surface.beginGroupRename(row.rowData)
    }
  }

  // ------------------------------------------------------------- the spaces
  Repeater {
    model: row.rowData.cards

    delegate: SpaceCard {
      required property var modelData
      required property int index
      x: row.labelWidth + row.gap + index * (row.cardWidth + row.gap)
      y: 0
      width: row.cardWidth
      height: row.cardHeight
      cardData: modelData
      flatIndex: modelData.flat
      surface: row.surface
    }
  }
}
