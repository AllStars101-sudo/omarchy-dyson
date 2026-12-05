import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Full-width segmented control with a gliding active indicator pill.
// Follows Omarchy's shared surface, border, motion, and RTL conventions.
BorderSurface {
  id: root

  property var options: []
  property string value: ""
  property bool hasCursor: false
  property color foreground: Commons.Color.foreground
  property color background: Commons.Color.background
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body
  property real segmentHeight: Style.space(30)

  signal changed(string value)
  signal hoveredIndex(int index)

  readonly property int count: options ? options.length : 0
  readonly property int activeIndex: {
    if (!options || !options.length) return -1
    for (let i = 0; i < options.length; i++) {
      let opt = options[i]
      let optVal = (opt && typeof opt === "object") ? String(opt.value) : String(opt)
      if (optVal === root.value) return i
    }
    return -1
  }
  readonly property real inset: Style.space(3)
  readonly property real innerWidth: Math.max(0, width - inset * 2)
  readonly property real cellWidth: count > 0 ? innerWidth / count : 0
  readonly property bool mirrored: segmentRow.LayoutMirroring.enabled

  readonly property real cardRadius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
  readonly property color cardFill: Util.alpha(root.foreground, 0.045)
  readonly property var cardBorder: Border.flat(Util.alpha(root.foreground, 0.16), Math.max(1, Style.normalBorderWidth))
  readonly property var activeBorder: Border.flat(Util.alpha(root.accent, 0.55), Math.max(1, Style.normalBorderWidth))

  implicitHeight: segmentHeight + inset * 2
  radius: cardRadius
  color: cardFill
  borderSpec: root.hasCursor
    ? Border.flat(Util.alpha(root.accent, 0.45), Math.max(1, Style.normalBorderWidth))
    : cardBorder

  // Gliding selection pill underneath the labels.
  BorderSurface {
    id: pill
    visible: root.activeIndex >= 0 && root.cellWidth > 0
    y: root.inset
    height: root.segmentHeight
    width: Math.max(0, root.cellWidth)
    x: root.inset + (root.mirrored
      ? (root.count - 1 - Math.max(0, root.activeIndex)) * root.cellWidth
      : Math.max(0, root.activeIndex) * root.cellWidth)
    radius: Math.max(0, root.cardRadius - Style.space(2))
    color: Util.alpha(root.accent, 0.17)
    borderSpec: root.activeBorder

    Behavior on x {
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on width {
      NumberAnimation {
        duration: Style.duration(180)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on color {
      ColorAnimation { duration: Style.duration(140) }
    }
  }

  Row {
    id: segmentRow
    x: root.inset
    y: root.inset
    width: root.innerWidth
    height: root.segmentHeight

    Repeater {
      model: root.options

      Item {
        id: seg
        required property var modelData
        required property int index

        readonly property string optValue: (modelData && typeof modelData === "object")
          ? String(modelData.value) : String(modelData)
        readonly property string optLabel: (modelData && typeof modelData === "object")
          ? String(modelData.label) : String(modelData)
        readonly property string optIcon: (modelData && typeof modelData === "object" && modelData.icon)
          ? String(modelData.icon) : ""
        readonly property bool isSelected: index === root.activeIndex
        readonly property color activeTextColor: root.accent

        width: root.cellWidth
        height: root.segmentHeight
        clip: true

        Rectangle {
          anchors.fill: parent
          radius: Math.max(0, root.cardRadius - Style.space(2))
          color: segMouse.pressed
            ? Util.alpha(root.accent, 0.20)
            : (segMouse.containsMouse && !seg.isSelected
              ? Util.alpha(root.foreground, 0.04)
              : "transparent")

          Behavior on color {
            ColorAnimation { duration: Style.duration(100) }
          }
        }

        Row {
          anchors.centerIn: parent
          spacing: Style.space(5)
          scale: segMouse.pressed ? 0.96 : 1.0

          Behavior on scale {
            NumberAnimation {
              duration: Style.duration(140)
              easing.type: Easing.Bezier
              easing.bezierCurve: Style.easeOut
            }
          }

          Text {
            id: segIcon
            visible: seg.optIcon !== ""
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            text: seg.optIcon
            color: seg.isSelected ? seg.activeTextColor : root.foreground
            opacity: seg.isSelected ? 1.0 : 0.72
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall

            Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
          }

          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, seg.width - Style.space(10) - (segIcon.visible ? segIcon.implicitWidth + Style.space(5) : 0)))
            text: seg.optLabel
            color: seg.isSelected ? seg.activeTextColor : root.foreground
            opacity: seg.isSelected ? 1.0 : 0.72
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            font.bold: seg.isSelected
            elide: Text.ElideRight

            Behavior on opacity { NumberAnimation { duration: Style.duration(140) } }
          }
        }

        MouseArea {
          id: segMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: root.hoveredIndex(seg.index)
          onClicked: root.changed(seg.optValue)
        }
      }
    }
  }
}
