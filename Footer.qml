pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons

/// The line of key hints along the bottom. Deliberately plain text: it is the
/// documentation the user never has to go looking for.
Row {
  id: footer

  required property var surface

  spacing: Style.spacing.lg

  Repeater {
    model: [
      { key: "Enter", what: "go to space" },
      { key: "arrows", what: "move" },
      { key: "drag", what: "window to space" },
      { key: "m", what: "move space to group" },
      { key: "p", what: "apps that live here" },
      { key: "n", what: "new group" },
      { key: "r", what: "rename group" },
      { key: "x", what: "delete group" },
      { key: "del", what: "delete space" },
      { key: "/", what: "filter" },
      { key: "Esc", what: "close" }
    ]

    delegate: Row {
      required property var modelData
      spacing: Style.spacing.xs

      Text {
        text: modelData.key
        color: Color.menu.selectedText
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        textFormat: Text.PlainText
      }

      Text {
        text: modelData.what
        color: Util.alpha(Color.menu.text, 0.45)
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        textFormat: Text.PlainText
      }
    }
  }
}
