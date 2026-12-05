import QtQuick
import QtTest
import qs.Commons as Commons
import "../.." as Plugin

// Verifies the revamped Omarchy 4.6 QML components on Qt 6.12:
// - Commons.Color resolution (never shadowed by QtQuick.Color)
// - PlainText UI safety against markup-shaped strings
// - SegmentedBar selection and click interaction
// - RevealSection collapse/expand
// - AirQualityChart data binding and bounds
Item {
  id: root
  width: 400
  height: 400

  property string pickedSeg: ""
  property string pickedChip: ""

  Plugin.SegmentedBar {
    id: seg
    width: 300
    options: [
      { value: "off", label: "Off" },
      { value: "fan_only", label: "Fan" },
      { value: "heat", label: "<img src='https://example.invalid/x'>Heat" }
    ]
    value: "fan_only"
    onChanged: function(v) { root.pickedSeg = v }
  }

  Plugin.ChipsRow {
    id: chips
    y: 50
    width: 300
    label: "<b>Airflow</b>"
    options: [
      { value: "focus", label: "Focused" },
      { value: "diffuse", label: "<i>Diffused</i>" }
    ]
    value: "focus"
    onChanged: function(v) { root.pickedChip = v }
  }

  Plugin.LabelledRow {
    id: lrow
    y: 100
    width: 300
    label: "<a href='x'>Timer</a>"

    Rectangle { width: 40; height: 16; color: Commons.Color.accent }
  }

  Plugin.RevealSection {
    id: reveal
    y: 150
    width: 300
    expanded: true

    Rectangle { width: 300; height: 48; color: Commons.Color.foreground }
  }

  Plugin.AirQualityChart {
    id: chart
    y: 220
    width: 300
    historyHours: 24
    points: [
      { t: 1000, v: 2 },
      { t: 2000, v: 8 },
      { t: 3000, v: 4 }
    ]
    bounds: ({ min: 0, max: 10, tMin: 1000, tMax: 3000 })
  }

  TestCase {
    name: "RevampComponents"
    when: windowShown

    function collectTexts(item, out) {
      if (!item) return
      if (item.hasOwnProperty("textFormat")) out.push(item)
      let kids = item.children || []
      for (let i = 0; i < kids.length; i++) collectTexts(kids[i], out)
    }

    function test_commons_color_resolves_under_qt612() {
      compare(seg.foreground, Commons.Color.foreground)
      compare(chips.foreground, Commons.Color.foreground)
      compare(lrow.foreground, Commons.Color.foreground)
      compare(chart.accent, Commons.Color.accent)
      compare(chart.lineColor, Commons.Color.accent)
      chart.alarm = true
      compare(chart.lineColor, Commons.Color.urgent)
      chart.alarm = false
    }

    function test_all_text_elements_enforce_plain_text() {
      let all = []
      collectTexts(seg, all)
      collectTexts(chips, all)
      collectTexts(lrow, all)
      collectTexts(chart, all)
      verify(all.length >= 6)
      for (let i = 0; i < all.length; i++) {
        compare(all[i].textFormat, Text.PlainText)
      }
    }

    function test_segmented_bar_tracks_active_index_and_clicks() {
      compare(seg.activeIndex, 1)
      root.pickedSeg = ""
      mouseClick(seg, seg.width * 0.85, seg.height / 2)
      compare(root.pickedSeg, "heat")
    }

    function test_reveal_section_collapses_and_expands() {
      reveal.expanded = true
      verify(reveal.targetHeight >= 48)
      compare(reveal.opacity, 1)
      reveal.expanded = false
      compare(reveal.targetHeight, 0)
      compare(reveal.opacity, 0)
      reveal.expanded = true
    }

    function test_chart_exposes_hovered_point() {
      compare(chart.hoveredPoint, null)
      chart.hoveredIndex = 1
      verify(chart.hoveredPoint !== null)
      compare(chart.hoveredPoint.v, 8)
      chart.hoveredIndex = -1
      compare(chart.hoveredPoint, null)
    }
  }
}
