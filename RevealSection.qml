import QtQuick
import qs.Commons

// Smoothly reveals or collapses its children without abrupt layout pops.
// Honors Style.reduceMotion via Style.duration().
Item {
  id: root

  property bool expanded: true
  default property alias content: inner.data

  readonly property real targetHeight: expanded ? inner.implicitHeight : 0

  clip: true
  visible: height > 0.5 || expanded
  implicitWidth: inner.implicitWidth
  implicitHeight: targetHeight
  opacity: expanded ? 1 : 0

  Behavior on implicitHeight {
    NumberAnimation {
      duration: Style.duration(root.expanded ? 200 : 140)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  Behavior on opacity {
    NumberAnimation {
      duration: Style.duration(root.expanded ? 180 : 110)
      easing.type: Easing.OutCubic
    }
  }

  Column {
    id: inner
    width: root.width
    enabled: root.expanded
    spacing: Style.space(7)
  }
}
