pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

/// A small square button holding a nerd-font glyph. Used by the header and by
/// every row, so the whole plugin shares one hover and focus language.
Rectangle {
  id: control

  required property string glyph
  property string tip: ""
  property bool active: false
  property bool danger: false
  property bool enabled: true
  signal clicked

  readonly property color ink: Color.menu.text

  width: Style.space(24)
  height: Style.space(24)
  radius: Style.cornerRadius
  opacity: control.enabled ? 1 : 0.35
  color: control.active
    ? Style.selectedFill
    : (area.containsMouse
      ? (control.danger ? Util.alpha(Color.urgent, 0.30) : Style.hoverFill)
      : "transparent")
  border.width: 1
  border.color: control.active ? Color.accent : Util.alpha(control.ink, 0.18)

  Behavior on color {
    ColorAnimation { duration: Style.duration(120) }
  }

  Text {
    anchors.centerIn: parent
    text: control.glyph
    color: control.danger && area.containsMouse ? Color.urgent : control.ink
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.icon
    renderType: Text.NativeRendering
  }

  MouseArea {
    id: area
    anchors.fill: parent
    enabled: control.enabled
    hoverEnabled: true
    cursorShape: control.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (control.enabled) control.clicked()
  }
}
