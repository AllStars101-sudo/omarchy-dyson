import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "View.js" as View

// Interactive smooth area chart for PM2.5 history.
// Features a smooth spline curve, vertical alpha gradient fill, subtle WHO
// 15 µg/m³ guideline reference line, live endpoint beacon, and pointer hover
// scrubbing with exact timestamped readouts.
BorderSurface {
  id: root

  property var points: []
  property var bounds: null
  property int historyHours: 24
  property bool alarm: false
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property string fontFamily: Style.font.family

  readonly property color lineColor: alarm ? Commons.Color.urgent : root.accent
  property int hoveredIndex: -1

  readonly property var hoveredPoint: (hoveredIndex >= 0 && points && hoveredIndex < points.length)
    ? points[hoveredIndex] : null
  // True maximum across the plotted samples (unlike bounds.max, which pads
  // flat series to minSpan so the curve does not amplify noise).
  readonly property real dataPeak: {
    if (!points || !points.length) return NaN
    let hi = points[0].v
    for (let i = 1; i < points.length; i++) {
      if (points[i].v > hi) hi = points[i].v
    }
    return hi
  }

  onPointsChanged: {
    hoveredIndex = -1
    if (Style.reduceMotion) {
      canvas.revealProgress = 1.0
    } else {
      revealAnim.restart()
    }
    canvas.requestPaint()
  }
  onBoundsChanged: canvas.requestPaint()
  onLineColorChanged: canvas.requestPaint()
  onForegroundChanged: canvas.requestPaint()
  onHoveredIndexChanged: canvas.requestPaint()

  implicitHeight: Style.space(84)
  radius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
  color: Util.alpha(root.foreground, 0.045)
  borderSpec: Border.flat(Util.alpha(root.foreground, 0.16), Math.max(1, Style.normalBorderWidth))

  NumberAnimation {
    id: revealAnim
    target: canvas
    property: "revealProgress"
    from: 0.0
    to: 1.0
    duration: Style.duration(260)
    easing.type: Easing.Bezier
    easing.bezierCurve: Style.easeOut
  }

  Canvas {
    id: canvas
    property real revealProgress: 1.0
    onRevealProgressChanged: requestPaint()
    onWidthChanged: if (width > 2 && height > 2) requestPaint()
    onHeightChanged: if (width > 2 && height > 2) requestPaint()
    onVisibleChanged: if (visible) requestPaint()
    onAvailableChanged: if (available) requestPaint()
    Component.onCompleted: requestPaint()
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: footerRow.top
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(10)
    anchors.topMargin: Style.space(10)
    anchors.bottomMargin: Style.space(4)

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var pts = root.points
      var b = root.bounds
      if (!b || !pts || pts.length < 2) return

      var w = width
      var h = height
      if (w <= 2 || h <= 2) return

      var padX = Math.max(5, Style.space(6))
      var padTop = Math.max(5, Style.space(6))
      var padBot = Math.max(4, Style.space(5))
      var plotW = Math.max(1, w - padX * 2)
      var plotH = Math.max(1, h - padTop - padBot)
      var tSpan = Math.max(1, b.tMax - b.tMin)
      var vSpan = Math.max(0.0001, b.max - b.min)

      function px(p) { return padX + (p.t - b.tMin) / tSpan * plotW }
      function py(p) { return padTop + plotH - (p.v - b.min) / vSpan * plotH }

      // Subtle WHO 24-hour guideline reference line at 15 µg/m³ when in range.
      if (15 >= b.min && 15 <= b.max) {
        let whoY = padTop + plotH - (15 - b.min) / vSpan * plotH
        ctx.save()
        ctx.beginPath()
        if (typeof ctx.setLineDash === "function") ctx.setLineDash([4, 4])
        ctx.moveTo(0, whoY)
        ctx.lineTo(w, whoY)
        ctx.strokeStyle = Qt.rgba(Commons.Color.warning.r, Commons.Color.warning.g, Commons.Color.warning.b, 0.45)
        ctx.lineWidth = 1
        ctx.stroke()
        ctx.restore()
      }

      // Clip horizontally for smooth reveal animation.
      ctx.save()
      ctx.beginPath()
      ctx.rect(0, 0, Math.max(1, w * canvas.revealProgress), h)
      ctx.clip()

      // Build smooth quadratic path through midpoints.
      function traceCurve() {
        ctx.moveTo(px(pts[0]), py(pts[0]))
        if (pts.length === 2) {
          ctx.lineTo(px(pts[1]), py(pts[1]))
          return
        }
        for (let i = 1; i < pts.length - 1; i++) {
          let cx = px(pts[i])
          let cy = py(pts[i])
          let nx = (cx + px(pts[i + 1])) / 2
          let ny = (cy + py(pts[i + 1])) / 2
          ctx.quadraticCurveTo(cx, cy, nx, ny)
        }
        let lastP = pts[pts.length - 1]
        ctx.lineTo(px(lastP), py(lastP))
      }

      // Soft vertical gradient fill under the curve.
      let grad = ctx.createLinearGradient(0, padTop, 0, h)
      grad.addColorStop(0.0, Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.28))
      grad.addColorStop(1.0, Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.01))

      ctx.beginPath()
      ctx.moveTo(px(pts[0]), h)
      ctx.lineTo(px(pts[0]), py(pts[0]))
      if (pts.length === 2) {
        ctx.lineTo(px(pts[1]), py(pts[1]))
      } else {
        for (let k = 1; k < pts.length - 1; k++) {
          let fx = px(pts[k])
          let fy = py(pts[k])
          let mx = (fx + px(pts[k + 1])) / 2
          let my = (fy + py(pts[k + 1])) / 2
          ctx.quadraticCurveTo(fx, fy, mx, my)
        }
        ctx.lineTo(px(pts[pts.length - 1]), py(pts[pts.length - 1]))
      }
      ctx.lineTo(px(pts[pts.length - 1]), h)
      ctx.closePath()
      ctx.fillStyle = grad
      ctx.fill()

      // Main stroke.
      ctx.beginPath()
      traceCurve()
      ctx.strokeStyle = root.lineColor
      ctx.lineWidth = Math.max(1.75, Style.space(2))
      ctx.lineJoin = "round"
      ctx.lineCap = "round"
      ctx.stroke()
      ctx.restore()

      // Latest reading glowing beacon (when not scrubbing).
      if (root.hoveredIndex < 0 && canvas.revealProgress > 0.92) {
        let endPt = pts[pts.length - 1]
        let ex = px(endPt)
        let ey = py(endPt)
        ctx.beginPath()
        ctx.arc(ex, ey, Math.max(5.5, Style.space(6)), 0, Math.PI * 2)
        ctx.fillStyle = Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.22)
        ctx.fill()

        ctx.beginPath()
        ctx.arc(ex, ey, Math.max(2.75, Style.space(3)), 0, Math.PI * 2)
        ctx.fillStyle = root.lineColor
        ctx.fill()
      }

      // Interactive hover scrub crosshair + point highlight.
      if (root.hoveredIndex >= 0 && root.hoveredIndex < pts.length) {
        let hp = pts[root.hoveredIndex]
        let hx = px(hp)
        let hy = py(hp)

        ctx.beginPath()
        ctx.moveTo(hx, padTop)
        ctx.lineTo(hx, h)
        ctx.strokeStyle = Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
        ctx.lineWidth = 1
        ctx.stroke()

        ctx.beginPath()
        ctx.arc(hx, hy, Math.max(5.5, Style.space(6)), 0, Math.PI * 2)
        ctx.fillStyle = Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.25)
        ctx.fill()

        ctx.beginPath()
        ctx.arc(hx, hy, Math.max(3, Style.space(3.5)), 0, Math.PI * 2)
        ctx.fillStyle = root.lineColor
        ctx.fill()
      }
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.CrossCursor

      function updateHover(mx) {
        let pts = root.points
        let b = root.bounds
        if (!pts || pts.length < 2 || !b || canvas.width <= 0) {
          root.hoveredIndex = -1
          return
        }
        let padX = Math.max(5, Style.space(6))
        let plotW = Math.max(1, canvas.width - padX * 2)
        let tSpan = Math.max(1, b.tMax - b.tMin)
        let targetT = b.tMin + Math.max(0, Math.min(1, (mx - padX) / plotW)) * tSpan
        let best = 0
        let bestDist = Math.abs(pts[0].t - targetT)
        for (let i = 1; i < pts.length; i++) {
          let d = Math.abs(pts[i].t - targetT)
          if (d < bestDist) { bestDist = d; best = i }
        }
        root.hoveredIndex = best
      }

      onEntered: updateHover(mouseX)
      onPositionChanged: function(mouse) { updateHover(mouse.x) }
      onExited: root.hoveredIndex = -1
    }
  }

  Item {
    id: footerRow
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.leftMargin: Style.space(10)
    anchors.rightMargin: Style.space(10)
    anchors.bottomMargin: Style.space(7)
    height: footerLeft.implicitHeight

    Text {
      id: footerLeft
      textFormat: Text.PlainText
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      text: root.hoveredPoint
        ? Math.round(root.hoveredPoint.v) + " µg/m³"
        : (isFinite(root.dataPeak) ? "peak " + Math.round(root.dataPeak) + " µg/m³" : "")
      color: root.hoveredPoint ? root.lineColor : root.foreground
      opacity: root.hoveredPoint ? 1.0 : 0.56
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: !!root.hoveredPoint
    }

    Text {
      textFormat: Text.PlainText
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      text: root.hoveredPoint
        ? View.relativeTimeLabel(Date.now() - root.hoveredPoint.t)
        : "last " + root.historyHours + "h"
      color: root.foreground
      opacity: root.hoveredPoint ? 0.8 : 0.56
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
