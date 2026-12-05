pragma Singleton
import QtQuick

QtObject {
  id: root
  property int cornerRadius: 8
  property bool reduceMotion: true
  readonly property var easeOut: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0]
  readonly property int normalBorderWidth: 1

  function space(px) { return Math.max(1, Math.round(Number(px) || 0)) }
  function duration(ms) { return reduceMotion ? 0 : ms }
  function normalFillFor(fg, ac) { return Qt.rgba(fg.r, fg.g, fg.b, 0.05) }
  function hoverFillFor(fg, ac) { return Qt.rgba(fg.r, fg.g, fg.b, 0.10) }
  function selectedFillFor(fg, ac) { return Qt.rgba(ac.r, ac.g, ac.b, 0.18) }
  function pressedFillFor(fg, ac) { return Qt.rgba(fg.r, fg.g, fg.b, 0.22) }
  function selectedStateColor(fg, ac) { return ac }

  readonly property QtObject font: QtObject {
    readonly property string family: "monospace"
    readonly property int caption: 10
    readonly property int bodySmall: 11
    readonly property int body: 12
    readonly property int subtitle: 13
    readonly property int title: 14
    readonly property int heading: 16
    readonly property int icon: 14
    readonly property int iconLarge: 18
  }
}
