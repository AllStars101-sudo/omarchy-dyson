import QtQuick

BorderSurface {
  id: root
  property string text: ""
  property string iconText: ""
  property bool bordered: false
  property bool selected: false
  property bool hasCursor: false
  property real horizontalPadding: 8
  property real verticalPadding: 4
  property real fontSize: 12
  property color foreground: "#cacccc"
  property color background: "transparent"
  property color accent: "#7aa2f7"
  property string fontFamily: "monospace"

  signal clicked()
  signal hovered(bool isHovered)

  implicitWidth: lbl.implicitWidth + horizontalPadding * 2
  implicitHeight: lbl.implicitHeight + verticalPadding * 2

  Text {
    id: lbl
    textFormat: Text.PlainText
    anchors.centerIn: parent
    text: root.text
    color: root.foreground
  }

  MouseArea {
    anchors.fill: parent
    onClicked: root.clicked()
  }
}
