pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

/// The one dialog Omission Control has: "this will close windows, are you
/// sure?". Only ever shown for something that cannot be undone.
///
/// The request is the object MissionControl.askConfirm built; the panel does
/// not act on it, it only reports which button was pressed.
Rectangle {
  id: panel

  required property var request
  signal accepted()
  signal rejected()

  width: Math.min(Style.space(460), Math.max(title.implicitWidth, body.implicitWidth) + Style.space(48))
  height: content.implicitHeight + Style.space(32)
  radius: Style.cornerRadius
  color: Util.alpha(Color.background, 0.97)
  border.width: 2
  border.color: Color.urgent

  Column {
    id: content
    anchors.centerIn: parent
    width: parent.width - Style.space(32)
    spacing: Style.spacing.sm

    Text {
      id: title
      width: parent.width
      text: panel.request ? panel.request.title : ""
      color: Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      font.bold: true
      textFormat: Text.PlainText
    }

    Text {
      id: body
      width: parent.width
      text: panel.request ? panel.request.body : ""
      color: Util.alpha(Color.menu.text, 0.7)
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.caption
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
    }

    Row {
      anchors.right: parent.right
      spacing: Style.spacing.sm

      ConfirmButton {
        label: "Cancel"
        onClicked: panel.rejected()
      }

      ConfirmButton {
        label: panel.request ? panel.request.label : "Delete"
        danger: true
        autoFocus: true
        onClicked: panel.accepted()
      }
    }
  }

  /// A text button in the dialog's own row. IconButton is for glyphs.
  component ConfirmButton: Rectangle {
    id: button

    required property string label
    property bool danger: false
    property bool autoFocus: false
    signal clicked()

    width: implicitLabel.implicitWidth + Style.space(24)
    height: implicitLabel.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: area.containsMouse
      ? (button.danger ? Util.alpha(Color.urgent, 0.30) : Style.hoverFill)
      : "transparent"
    border.width: 1
    border.color: button.danger && area.containsMouse
      ? Color.urgent : Util.alpha(Color.menu.text, 0.25)

    Behavior on color {
      ColorAnimation { duration: Style.duration(120) }
    }

    Text {
      id: implicitLabel
      anchors.centerIn: parent
      text: button.label
      color: button.danger && area.containsMouse ? Color.urgent : Color.menu.text
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
      font.bold: button.autoFocus
      textFormat: Text.PlainText
    }

    MouseArea {
      id: area
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: button.clicked()
    }
  }
}
