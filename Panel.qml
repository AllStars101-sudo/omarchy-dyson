import QtQuick
import qs.Ui
import qs.Ui as Ui
import qs.Commons
import qs.Commons as Commons
import "Dyson.js" as Dyson
import "View.js" as View

// Bar button plus precision dropdown panel for one Dyson air treatment device.
//
// Home Assistant owns the Dyson MQTT session (via the hass-dyson integration);
// this widget reads /api/states and posts to /api/services through the shared
// Service so it stays truthful alongside the MyDyson app, physical remotes,
// and Home Assistant automations.
Ui.Panel {
  id: root
  moduleName: "io.github.allstars101-sudo.dyson-air"
  ipcTarget: "dyson-air"
  manageIpc: false

  // Theme palette resolved safely against bar or Commons.Color (Qt 6.12 safe).
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color background: bar ? bar.background : Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color urgentColor: bar ? bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  // Soft inner surface rounding so cards and pills stay refined even when
  // Hyprland's window rounding is 0.
  readonly property real innerRadius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
  readonly property color subtleFill: Util.alpha(foreground, 0.045)
  readonly property var subtleBorder: Border.flat(Util.alpha(foreground, 0.16), Math.max(1, Style.normalBorderWidth))

  readonly property var hostService: bar && bar.shell ? bar.shell.serviceFor(root.moduleName) : null
  // Replacement bars may withhold serviceFor(); fall back to a local Service.
  readonly property var service: hostService || localService.item
  Loader {
    id: localService
    active: !!(root.bar && root.bar.shell) && !root.hostService
    sourceComponent: Component { Service {} }
  }

  // Named entityStates, not states: QQuickItem already defines `states`.
  readonly property var entityStates: service ? service.entityStates : []
  readonly property var config: service ? service.config : ({})

  readonly property string pinnedFan: String(setting("fanEntity", ""))
  property string overrideFan: ""   // in-panel switcher, this session only

  readonly property string barMetric: String(setting("barMetric", config.barMetric || "Fan speed"))
  readonly property int historyHours: Math.max(1, Number(setting("historyHours", config.historyHours || 24)))
  readonly property int staleSeconds: Math.max(60, Number(setting("staleSeconds", config.staleSeconds || 300)))
  readonly property bool autoReconnect: setting("autoReconnect", config.autoReconnect !== false)

  // --- resolved device ----------------------------------------------------

  readonly property var fans: entityStates.length ? Dyson.listFans(entityStates) : []
  readonly property string fanEntity: {
    if (overrideFan) return overrideFan
    if (pinnedFan) return pinnedFan
    return Dyson.resolveFan(entityStates, "")
  }
  readonly property var caps: fanEntity && entityStates.length
    ? Dyson.discover(entityStates, fanEntity) : ({})

  function stateOf(entityId) {
    if (!entityId) return null
    for (let i = 0; i < entityStates.length; i++)
      if (entityStates[i].entity_id === entityId) return entityStates[i]
    return null
  }

  function attrsOf(entityId) {
    var s = stateOf(entityId)
    return s ? (s.attributes || {}) : ({})
  }

  function numberOf(entityId, decimals) {
    var s = stateOf(entityId)
    if (!s) return ""
    var v = Number(s.state)
    if (!isFinite(v)) return ""
    return decimals ? v.toFixed(decimals) : String(Math.round(v))
  }

  function textOf(entityId) {
    var s = stateOf(entityId)
    if (!s || s.state === undefined || s.state === null) return ""
    var v = String(s.state)
    if (v === "unavailable" || v === "unknown") return ""
    return v
  }

  readonly property var fanAttrs: attrsOf(fanEntity)
  readonly property bool fanOn: (stateOf(fanEntity) || {}).state === "on"
  readonly property int maxSpeed: Dyson.stepsFor(fanAttrs)
  readonly property int speed: Dyson.speedFromPercentage(fanAttrs.percentage, fanAttrs)
  readonly property bool oscillating: !!fanAttrs.oscillating

  readonly property var angleOptions: attrsOf(caps.oscillationMode).options || []
  readonly property string angleMode: textOf(caps.oscillationMode)
  readonly property var tiltOptions: attrsOf(caps.tiltMode).options || []
  readonly property string tiltMode: textOf(caps.tiltMode)

  readonly property bool directionSupported: (Number(fanAttrs.supported_features) & 4) !== 0
  readonly property string fanDirection: String(fanAttrs.direction || "forward")

  readonly property var heatingModeOptions: attrsOf(caps.heatingMode).options || []
  readonly property string heatingModeValue: textOf(caps.heatingMode)
  readonly property var waterHardnessOptions: attrsOf(caps.waterHardness).options || []
  readonly property string waterHardnessValue: textOf(caps.waterHardness)

  readonly property var sleepTimerAttrs: attrsOf(caps.sleepTimer)
  readonly property int sleepTimerMinutes: {
    var v = Number((stateOf(caps.sleepTimer) || {}).state)
    return isFinite(v) ? Math.round(v) : 0
  }
  property int sleepTimerRequest: -1
  readonly property int sleepTimerShown: sleepTimerRequest >= 0 ? sleepTimerRequest : sleepTimerMinutes
  readonly property bool sleepTimerPending: sleepTimerRequest >= 0
    && sleepTimerRequest !== sleepTimerMinutes

  Timer {
    id: sleepTimerHold
    interval: 45000
    onTriggered: root.sleepTimerRequest = -1
  }

  readonly property bool monitoring: (stateOf(caps.monitorSwitch) || {}).state === "on"
  readonly property bool firmwareAuto: (stateOf(caps.firmwareAutoUpdate) || {}).state === "on"

  readonly property string rawName: fanAttrs.friendly_name || "Dyson"
  readonly property string serial: Dyson.serialFromName(rawName)

  readonly property bool autoSupported: !!caps.autoSwitch || Dyson.hasPreset(fanAttrs, "auto")
  readonly property bool autoMode: caps.autoSwitch
    ? (stateOf(caps.autoSwitch) || {}).state === "on"
    : Dyson.isAutoMode(fanAttrs)
  readonly property bool nightMode: fanAttrs.night_mode !== undefined
    ? !!fanAttrs.night_mode
    : (stateOf(caps.nightSwitch) || {}).state === "on"

  // Climate
  readonly property var climateAttrs: attrsOf(caps.climate)
  readonly property var hvacModes: climateAttrs.hvac_modes || []
  readonly property bool hasClimate: !!caps.climate && hvacModes.length > 0
  readonly property string hvacMode: (stateOf(caps.climate) || {}).state || "off"
  readonly property bool heating: hvacMode === "heat"
  readonly property var fanModes: climateAttrs.fan_modes || []
  readonly property string fanMode: climateAttrs.fan_mode || ""
  readonly property real targetTemp: View.isFiniteNumber(climateAttrs.temperature)
    ? Number(climateAttrs.temperature) : NaN
  readonly property real minTemp: Number(climateAttrs.min_temp || 1)
  readonly property real maxTemp: Number(climateAttrs.max_temp || 37)
  readonly property real currentTemp: {
    if (View.isFiniteNumber(climateAttrs.current_temperature)) {
      let c = Number(climateAttrs.current_temperature)
      if (c > -100) return c
    }
    let s = numberOf(caps.temperature, 1)
    return View.isFiniteNumber(s) ? Number(s) : NaN
  }

  // Humidifier
  readonly property var humAttrs: attrsOf(caps.humidifier)
  readonly property bool hasHumidifier: !!caps.humidifier
  readonly property bool humidifying: (stateOf(caps.humidifier) || {}).state === "on"
  readonly property real targetHumidity: View.isFiniteNumber(humAttrs.humidity)
    ? Number(humAttrs.humidity) : NaN
  readonly property real minHumidity: Number(humAttrs.min_humidity || 30)
  readonly property real maxHumidity: Number(humAttrs.max_humidity || 70)

  // Readings
  readonly property string pm25: numberOf(caps.pm25)
  readonly property string pm10: numberOf(caps.pm10)
  readonly property string voc: numberOf(caps.voc, 1)
  readonly property string no2: numberOf(caps.no2)
  readonly property string co2: numberOf(caps.co2)
  readonly property string hcho: numberOf(caps.hcho, 2)
  readonly property string aqi: numberOf(caps.aqi)
  readonly property string humidity: numberOf(caps.humidity)
  readonly property string hepaFilter: numberOf(caps.hepaFilter)
  readonly property string carbonFilter: numberOf(caps.carbonFilter)
  readonly property string hepaFilterType: textOf(caps.hepaFilterType)
  readonly property string carbonFilterType: textOf(caps.carbonFilterType)
  readonly property string aqiCategory: textOf(caps.aqiCategory)
  readonly property string dominantPollutant: textOf(caps.dominantPollutant)
  readonly property string outdoorAqi: numberOf(caps.outdoorAqi)
  readonly property string connectionStatus: textOf(caps.connectionStatus)
  readonly property string wifiSignal: numberOf(caps.wifiSignal)
  readonly property string scheduledEvents: textOf(caps.scheduledEvents)
  readonly property bool airAlarm: Dyson.airQualityAlarm(pm25)
  readonly property var airBadge: View.airQualityBadge(Dyson.pm25Band(pm25))
  readonly property bool filterDue: (stateOf(caps.filterReplacement) || {}).state === "on"

  property string modelName: ""
  property string modelFetchedFor: ""
  readonly property string title: modelName !== "" ? modelName : rawName

  // Two-step confirmation for filter life reset so a stray click never wipes it.
  property bool resetArmed: false
  Timer {
    id: resetArmTimer
    interval: 4000
    onTriggered: root.resetArmed = false
  }

  // --- liveness -----------------------------------------------------------

  property real staleMs: -1
  property real lastReconnectAt: 0
  readonly property bool stale: Dyson.isStale(staleMs, staleSeconds)

  function refreshLiveness() {
    if (!fanEntity || !entityStates.length) { staleMs = -1; return }
    staleMs = Dyson.stalenessMs(entityStates, fanEntity)
    var now = Date.now()
    if (!Dyson.shouldReconnect({
      enabled: autoReconnect, stale: stale, ready: !!service && service.ready,
      reconnectEntity: caps.reconnect || "", lastAttemptAt: lastReconnectAt, now: now
    })) return
    lastReconnectAt = now
    service.callService("button", "press", { entity_id: caps.reconnect })
  }

  function maybeFetchModel() {
    if (!fanEntity || !service || modelFetchedFor === fanEntity) return
    let reqFan = fanEntity
    modelFetchedFor = reqFan
    service.fetchModel(reqFan, function(name) {
      if (root.fanEntity !== reqFan) return
      root.modelName = name
    })
  }

  onEntityStatesChanged: {
    refreshLiveness()
    if (sleepTimerRequest >= 0 && sleepTimerMinutes === sleepTimerRequest) {
      sleepTimerRequest = -1
      sleepTimerHold.stop()
    }
    maybeFetchModel()
  }
  onFanEntityChanged: {
    modelName = ""
    modelFetchedFor = ""
    historyPoints = []
    historyBounds = null
    maybeFetchModel()
  }

  // --- history ------------------------------------------------------------

  property var historyPoints: []
  property var historyBounds: null

  function fetchHistory() {
    if (!service || !caps.pm25) return
    let reqEntity = caps.pm25
    service.fetchHistory(reqEntity, historyHours, function(points) {
      if (root.caps.pm25 !== reqEntity) return
      let list = points || []
      // On a fresh Home Assistant install or steady clean air, the recorder
      // returns a single point; extend it to "now" so a truthful flat baseline
      // still renders instead of leaving the chart blank.
      if (list.length === 1) {
        let now = Math.max(Date.now(), list[0].t + 60000)
        list = [list[0], { t: now, v: list[0].v }]
      }
      root.historyPoints = list
      root.historyBounds = Dyson.historyStats(list)
    })
  }

  onCapsChanged: {
    if (root.opened && caps.pm25 && root.historyPoints.length < 2) root.fetchHistory()
  }

  Timer {
    id: historyTimer
    interval: root.historyPoints.length < 2 ? 15000 : 300000
    running: root.opened && !!root.service
    repeat: true
    triggeredOnStart: true
    onTriggered: root.fetchHistory()
  }

  onOpenedChanged: {
    if (opened) {
      cursorActive = false
      resetArmed = false
    }
    if (!service) return
    service.openPanels = Math.max(0, service.openPanels + (opened ? 1 : -1))
  }
  Component.onDestruction: {
    if (service && opened) service.openPanels = Math.max(0, service.openPanels - 1)
  }

  // --- actions ------------------------------------------------------------

  readonly property bool actionable: !!service && service.ready && fanEntity !== ""

  function togglePower() {
    if (!actionable) return
    service.callService("fan", fanOn ? "turn_off" : "turn_on", { entity_id: fanEntity })
  }
  function setSpeed(value) {
    if (!actionable) return
    var next = Math.max(0, Math.min(maxSpeed, Math.round(value)))
    if (next === speed) return
    service.callService("fan", "set_percentage",
      { entity_id: fanEntity, percentage: Dyson.percentageFromSpeed(next, fanAttrs) })
  }
  function toggleOscillation() {
    if (!actionable) return
    service.callService("fan", "oscillate", { entity_id: fanEntity, oscillating: !oscillating })
  }
  function setFanMode(mode) {
    if (!actionable || !caps.climate || !mode || mode === fanMode) return
    service.callService("climate", "set_fan_mode", { entity_id: caps.climate, fan_mode: mode })
  }
  function setSelectOption(entityId, option) {
    if (!actionable || !entityId || !option) return
    if (textOf(entityId) === option) return
    service.callService("select", "select_option", { entity_id: entityId, option: option })
  }
  function setSwitch(entityId, on) {
    if (!actionable || !entityId) return
    service.callService("switch", on ? "turn_on" : "turn_off", { entity_id: entityId })
  }
  function setNumber(entityId, value, attrs) {
    if (!actionable || !entityId) return undefined
    var a = attrs || ({})
    var next = Dyson.snapToStep(value, a.step, a.min, a.max)
    service.callService("number", "set_value", { entity_id: entityId, value: next })
    return next
  }
  function setSleepTimer(value) {
    var next = setNumber(caps.sleepTimer, value, sleepTimerAttrs)
    if (next === undefined) return
    sleepTimerRequest = next
    sleepTimerHold.restart()
  }
  function setDirection(direction) {
    if (!actionable || !directionSupported) return
    service.callService("fan", "set_direction", { entity_id: fanEntity, direction: direction })
  }
  function resetFilter(kind) {
    if (!actionable) return
    service.resetFilter(fanEntity, kind)
  }
  function toggleNight() {
    if (!actionable || !caps.nightSwitch) return
    service.callService("switch", nightMode ? "turn_off" : "turn_on", { entity_id: caps.nightSwitch })
  }
  function toggleAuto() {
    if (!actionable || !autoSupported) return
    if (caps.autoSwitch)
      service.callService("switch", autoMode ? "turn_off" : "turn_on", { entity_id: caps.autoSwitch })
    else
      service.callService("fan", "set_preset_mode",
        { entity_id: fanEntity, preset_mode: autoMode ? "manual" : "auto" })
  }
  function setHvacMode(mode) {
    if (!actionable || !hasClimate || !mode || mode === hvacMode) return
    service.callService("climate", "set_hvac_mode", { entity_id: caps.climate, hvac_mode: mode })
  }
  function setTargetTemp(value) {
    if (!actionable || !hasClimate || !View.isFiniteNumber(value)) return
    let next = Math.max(minTemp, Math.min(maxTemp, Math.round(Number(value))))
    if (View.isFiniteNumber(targetTemp) && next === Math.round(targetTemp)) return
    service.callService("climate", "set_temperature", { entity_id: caps.climate, temperature: next })
  }
  function toggleHumidifier() {
    if (!actionable || !hasHumidifier) return
    service.callService("humidifier", humidifying ? "turn_off" : "turn_on",
      { entity_id: caps.humidifier })
  }
  function setTargetHumidity(value) {
    if (!actionable || !hasHumidifier || !View.isFiniteNumber(value)) return
    let next = Math.max(minHumidity, Math.min(maxHumidity, Math.round(Number(value))))
    if (View.isFiniteNumber(targetHumidity) && next === Math.round(targetHumidity)) return
    service.callService("humidifier", "set_humidity",
      { entity_id: caps.humidifier, humidity: next })
  }

  function openSettings(tab) {
    if (bar && bar.shell && typeof bar.shell.summon === "function")
      bar.shell.summon(root.moduleName, JSON.stringify({ tab: tab || "connection" }))
  }

  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function settings(): void { root.openSettings("connection") }
    function devices(): void { root.openSettings("devices") }
    function toggle(): void { root.toggle() }
    function power(): void { root.togglePower() }
  }

  // --- view model ---------------------------------------------------------

  readonly property var viewModel: ({
    hasService: !!service,
    configured: !!service && service.configured,
    everLoaded: !!service && service.everLoaded,
    lastError: service ? service.lastError : "",
    ready: !!service && service.ready,
    actionable: actionable,
    fanEntity: fanEntity, title: title, fans: fans, pinnedFan: pinnedFan,
    barMetric: barMetric, fanOn: fanOn, speed: speed, maxSpeed: maxSpeed,
    stale: stale, staleMs: staleMs, autoReconnect: autoReconnect,
    heating: heating, targetTemp: targetTemp, currentTemp: currentTemp,
    climateEntity: caps.climate || "", hvacModes: hvacModes,
    humidifierEntity: caps.humidifier || "", humidifying: humidifying,
    nightSwitch: caps.nightSwitch || "", autoSupported: autoSupported,
    oscillating: oscillating, angleOptions: angleOptions, tiltOptions: tiltOptions,
    fanModes: fanModes,
    sleepTimerEntity: caps.sleepTimer || "", monitorSwitch: caps.monitorSwitch || "",
    heatingModeOptions: heatingModeOptions, waterHardnessOptions: waterHardnessOptions,
    directionSupported: directionSupported,
    aqiCategory: aqiCategory, dominantPollutant: dominantPollutant, outdoorAqi: outdoorAqi,
    carbonFilter: carbonFilter, hepaFilterType: hepaFilterType,
    carbonFilterType: carbonFilterType, connectionStatus: connectionStatus,
    wifiSignal: wifiSignal, scheduledEvents: scheduledEvents, faults: caps.faults || [],
    filterDue: filterDue, historyPoints: historyPoints.length,
    pm25: pm25, pm10: pm10, voc: voc, no2: no2, co2: co2, hcho: hcho,
    aqi: aqi, humidity: humidity, hepaFilter: hepaFilter
  })
  readonly property var view: View.sections(viewModel)
  readonly property var banner: View.attentionBanner(viewModel)

  property int detailsChoice: -1
  readonly property int faultCount: View.activeFaultCount(viewModel)
  readonly property bool hasExtras: view.details || view.monitoring || view.waterHardness
    || !!caps.firmwareAutoUpdate || !!caps.hepaFilter
  readonly property bool detailsOpen: detailsChoice === -1
    ? view.detailsOpenByDefault : detailsChoice === 1

  readonly property string barLabel: View.barLabel(viewModel)
  readonly property string statusLine: View.statusLine(viewModel)

  // Enriched mode options with clean glyphs for the segmented mode bar.
  readonly property var modeBarOptions: {
    if (view.climate) {
      let opts = View.hvacOptions(hvacModes)
      let out = []
      for (let i = 0; i < opts.length; i++) {
        let v = opts[i].value
        let icon = v === "heat" ? "󰈸" : (v === "fan_only" ? "󰈐" : "󰐥")
        out.push({ value: v, label: opts[i].label, icon: icon })
      }
      return out
    }
    return [
      { value: "off", label: "Off", icon: "󰐥" },
      { value: "on", label: "On", icon: "󰈐" }
    ]
  }

  // Tone color for the turbine halo and live status dot.
  readonly property color stateAccent: {
    if (banner && banner.error) return urgentColor
    if (stale) return warningColor
    if (airAlarm) return urgentColor
    if (heating) return warningColor
    if (fanOn) return accent
    return foreground
  }

  // --- keyboard cursor navigation -----------------------------------------

  property bool cursorActive: false
  property string cursorRow: "mode"

  readonly property var cursorRows: {
    let rows = []
    if (!banner && (view.climate || view.powerToggle)) rows.push("mode")
    if (view.targetTemp) rows.push("targetTemp")
    if (view.speed) rows.push("speed")
    if (view.humidifier) rows.push("humidifier")
    if (view.humiditySlider) rows.push("humiditySlider")
    if (view.sleepTimer) rows.push("sleepTimer")
    if (hasExtras) rows.push("details")
    return rows
  }
  onCursorRowsChanged: if (cursorRows.length && cursorRows.indexOf(cursorRow) < 0) cursorRow = cursorRows[0]

  function moveCursor(dy) {
    if (!cursorRows.length) return
    let i = cursorRows.indexOf(cursorRow)
    if (i < 0) i = 0
    cursorRow = cursorRows[Math.max(0, Math.min(cursorRows.length - 1, i + dy))]
  }

  function adjustCursor(dx) {
    if (!cursorActive) {
      setSpeed(speed + dx)
      return
    }
    switch (cursorRow) {
    case "mode": {
      let opts = modeBarOptions
      if (!opts.length) return
      let curVal = view.climate ? hvacMode : (fanOn ? "on" : "off")
      let idx = 0
      for (let i = 0; i < opts.length; i++) if (opts[i].value === curVal) { idx = i; break }
      let nextIdx = Math.max(0, Math.min(opts.length - 1, idx + dx))
      let nextVal = opts[nextIdx].value
      if (view.climate) setHvacMode(nextVal)
      else if ((nextVal === "on") !== fanOn) togglePower()
      break
    }
    case "targetTemp": {
      let baseT = View.isFiniteNumber(targetTemp) ? targetTemp : minTemp
      setTargetTemp(baseT + dx)
      break
    }
    case "speed":
      setSpeed(speed + dx)
      break
    case "humidifier":
      if ((dx > 0) !== humidifying) toggleHumidifier()
      break
    case "humiditySlider": {
      let baseH = View.isFiniteNumber(targetHumidity) ? targetHumidity : minHumidity
      setTargetHumidity(baseH + dx * 5)
      break
    }
    case "sleepTimer": {
      let step = Number(sleepTimerAttrs.step || 15)
      setSleepTimer(Math.max(0, sleepTimerShown + dx * step))
      break
    }
    case "details":
      detailsChoice = dx > 0 ? 1 : 0
      break
    }
  }

  function activateCursor() {
    if (!cursorActive) {
      togglePower()
      return
    }
    switch (cursorRow) {
    case "mode": togglePower(); break
    case "humidifier": toggleHumidifier(); break
    case "details": detailsChoice = detailsOpen ? 0 : 1; break
    }
  }

  function badgeToneColor(tone) {
    if (tone === "urgent") return root.urgentColor
    if (tone === "warning") return root.warningColor
    if (tone === "accent") return root.accent
    return root.foreground
  }

  // --- bar button ---------------------------------------------------------

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: View.barActive(root.viewModel)
    activeColor: root.barMetric === "PM2.5" && root.airAlarm
      ? Commons.Color.urgent
      : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    dimmed: View.barDimmed(root.viewModel)
    tooltipText: root.statusLine
    onPressed: function(b) {
      if (b === Qt.MiddleButton) root.togglePower()
      else if (!root.service || !root.service.configured) root.openSettings("connection")
      else root.toggle()
    }
    onWheelMoved: function(delta) {
      if (!root.actionable) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      root.setSpeed(root.speed + wheel.steps)
    }
  }
  property int wheelAccumulator: 0

  // --- reusable inline components -----------------------------------------

  component ModeTile: BorderSurface {
    id: tile

    property string iconText: ""
    property string label: ""
    property string tooltipText: ""
    property bool active: false
    property bool actionable: true

    signal clicked()

    implicitHeight: Style.space(44)
    radius: root.innerRadius
    enabled: actionable
    opacity: actionable ? 1.0 : 0.42
    color: tileMouse.pressed
      ? Util.alpha(root.accent, 0.20)
      : (tile.active
        ? Util.alpha(root.accent, 0.16)
        : (tileMouse.containsMouse
          ? Util.alpha(root.foreground, 0.065)
          : root.subtleFill))
    borderSpec: tile.active
      ? Border.flat(Util.alpha(root.accent, 0.58), Math.max(1, Style.normalBorderWidth))
      : root.subtleBorder

    scale: tileMouse.pressed ? 0.96 : 1.0

    Behavior on color { ColorAnimation { duration: Style.duration(130) } }
    Behavior on scale {
      NumberAnimation {
        duration: Style.duration(150)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }

    Column {
      anchors.centerIn: parent
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.iconText
        color: tile.active ? root.accent : root.foreground
        opacity: tile.active ? 1.0 : 0.72
        font.family: root.fontFamily
        font.pixelSize: Style.font.icon

        Behavior on opacity { NumberAnimation { duration: Style.duration(130) } }
      }

      Text {
        textFormat: Text.PlainText
        anchors.horizontalCenter: parent.horizontalCenter
        text: tile.label
        color: tile.active ? root.accent : root.foreground
        opacity: tile.active ? 1.0 : 0.68
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: tile.active
        elide: Text.ElideRight

        Behavior on opacity { NumberAnimation { duration: Style.duration(130) } }
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tile.clicked()
    }

    PanelToolTip {
      visible: tile.tooltipText !== "" && tileMouse.containsMouse
      text: tile.tooltipText
      fontFamily: root.fontFamily
    }
  }

  component MetricTile: BorderSurface {
    id: metric

    property string label: ""
    property string valueText: ""
    property bool alarm: false
    property real progressFraction: -1
    property bool filterWarning: false

    readonly property color barTint: filterWarning
      ? root.urgentColor
      : (progressFraction >= 0 && progressFraction <= 0.2 ? root.warningColor : root.accent)

    implicitHeight: Math.max(Style.space(44), metricCol.implicitHeight + Style.space(12))
    radius: root.innerRadius
    color: metric.alarm
      ? Util.alpha(root.urgentColor, 0.14)
      : root.subtleFill
    borderSpec: metric.alarm
      ? Border.flat(Util.alpha(root.urgentColor, 0.55), Math.max(1, Style.normalBorderWidth))
      : root.subtleBorder

    Behavior on color { ColorAnimation { duration: Style.duration(160) } }

    Column {
      id: metricCol
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: Style.space(6)
      anchors.leftMargin: Style.space(9)
      anchors.rightMargin: Style.space(9)
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: metric.label.toUpperCase()
        color: metric.alarm ? root.urgentColor : root.foreground
        opacity: metric.alarm ? 0.9 : 0.56
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        font.bold: true
        font.letterSpacing: 0.7
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: metric.valueText
        color: metric.alarm ? root.urgentColor : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.subtitle
        font.bold: true
        elide: Text.ElideRight
      }
    }

    Rectangle {
      visible: metric.progressFraction >= 0
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.leftMargin: Style.space(9)
      anchors.rightMargin: Style.space(9)
      anchors.bottomMargin: Style.space(5)
      height: Style.space(3)
      radius: height / 2
      color: Util.alpha(root.foreground, 0.12)

      Rectangle {
        width: parent.width * Math.max(0, Math.min(1, metric.progressFraction))
        height: parent.height
        radius: parent.radius
        color: metric.barTint

        Behavior on width {
          NumberAnimation {
            duration: Style.duration(220)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }
        }
      }
    }
  }

  // --- dropdown panel -----------------------------------------------------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(368))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: panelColumn.implicitHeight
      onMoveRequested: function(dx, dy) {
        if (dy !== 0) {
          if (!root.cursorActive) { root.cursorActive = true; return }
          root.moveCursor(dy)
        } else if (dx !== 0) {
          root.adjustCursor(dx)
        }
      }
      onActivateRequested: root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        var k = String(t || "").toLowerCase()
        if (k === "p") root.togglePower()
        else if (k === "o") root.toggleOscillation()
        else if (k === "n") root.toggleNight()
        else if (k === "a") root.toggleAuto()
        else if (k === "e" && root.hasExtras) root.detailsChoice = root.detailsOpen ? 0 : 1
        else if (k === "r" && root.service) root.service.refresh()
        else if (k === "s") { root.close(); root.openSettings("connection") }
      }

      // Non-scrollable whenever the panel fits on screen (no scrollbar chrome,
      // no clipping), while remaining silently reachable if a short display or
      // expanded diagnostics ever exceed the screen height.
      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: panelColumn.implicitHeight
        clip: contentHeight > height
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick

        Column {
          id: panelColumn
          width: panelFlick.width
          spacing: Style.space(9)

          // ---------- Bespoke Dyson Turbine Hero ----------
          Item {
            id: heroRow
            width: parent.width
            implicitHeight: Math.max(turbineEmblem.implicitHeight, heroMetaCol.implicitHeight)

            // Interactive turbine emblem with contained breathing airflow halo.
            Item {
              id: turbineEmblem
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              implicitWidth: Style.space(42)
              implicitHeight: Style.space(42)
              width: implicitWidth
              height: implicitHeight
              scale: turbineMouse.pressed ? 0.93 : 1.0

              Behavior on scale {
                NumberAnimation {
                  duration: Style.duration(150)
                  easing.type: Easing.Bezier
                  easing.bezierCurve: Style.easeOut
                }
              }

              // Breathing outer airflow halo strictly contained inside 42px bounds
              // (34 * 1.16 = 39.4px < 42px) so it never clips against panel edges.
              Rectangle {
                id: haloRing
                property real pulseFactor: 1.0
                anchors.centerIn: parent
                width: Style.space(34)
                height: Style.space(34)
                radius: width / 2
                color: "transparent"
                border.width: Math.max(1, Style.space(1))
                border.color: root.stateAccent
                opacity: (root.fanOn && !root.stale ? 0.40 : 0.0) * pulseFactor
                scale: 1.0

                Behavior on opacity { NumberAnimation { duration: Style.duration(200) } }

                SequentialAnimation {
                  running: root.opened && root.fanOn && !root.stale && !Style.reduceMotion
                  loops: Animation.Infinite
                  onRunningChanged: {
                    if (!running) {
                      haloRing.scale = 1.0
                      haloRing.pulseFactor = 1.0
                    }
                  }
                  ParallelAnimation {
                    NumberAnimation { target: haloRing; property: "scale"; from: 1.0; to: 1.16; duration: 1500; easing.type: Easing.OutCubic }
                    NumberAnimation { target: haloRing; property: "pulseFactor"; from: 1.0; to: 0.16; duration: 1500; easing.type: Easing.OutCubic }
                  }
                  ParallelAnimation {
                    NumberAnimation { target: haloRing; property: "scale"; from: 1.16; to: 1.0; duration: 1500; easing.type: Easing.OutCubic }
                    NumberAnimation { target: haloRing; property: "pulseFactor"; from: 0.16; to: 1.0; duration: 1500; easing.type: Easing.OutCubic }
                  }
                }
              }

              // Inner turbine disc surface.
              BorderSurface {
                anchors.centerIn: parent
                width: Style.space(32)
                height: Style.space(32)
                radius: width / 2
                color: root.fanOn && !root.stale
                  ? Util.alpha(root.stateAccent, 0.16)
                  : Style.normalFillFor(root.foreground, root.accent)
                borderSpec: root.fanOn && !root.stale
                  ? Border.flat(Util.alpha(root.stateAccent, 0.55), Math.max(1, Style.normalBorderWidth))
                  : Border.controlSpec("normal", root.foreground, root.accent)

                Behavior on color { ColorAnimation { duration: Style.duration(180) } }

                Text {
                  id: heroBladeIcon
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: "󰈐"
                  color: root.fanOn && !root.stale ? root.stateAccent : root.foreground
                  opacity: root.fanOn && !root.stale ? 1.0 : 0.52
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.iconLarge + Style.space(2)

                  Behavior on opacity { NumberAnimation { duration: Style.duration(180) } }
                  Behavior on color { ColorAnimation { duration: Style.duration(180) } }

                  readonly property int spinDuration: View.spinDurationMs(root.speed, root.maxSpeed)
                  onSpinDurationChanged: {
                    if (bladeSpin.running) bladeSpin.restart()
                  }

                  RotationAnimation on rotation {
                    id: bladeSpin
                    running: root.opened && root.fanOn && !root.stale && !Style.reduceMotion
                    from: heroBladeIcon.rotation
                    to: heroBladeIcon.rotation + 360
                    duration: heroBladeIcon.spinDuration
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) heroBladeIcon.rotation = 0
                  }
                }
              }

              MouseArea {
                id: turbineMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.actionable ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (root.actionable) root.togglePower()
              }

              PanelToolTip {
                visible: root.actionable && turbineMouse.containsMouse
                text: root.fanOn ? "Click to turn off (p)" : "Click to turn on (p)"
                fontFamily: root.fontFamily
              }
            }

            Column {
              id: heroMetaCol
              anchors.left: turbineEmblem.right
              anchors.leftMargin: Style.space(11)
              anchors.right: heroTrailing.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(3)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.title
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }

              Row {
                width: parent.width
                spacing: Style.space(6)

                Rectangle {
                  id: liveDot
                  anchors.verticalCenter: parent.verticalCenter
                  width: Style.space(6)
                  height: Style.space(6)
                  radius: width / 2
                  color: root.stateAccent
                  opacity: root.fanOn || root.stale || (root.banner && root.banner.error) ? 0.95 : 0.4

                  Behavior on color { ColorAnimation { duration: Style.duration(180) } }
                }

                Text {
                  textFormat: Text.PlainText
                  width: Math.max(0, parent.width - liveDot.width - Style.space(6))
                  anchors.verticalCenter: parent.verticalCenter
                  text: View.heroSubtitle(root.viewModel)
                  color: root.foreground
                  opacity: 0.68
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                }
              }
            }

            Row {
              id: heroTrailing
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              BorderSurface {
                visible: View.isFiniteNumber(root.currentTemp)
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: tempBadgeText.implicitWidth + Style.space(12)
                implicitHeight: tempBadgeText.implicitHeight + Style.space(6)
                radius: root.innerRadius
                color: root.heating
                  ? Util.alpha(root.warningColor, 0.16)
                  : root.subtleFill
                borderSpec: root.heating
                  ? Border.flat(Util.alpha(root.warningColor, 0.5), Math.max(1, Style.normalBorderWidth))
                  : root.subtleBorder

                Text {
                  id: tempBadgeText
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: View.isFiniteNumber(root.currentTemp)
                    ? Number(root.currentTemp).toFixed(1) + "°C" : ""
                  color: root.heating ? root.warningColor : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                }
              }

              PanelActionButton {
                id: settingsButton
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰒓"
                foreground: root.foreground
                fontFamily: root.fontFamily
                tooltipText: "Settings (s)"
                onClicked: { root.close(); root.openSettings("connection") }
              }
            }
          }

          // ---------- Attention / Setup Banner ----------
          BorderSurface {
            visible: !!root.banner
            width: parent.width
            implicitHeight: bannerCol.implicitHeight + Style.space(20)
            radius: Style.cornerRadius
            color: root.banner && root.banner.error
              ? Util.alpha(root.urgentColor, 0.14)
              : Style.normalFillFor(root.foreground, root.accent)
            borderSpec: root.banner && root.banner.error
              ? Border.flat(Util.alpha(root.urgentColor, 0.55), Math.max(1, Style.normalBorderWidth))
              : Border.controlSpec("normal", root.foreground, root.accent)

            Column {
              id: bannerCol
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.margins: Style.space(12)
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.banner ? root.banner.title : ""
                color: root.banner && root.banner.error ? root.urgentColor : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.banner ? root.banner.body : ""
                color: root.foreground
                opacity: 0.72
                wrapMode: Text.WordWrap
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Row {
                spacing: Style.space(6)

                Button {
                  text: root.banner ? root.banner.action : "Open setup"
                  bordered: true
                  selected: true
                  foreground: root.foreground
                  background: root.background
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  onClicked: {
                    var targetTab = root.banner ? root.banner.tab : "connection"
                    root.close()
                    root.openSettings(targetTab)
                  }
                }

                Button {
                  visible: !!(root.banner && root.banner.error && root.service && root.service.configured)
                  text: "Retry"
                  bordered: true
                  foreground: root.foreground
                  background: root.background
                  accent: root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  onClicked: if (root.service) root.service.refresh()
                }
              }
            }
          }

          // ---------- Device Switcher ----------
          SegmentedBar {
            width: parent.width
            visible: root.view.deviceSwitcher
            foreground: root.foreground
            background: root.background
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.bodySmall
            segmentHeight: Style.space(26)
            options: View.deviceOptions(root.fans, false)
            value: root.fanEntity
            onChanged: function(v) { root.overrideFan = v }
          }

          PanelSeparator {
            width: parent.width
            visible: !root.banner
            foreground: root.foreground
          }

          // ---------- Mode / Power Segmented Bar ----------
          SegmentedBar {
            id: modeBar
            width: parent.width
            visible: !root.banner && (root.view.climate || root.view.powerToggle)
            enabled: root.actionable
            opacity: root.actionable ? 1.0 : 0.42
            hasCursor: root.cursorActive && root.cursorRow === "mode"
            foreground: root.foreground
            background: root.background
            accent: root.heating ? root.warningColor : root.accent
            fontFamily: root.fontFamily
            segmentHeight: Style.space(26)
            options: root.modeBarOptions
            value: root.view.climate ? root.hvacMode : (root.fanOn ? "on" : "off")
            onChanged: function(v) {
              root.cursorActive = false
              if (root.view.climate) root.setHvacMode(v)
              else if ((v === "on") !== root.fanOn) root.togglePower()
            }
          }

          // ---------- Target Temperature (smoothly revealed while heating) ----------
          RevealSection {
            width: parent.width
            expanded: root.view.targetTemp

            BorderSurface {
              width: parent.width
              implicitHeight: tempCardCol.implicitHeight + Style.space(10)
              radius: root.innerRadius
              color: root.cursorActive && root.cursorRow === "targetTemp"
                ? Util.alpha(root.foreground, 0.08) : root.subtleFill
              borderSpec: root.cursorActive && root.cursorRow === "targetTemp"
                ? Border.flat(Util.alpha(root.warningColor, 0.5), Math.max(1, Style.normalBorderWidth))
                : root.subtleBorder

              Column {
                id: tempCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(4)

                Item {
                  width: parent.width
                  implicitHeight: Math.max(tempLabel.implicitHeight, tempValueRow.implicitHeight)

                  Text {
                    id: tempLabel
                    textFormat: Text.PlainText
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Target temperature"
                    color: root.foreground
                    opacity: 0.72
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Row {
                    id: tempValueRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      readonly property string deltaText: View.tempDeltaLabel(root.currentTemp, tempSlider.liveValue)
                      visible: deltaText !== ""
                      text: deltaText
                      color: root.foreground
                      opacity: 0.52
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }

                    Text {
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      text: View.isFiniteNumber(tempSlider.liveValue)
                        ? Math.round(tempSlider.liveValue) + "°C" : "—"
                      color: root.warningColor
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.subtitle
                      font.bold: true
                    }
                  }
                }

                PanelSlider {
                  id: tempSlider
                  width: parent.width
                  bar: root.bar
                  enabled: root.actionable && View.isFiniteNumber(root.targetTemp)
                  fillColor: root.warningColor
                  knobColor: root.warningColor
                  minimum: root.minTemp
                  maximum: root.maxTemp
                  step: 1
                  integer: true
                  value: View.isFiniteNumber(root.targetTemp) ? root.targetTemp : root.minTemp
                  onMoved: function(v) { root.cursorActive = false; root.setTargetTemp(v) }
                }
              }
            }
          }

          // ---------- Running Airflow Controls (smoothly revealed when On) ----------
          RevealSection {
            width: parent.width
            expanded: root.view.speed

            // Precision Speed Dial Card
            BorderSurface {
              width: parent.width
              implicitHeight: speedCardCol.implicitHeight + Style.space(10)
              radius: root.innerRadius
              color: root.cursorActive && root.cursorRow === "speed"
                ? Util.alpha(root.foreground, 0.08) : root.subtleFill
              borderSpec: root.cursorActive && root.cursorRow === "speed"
                ? Border.flat(Util.alpha(root.accent, 0.5), Math.max(1, Style.normalBorderWidth))
                : root.subtleBorder

              Column {
                id: speedCardCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(2)

                Item {
                  width: parent.width
                  implicitHeight: Math.max(speedLabel.implicitHeight, speedValuePill.implicitHeight)

                  Text {
                    id: speedLabel
                    textFormat: Text.PlainText
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Speed"
                    color: root.foreground
                    opacity: 0.72
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }

                  Row {
                    id: speedValuePill
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.space(6)

                    Text {
                      visible: root.autoMode
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      text: "AUTO"
                      color: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      font.bold: true
                      font.letterSpacing: 0.8
                    }

                    Text {
                      textFormat: Text.PlainText
                      anchors.verticalCenter: parent.verticalCenter
                      text: Math.round(speedSlider.liveValue) + " / " + root.maxSpeed
                      color: root.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.subtitle
                      font.bold: true
                    }
                  }
                }

                PanelSlider {
                  id: speedSlider
                  width: parent.width
                  bar: root.bar
                  enabled: root.actionable
                  opacity: root.actionable ? 1 : 0.42
                  fillColor: root.heating ? root.warningColor : root.accent
                  knobColor: root.heating ? root.warningColor : root.accent
                  minimum: 0
                  maximum: root.maxSpeed
                  step: 1
                  integer: true
                  tickCount: root.maxSpeed + 1
                  value: root.speed
                  onMoved: function(v) { root.cursorActive = false; root.setSpeed(v) }
                }
              }
            }

            // Equal-width Mode Tile Dock
            Row {
              id: modeDock
              width: parent.width
              visible: root.view.modes
              spacing: Style.space(6)

              readonly property int tileCount: 1
                + (root.view.nightMode ? 1 : 0)
                + (root.view.autoMode ? 1 : 0)
                + (root.view.direction ? 1 : 0)
              readonly property real tileWidth: (width - spacing * Math.max(0, tileCount - 1)) / Math.max(1, tileCount)

              ModeTile {
                width: modeDock.tileWidth
                iconText: "\u{f0e73}"
                label: "Oscillate"
                tooltipText: root.oscillating ? "Oscillation on (o)" : "Oscillation off (o)"
                active: root.oscillating
                actionable: root.actionable
                onClicked: root.toggleOscillation()
              }

              ModeTile {
                width: modeDock.tileWidth
                visible: root.view.nightMode
                iconText: "\u{f0594}"
                label: "Night"
                tooltipText: "Night mode — quiet running, display dimmed (n)"
                active: root.nightMode
                actionable: root.actionable
                onClicked: root.toggleNight()
              }

              ModeTile {
                width: modeDock.tileWidth
                visible: root.view.autoMode
                iconText: "\u{f00e1}"
                label: "Auto"
                tooltipText: "Auto mode — follow air quality (a)"
                active: root.autoMode
                actionable: root.actionable
                onClicked: root.toggleAuto()
              }

              ModeTile {
                width: modeDock.tileWidth
                visible: root.view.direction
                iconText: "\u{f04e1}"
                label: root.fanDirection === "reverse" ? "Back" : "Front"
                tooltipText: root.fanDirection === "reverse"
                  ? "Airflow out the back" : "Airflow out the front"
                active: root.fanDirection === "reverse"
                actionable: root.actionable
                onClicked: root.setDirection(root.fanDirection === "reverse" ? "forward" : "reverse")
              }
            }

            // Secondary Airflow & Geometry Controls
            ChipsRow {
              width: parent.width
              visible: root.view.airflow
              bar: root.bar
              actionable: root.actionable
              label: "Airflow"
              options: View.airflowOptions(root.fanModes)
              value: root.fanMode
              onChanged: function(v) { root.setFanMode(v) }
            }

            ChipsRow {
              width: parent.width
              visible: root.view.oscillationAngle
              bar: root.bar
              actionable: root.actionable
              label: "Sweep"
              options: View.selectOptions(root.angleOptions)
              value: root.angleMode
              onChanged: function(v) { root.setSelectOption(root.caps.oscillationMode, v) }
            }

            ChipsRow {
              width: parent.width
              visible: root.view.tilt
              bar: root.bar
              actionable: root.actionable
              label: "Tilt"
              options: View.selectOptions(root.tiltOptions)
              value: root.tiltMode
              onChanged: function(v) { root.setSelectOption(root.caps.tiltMode, v) }
            }

            ChipsRow {
              width: parent.width
              visible: root.view.heatingMode
              bar: root.bar
              actionable: root.actionable
              label: "Heat"
              options: View.selectOptions(root.heatingModeOptions)
              value: root.heatingModeValue
              onChanged: function(v) { root.setSelectOption(root.caps.heatingMode, v) }
            }

            // Compact Single-Line Sleep Timer Row
            CursorSurface {
              width: parent.width
              visible: root.view.sleepTimer
              implicitHeight: Math.max(sleepCaption.implicitHeight, sleepSlider.implicitHeight) + Style.space(4)
              hasCursor: root.cursorActive && root.cursorRow === "sleepTimer"
              foreground: root.foreground
              accent: root.accent

              Text {
                id: sleepCaption
                textFormat: Text.PlainText
                anchors.left: parent.left
                anchors.leftMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(66)
                elide: Text.ElideRight
                text: "\u{f04b2}  Sleep"
                color: root.foreground
                opacity: 0.72
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }

              PanelSlider {
                id: sleepSlider
                anchors.left: sleepCaption.right
                anchors.leftMargin: Style.space(6)
                anchors.right: sleepReadout.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                bar: root.bar
                enabled: root.actionable
                fillColor: root.accent
                knobColor: root.accent
                minimum: 0
                maximum: Number(root.sleepTimerAttrs.max || 540)
                step: Number(root.sleepTimerAttrs.step || 15)
                integer: true
                value: root.sleepTimerShown
                onReleased: function(v) { root.cursorActive = false; root.setSleepTimer(v) }
              }

              Text {
                id: sleepReadout
                textFormat: Text.PlainText
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                text: View.sleepTimerLabel(
                  sleepSlider.dragging ? sleepSlider.liveValue : root.sleepTimerShown,
                  !sleepSlider.dragging && root.sleepTimerPending
                )
                color: (sleepSlider.dragging ? sleepSlider.liveValue : root.sleepTimerShown) > 0
                  ? root.accent : root.foreground
                opacity: (sleepSlider.dragging ? sleepSlider.liveValue : root.sleepTimerShown) > 0 ? 1.0 : 0.56
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          // ---------- Humidifier ----------
          Column {
            width: parent.width
            visible: root.view.humidifier
            spacing: Style.space(6)

            PanelSectionHeader {
              width: parent.width
              text: "Humidifier"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Toggle {
              width: parent.width
              label: "Humidify"
              description: {
                let targetText = View.isFiniteNumber(root.targetHumidity)
                  ? "target " + Math.round(root.targetHumidity) + "%" : ""
                if (root.humidity !== "" && targetText !== "")
                  return "Room is at " + root.humidity + "% · " + targetText
                if (root.humidity !== "") return "Room is at " + root.humidity + "%"
                return targetText !== "" ? "Target " + Math.round(root.targetHumidity) + "%" : "Add moisture to the air"
              }
              checked: root.humidifying
              enabled: root.actionable
              hasCursor: root.cursorActive && root.cursorRow === "humidifier"
              foreground: root.foreground
              fontFamily: root.fontFamily
              onClicked: { root.cursorActive = false; root.toggleHumidifier() }
            }

            RevealSection {
              width: parent.width
              expanded: root.view.humiditySlider

              CursorSurface {
                width: parent.width
                implicitHeight: humSlider.implicitHeight + Style.space(8)
                hasCursor: root.cursorActive && root.cursorRow === "humiditySlider"
                foreground: root.foreground
                accent: root.accent

                PanelSlider {
                  id: humSlider
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(6)
                  anchors.verticalCenter: parent.verticalCenter
                  bar: root.bar
                  enabled: root.actionable && View.isFiniteNumber(root.targetHumidity)
                  fillColor: root.accent
                  knobColor: root.accent
                  minimum: root.minHumidity
                  maximum: root.maxHumidity
                  step: 1
                  integer: true
                  value: View.isFiniteNumber(root.targetHumidity) ? root.targetHumidity : root.minHumidity
                  onMoved: function(v) { root.cursorActive = false; root.setTargetHumidity(v) }
                }
              }
            }
          }

          // ---------- Air Quality Telemetry ----------
          Column {
            width: parent.width
            visible: root.view.airQuality
            spacing: Style.space(6)

            PanelSeparator {
              width: parent.width
              foreground: root.foreground
            }

            Item {
              width: parent.width
              implicitHeight: Math.max(aqHeader.implicitHeight, aqPill.implicitHeight)

              PanelSectionHeader {
                id: aqHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Air quality"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              BorderSurface {
                id: aqPill
                visible: !!root.airBadge
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                readonly property color pillTone: root.airBadge ? root.badgeToneColor(root.airBadge.tone) : root.foreground
                implicitWidth: aqPillText.implicitWidth + Style.space(12)
                implicitHeight: aqPillText.implicitHeight + Style.space(4)
                radius: root.innerRadius
                color: Util.alpha(pillTone, 0.14)
                borderSpec: Border.flat(Util.alpha(pillTone, 0.45), Math.max(1, Style.normalBorderWidth))

                Text {
                  id: aqPillText
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: root.airBadge ? root.airBadge.label.toUpperCase() : ""
                  color: aqPill.pillTone
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  font.letterSpacing: 0.8
                }
              }
            }

            AirQualityChart {
              width: parent.width
              visible: root.view.graph
              points: root.historyPoints
              bounds: root.historyBounds
              historyHours: root.historyHours
              alarm: root.airAlarm
              foreground: root.foreground
              accent: root.accent
              fontFamily: root.fontFamily
            }

            Flow {
              id: readingsGrid
              width: parent.width
              spacing: Style.space(6)

              readonly property var entries: View.readings(root.viewModel)

              Repeater {
                model: readingsGrid.entries

                Item {
                  id: tileDelegate
                  required property var modelData
                  required property int index
                  readonly property bool spanFull: index === readingsGrid.entries.length - 1
                    && (readingsGrid.entries.length % 2 === 1)
                  width: spanFull
                    ? Math.max(0, readingsGrid.width)
                    : Math.max(0, Math.floor((readingsGrid.width - readingsGrid.spacing) / 2))
                  implicitHeight: metricCard.implicitHeight

                  MetricTile {
                    id: metricCard
                    anchors.left: parent.left
                    anchors.right: parent.right
                    label: String(tileDelegate.modelData.label || "")
                    valueText: View.readingText(tileDelegate.modelData)
                    alarm: View.readingColorKey(tileDelegate.modelData, root.airAlarm) === "urgent"
                    progressFraction: tileDelegate.modelData.label === "Filter"
                      ? View.filterFraction(tileDelegate.modelData.value) : -1
                    filterWarning: tileDelegate.modelData.label === "Filter" && root.filterDue
                  }
                }
              }
            }

            BorderSurface {
              width: parent.width
              visible: root.view.filterWarning
              implicitHeight: filterWarnText.implicitHeight + Style.space(12)
              radius: Style.cornerRadius
              color: Util.alpha(root.urgentColor, 0.14)
              borderSpec: Border.flat(Util.alpha(root.urgentColor, 0.55), Math.max(1, Style.normalBorderWidth))

              Text {
                id: filterWarnText
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                text: "󰀪  Filter replacement recommended"
                color: root.urgentColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          // ---------- Extras & Diagnostics Accordion ----------
          Column {
            width: parent.width
            visible: root.hasExtras
            spacing: Style.space(6)

            CursorSurface {
              width: parent.width
              implicitHeight: Style.space(26)
              hasCursor: root.cursorActive && root.cursorRow === "details"
              foreground: root.foreground
              accent: root.accent

              Row {
                anchors.left: parent.left
                anchors.leftMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)

                Text {
                  textFormat: Text.PlainText
                  anchors.verticalCenter: parent.verticalCenter
                  text: "▸"
                  color: root.foreground
                  opacity: 0.72
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  rotation: root.detailsOpen ? 90 : 0
                  transformOrigin: Item.Center

                  Behavior on rotation {
                    NumberAnimation {
                      duration: Style.duration(160)
                      easing.type: Easing.Bezier
                      easing.bezierCurve: Style.easeOut
                    }
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  anchors.verticalCenter: parent.verticalCenter
                  text: "Extras & diagnostics"
                  color: root.foreground
                  opacity: 0.76
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              BorderSurface {
                anchors.right: parent.right
                anchors.rightMargin: Style.space(6)
                anchors.verticalCenter: parent.verticalCenter
                visible: root.faultCount > 0
                implicitWidth: faultText.implicitWidth + Style.space(10)
                implicitHeight: faultText.implicitHeight + Style.space(4)
                radius: Style.cornerRadius
                color: Util.alpha(root.urgentColor, 0.16)
                borderSpec: Border.flat(Util.alpha(root.urgentColor, 0.55), Math.max(1, Style.normalBorderWidth))

                Text {
                  id: faultText
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: root.faultCount + (root.faultCount === 1 ? " fault" : " faults")
                  color: root.urgentColor
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }
              }

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.cursorActive = false
                  root.detailsChoice = root.detailsOpen ? 0 : 1
                }
              }
            }

            RevealSection {
              width: parent.width
              expanded: root.detailsOpen

              // Key/value diagnostic facts card.
              BorderSurface {
                width: parent.width
                visible: detailRows.entries.length > 0
                implicitHeight: detailRows.implicitHeight + Style.space(16)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: detailRows
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(10)
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(6)

                  readonly property var entries: View.details(root.viewModel)

                  Repeater {
                    model: detailRows.entries

                    Item {
                      id: detailDelegate
                      required property var modelData
                      width: detailRows.width
                      implicitHeight: Math.max(detailLabel.implicitHeight, detailValue.implicitHeight)

                      Text {
                        id: detailLabel
                        textFormat: Text.PlainText
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(detailDelegate.modelData.label || "")
                        color: root.foreground
                        opacity: 0.6
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                      }

                      Text {
                        id: detailValue
                        textFormat: Text.PlainText
                        anchors.right: parent.right
                        anchors.left: detailLabel.right
                        anchors.leftMargin: Style.space(8)
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        text: String(detailDelegate.modelData.value || "")
                        color: detailDelegate.modelData.alarm ? root.urgentColor : root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: !!detailDelegate.modelData.alarm
                      }
                    }
                  }
                }
              }

              ChipsRow {
                width: parent.width
                visible: root.view.waterHardness
                bar: root.bar
                actionable: root.actionable
                label: "Water"
                options: View.selectOptions(root.waterHardnessOptions)
                value: root.waterHardnessValue
                onChanged: function(v) { root.setSelectOption(root.caps.waterHardness, v) }
              }

              LabelledRow {
                width: parent.width
                visible: root.view.monitoring
                bar: root.bar
                captionWidth: Style.space(190)
                label: "Continuous monitoring"

                ToggleSwitch {
                  anchors.right: parent.right
                  checked: root.monitoring
                  enabled: root.actionable
                  trackHeight: Style.space(20)
                  foreground: root.foreground
                  accent: root.accent
                  onToggled: root.setSwitch(root.caps.monitorSwitch, !root.monitoring)
                }
              }

              LabelledRow {
                width: parent.width
                visible: !!root.caps.firmwareAutoUpdate
                bar: root.bar
                captionWidth: Style.space(190)
                label: "Firmware auto-update"

                ToggleSwitch {
                  anchors.right: parent.right
                  checked: root.firmwareAuto
                  enabled: root.actionable
                  trackHeight: Style.space(20)
                  foreground: root.foreground
                  accent: root.accent
                  onToggled: root.setSwitch(root.caps.firmwareAutoUpdate, !root.firmwareAuto)
                }
              }

              Row {
                width: parent.width
                visible: !!root.caps.hepaFilter
                spacing: Style.space(8)

                Button {
                  enabled: root.actionable
                  opacity: root.actionable ? 1 : 0.42
                  text: root.resetArmed ? "Click again to confirm reset" : "Reset filter life"
                  bordered: true
                  selected: root.resetArmed
                  foreground: root.resetArmed ? root.urgentColor : root.foreground
                  background: root.background
                  accent: root.resetArmed ? root.urgentColor : root.accent
                  fontFamily: root.fontFamily
                  fontSize: Style.font.bodySmall
                  onClicked: {
                    if (!root.resetArmed) {
                      root.resetArmed = true
                      resetArmTimer.restart()
                    } else {
                      root.resetArmed = false
                      resetArmTimer.stop()
                      root.resetFilter(root.caps.carbonFilter ? "both" : "hepa")
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
