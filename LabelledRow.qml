import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// One control on one line: caption on the left, arbitrary content on the right.
Item {
  id: root

  property QtObject bar: null
  property string label: ""
  property bool hasCursor: false
  property real gap: Style.space(8)
  property real captionWidth: Style.space(76)

  readonly property color foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  default property alias content: holder.data

  signal rowHovered()

  implicitHeight: Math.max(caption.implicitHeight, holder.implicitHeight) + Style.space(6)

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
    opacity: 0.72
    elide: Text.ElideRight
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.bold: true
  }

  Item {
    id: holder
    anchors.left: caption.right
    anchors.leftMargin: root.gap
    anchors.right: parent.right
    anchors.rightMargin: Style.space(6)
    anchors.verticalCenter: parent.verticalCenter
    implicitHeight: childrenRect.height
  }

  HoverHandler {
    onHoveredChanged: if (hovered) root.rowHovered()
  }
}
