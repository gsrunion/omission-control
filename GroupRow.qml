pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

/// One row of Omission Control: a group on the left, its spaces to the right.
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
  readonly property bool renaming: row.surface.editing
    && row.surface.editingKind === "group"
    && row.surface.editingGroup === row.rowData.name
  readonly property bool dropRow: row.overview.dragging && row.overview.dragKind === "space"
    && row.overview.dropSurface === row.surface && row.overview.dropIndex >= 0

  // A group whose spaces all live on another monitor still gets a row, but a
  // slim one: it is a place to drop a space, not an empty picture frame.
  readonly property real compactHeight: Math.max(Style.space(44),
    names.implicitHeight + buttons.implicitHeight + Style.space(18))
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

    // Under the name and the buttons on purpose: a click anywhere in the box
    // selects the row, but a click in the rename field has to reach the field.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        if (row.surface.cancelEditIfAny()) return
        row.surface.closeMoveMenu()
        row.surface.selectRow(row.rowIndex)
      }
      onDoubleClicked: if (row.isGroup) row.surface.beginGroupRename(row.rowData)
    }

    Column {
      id: names
      anchors.left: swatch.right
      anchors.leftMargin: Style.spacing.sm
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.sm
      anchors.top: parent.top
      anchors.topMargin: Style.spacing.xs
      spacing: Style.spacing.xxs

      Loader {
        active: row.renaming
        width: parent.width
        sourceComponent: TextField {
          id: editor
          width: parent ? parent.width : 0
          // What has been typed, not what is stored: the rows are rebuilt when a
          // window opens or closes and the field is rebuilt with them.
          text: row.surface.editingText
          color: Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.body
          font.bold: true
          selectByMouse: true

          // Qt emits editingFinished *before* accepted, so the commit lives in
          // accepted alone. Losing focus is what a click outside amounts to, and
          // that is the only thing left to cancel the name.
          property bool done: false
          onTextEdited: row.surface.editingText = text
          onAccepted: {
            done = true
            row.surface.commitGroupName(text)
          }
          Keys.onEscapePressed: {
            done = true
            row.surface.cancelEdit()
          }
          // Losing focus is what a click outside looks like, but only this field
          // may cancel its own edit. When another field opens, the field being
          // torn down loses focus as part of that, and cancelling there would
          // close the field that was just opened and loop the row's binding.
          onActiveFocusChanged: {
            if (activeFocus || done) return
            // Only this field may cancel this edit: when another field opens,
            // the one being torn down loses focus as part of that, and
            // cancelling there would close the field that was just opened.
            if (row.renaming)
              row.surface.cancelEdit()
          }
          Component.onCompleted: {
            forceActiveFocus()
            // Select the whole name so typing replaces it, which is what a
            // rename on a Mac does; a bare cursor just inserts.
            Qt.callLater(selectAll)
          }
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
        text: row.rowData.cards.length + (row.rowData.cards.length === 1 ? " space" : " spaces")
        color: Util.alpha(Color.menu.text, 0.5)
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        textFormat: Text.PlainText
      }
    }

    // Under the name, not beside it: a group's name needs the whole width, and
    // these are not something to hide behind a hover nobody knows about. Last
    // in the box so a press on a button is a press on the button.
    Row {
      id: buttons
      anchors.left: swatch.right
      anchors.leftMargin: Style.spacing.sm
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.spacing.xs
      spacing: Style.spacing.xxs

      IconButton {
        visible: row.isGroup
        glyph: "\u{f044}"
        tip: "Rename this group"
        active: row.renaming
        onClicked: row.surface.beginGroupRename(row.rowData)
      }

      IconButton {
        visible: row.isGroup || row.rowData.kind === "unassigned"
        glyph: "\u{f067}"
        tip: row.isGroup ? "Add an empty space to this group" : "Add an empty space"
        onClicked: row.overview.addSpace(row.rowData.name, row.surface.monitorName)
      }

      IconButton {
        visible: row.isGroup
        glyph: "\u{f1f8}"
        danger: true
        tip: "Delete this group and every space in it"
        onClicked: row.overview.requestRemoveGroup(row.rowData.name, row.surface.monitorName)
      }

      // Deleting a space hides it; this is how it comes back.
      IconButton {
        visible: row.rowData.kind === "unassigned" && row.surface.hiddenSlots.length > 0
        glyph: "\u{f0e2}"
        tip: "Bring back the spaces deleted on this monitor"
        onClicked: row.overview.showAllHidden(row.surface.monitorName)
      }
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
