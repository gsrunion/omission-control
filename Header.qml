pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui

/// Title line above the rows: what this screen is showing, the search box, and
/// the one button that adds a group.
Item {
  id: header

  required property var surface

  readonly property var overview: header.surface.overview
  readonly property real titleHeight: Style.font.title + Style.space(6)

  implicitHeight: titleHeight + Style.spacing.sm + Style.font.caption

  Row {
    id: titleRow
    anchors.left: parent.left
    anchors.top: parent.top
    spacing: Style.spacing.md
    height: header.titleHeight

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: "Omission Control"
      color: Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.title
      font.bold: true
      textFormat: Text.PlainText
    }

    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: header.surface.monitorName
      color: Util.alpha(Color.menu.text, 0.45)
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      textFormat: Text.PlainText
    }

    // The search box only exists while it is being typed in, and it is a
    // display, not the thing being typed into: the overlay's own key handler
    // reads the keystrokes. A field that grabbed focus here would swallow every
    // arrow key and the keyboard navigation would be dead the moment anyone
    // pressed /.
    Loader {
      anchors.verticalCenter: parent.verticalCenter
      active: header.overview.filtering
      width: Style.space(220)

      sourceComponent: Rectangle {
        width: parent.width
        height: Style.space(22)
        radius: Style.cornerRadius
        color: Util.alpha(Color.background, 0.8)
        border.width: 1
        border.color: Color.accent

        TextField {
          anchors.fill: parent
          anchors.leftMargin: Style.spacing.sm
          anchors.rightMargin: Style.spacing.sm
          text: header.overview.filterText
          placeholderText: "filter windows…"
          color: Color.menu.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.body
          readOnly: true
          focus: false
        }
      }
    }
  }

  IconButton {
    id: newGroupButton
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.topMargin: Style.spacing.xxs
    glyph: "\u{f067}"
    tip: "New group"
    onClicked: header.overview.newGroup("")
  }

  Text {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    text: header.surface.summary
    color: Util.alpha(Color.menu.text, 0.5)
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.caption
    textFormat: Text.PlainText
  }
}
