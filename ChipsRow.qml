import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Caption on the left, a wrapping row of pill chips on the right.
// Uses a Flow so models with many sweep or tilt presets wrap cleanly inside
// the panel width without overflowing.
Item {
  id: root

  property QtObject bar: null
  property string label: ""
  property var options: []
  property string value: ""
  property bool actionable: true
  property bool hasCursor: false
  property real gap: Style.space(8)
  property real chipPadding: Style.space(9)
  property real captionWidth: Style.space(66)

  readonly property color foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color background: root.bar ? root.bar.background : Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  signal changed(string value)
  signal rowHovered()

  implicitHeight: Math.max(caption.implicitHeight, chips.implicitHeight) + Style.space(2)

  CursorSurface {
    anchors.fill: parent
    hasCursor: root.hasCursor
    foreground: root.foreground
    accent: root.accent
  }

  Text {
    id: caption
    textFormat: Text.PlainText
    anchors.left: parent.left
    anchors.leftMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(root.captionWidth, implicitWidth)
    text: root.label
    color: root.foreground
    opacity: 0.68
    elide: Text.ElideRight
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.bold: true
  }

  Flow {
    id: chips
    anchors.left: caption.right
    anchors.leftMargin: root.gap
    anchors.right: parent.right
    anchors.rightMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    spacing: Style.space(4)

    Repeater {
      model: root.options

      Item {
        id: delegateRoot
        required property var modelData
        readonly property bool isSelected: root.value === String(delegateRoot.modelData.value || "")
        implicitWidth: chipSurface.implicitWidth
        implicitHeight: chipSurface.implicitHeight

        BorderSurface {
          id: chipSurface
          anchors.centerIn: parent
          implicitWidth: chipText.implicitWidth + root.chipPadding * 2
          implicitHeight: chipText.implicitHeight + Style.space(8)
          radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
          opacity: root.actionable ? 1 : 0.42
          color: chipMouse.pressed
            ? Util.alpha(root.accent, 0.22)
            : (delegateRoot.isSelected
              ? Util.alpha(root.accent, 0.17)
              : (chipMouse.containsMouse
                ? Util.alpha(root.foreground, 0.065)
                : Util.alpha(root.foreground, 0.045)))
          borderSpec: delegateRoot.isSelected
            ? Border.flat(Util.alpha(root.accent, 0.58), Math.max(1, Style.normalBorderWidth))
            : Border.flat(Util.alpha(root.foreground, 0.18), Math.max(1, Style.normalBorderWidth))
          scale: chipMouse.pressed ? 0.96 : 1.0

          Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          Behavior on scale {
            NumberAnimation {
              duration: Style.duration(140)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
          }

          Text {
            id: chipText
            textFormat: Text.PlainText
            anchors.centerIn: parent
            text: String(delegateRoot.modelData.label || "")
            color: delegateRoot.isSelected ? root.accent : root.foreground
            opacity: delegateRoot.isSelected ? 1.0 : 0.82
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: delegateRoot.isSelected
          }

          MouseArea {
            id: chipMouse
            anchors.fill: parent
            enabled: root.actionable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.rowHovered()
            onClicked: root.changed(String(delegateRoot.modelData.value || ""))
          }
        }
      }
    }
  }

  HoverHandler {
    onHoveredChanged: if (hovered) root.rowHovered()
  }
}
