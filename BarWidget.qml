pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Ui

/// Bar button that opens Omission Control.
///
/// Left click toggles the overlay. Right click is reserved for a settings
/// surface in a later version and currently just opens the overview.
BarWidget {
  id: widget

  moduleName: "gsrunion.omission-control"

  readonly property var host: widget.bar ? widget.bar.shell : null

  readonly property bool opened: widget.host !== null
    && widget.host.openPanelIds !== undefined
    && widget.host.openPanelIds[widget.moduleName] === true

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function toggle() {
    if (widget.host && typeof widget.host.toggle === "function")
      widget.host.toggle(widget.moduleName, "{}")
  }

  BarIconButton {
    id: button

    anchors.fill: parent
    bar: widget.bar
    text: "\u{f1fd}"
    active: widget.opened
    tooltipText: "Omission Control"

    onPressed: function (button) {
      widget.toggle()
    }
  }
}
