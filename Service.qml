import QtQuick
import Quickshell
import Quickshell.Io
import "Dyson.js" as Dyson
import "Config.js" as Config
import "Origin.js" as Origin
import "View.js" as View

// One connection, one poll, shared by every bar widget. Two fans on the bar
// cost one /api/states request, not two.
//
// Transport is plain REST with strict resource bounds for the shared shell:
//   - Single-flight guard on polling (`refreshInFlight`) so a slow server
//     never accumulates overlapping /api/states requests.
//   - Superseding guard on /api/history and a global concurrency cap.
//   - Per-request elapsed deadline timer that aborts stalled sockets.
//   - Response byte caps checked on HEADERS_RECEIVED, LOADING, and DONE so
//     oversized or streaming responses are aborted before exhausting memory.
Item {
  id: root

  // Injected by the shell's service loader.
  property var shell: null
  visible: false

  readonly property string pluginId: "io.github.allstars101-sudo.dyson-air"
  readonly property string configDir: Quickshell.env("HOME") + "/.config/omarchy/" + pluginId
  readonly property string configPath: configDir + "/config.json"

  // --- transport bounds ---------------------------------------------------

  property int pollTimeoutMs: 10000
  property int historyTimeoutMs: 15000
  property int statesMaxBytes: 4 * 1024 * 1024
  property int historyMaxBytes: 2 * 1024 * 1024
  property int smallMaxBytes: 256 * 1024
  property int maxConcurrentRequests: 6

  property bool refreshInFlight: false
  property var historyHandle: null
  property string historyKey: ""
  property var historySink: null
  property var activeRequests: []
  property var pendingServices: ({})
  property int maxPendingServices: 16

  // --- configuration ------------------------------------------------------

  property var config: Config.parse("")
  readonly property string baseUrl: Origin.normalizeOrigin(config.baseUrl)
  readonly property bool configured: baseUrl !== ""

  // --- connection state ---------------------------------------------------

  property string token: ""
  property string tokenOrigin: ""
  property string phase: "idle"     // idle | connecting | ready | error
  property string lastError: ""
  property var entityStates: []
  property int stateRevision: 0
  property bool everLoaded: false

  // Panels register while open so the poll can tighten and history can run.
  property int openPanels: 0

  readonly property bool ready: configured && token !== "" && everLoaded

  function currentOrigin() { return root.baseUrl }

  // --- transport ----------------------------------------------------------

  Component {
    id: deadlineTimerFactory
    Timer { repeat: false }
  }

  function removeActiveRequest(handle) {
    let next = []
    for (let i = 0; i < root.activeRequests.length; i++) {
      if (root.activeRequests[i] !== handle) next.push(root.activeRequests[i])
    }
    root.activeRequests = next
  }

  function abortAllRequests() {
    let list = root.activeRequests.slice()
    root.activeRequests = []
    root.pendingServices = ({})
    root.refreshInFlight = false
    root.historyHandle = null
    root.historyKey = ""
    root.historySink = null
    for (let i = 0; i < list.length; i++) {
      list[i].cancel()
    }
  }

  function drainPendingServices() {
    if (!root.ready) return
    while (root.activeRequests.length < root.maxConcurrentRequests) {
      let keys = Object.keys(root.pendingServices)
      if (!keys.length) return
      let key = keys[0]
      let item = root.pendingServices[key]
      let next = {}
      for (let i = 1; i < keys.length; i++) next[keys[i]] = root.pendingServices[keys[i]]
      root.pendingServices = next
      dispatchService(item.domain, item.service, item.data)
    }
  }

  Component.onDestruction: root.abortAllRequests()

  function request(method, path, body, onDone, rawText, opts) {
    if (!root.baseUrl || !root.token) return null
    if (root.activeRequests.length >= root.maxConcurrentRequests) return null

    let options = opts || ({})
    let timeoutMs = Math.max(100, Number(options.timeoutMs) || root.pollTimeoutMs)
    let maxBytes = Math.max(1024, Number(options.maxBytes) || root.smallMaxBytes)
    let onSettle = options.onSettle || null
    let reqOrigin = root.baseUrl
    let xhr = new XMLHttpRequest()
    let settled = false

    let timer = deadlineTimerFactory.createObject(root, { interval: timeoutMs })

    let handle = ({
      xhr: xhr,
      timer: timer,
      cancel: function() {
        if (settled) return
        settled = true
        cleanup()
        // Defer abort off any in-progress signal stack to avoid Qt 6.12
        // QQmlXMLHttpRequest::readyRead dereferencing a cleared reply.
        Qt.callLater(function() { xhr.abort() })
      }
    })

    function cleanup() {
      if (timer) {
        timer.stop()
        timer.destroy()
        timer = null
      }
      root.removeActiveRequest(handle)
      if (onSettle) {
        let cb = onSettle
        onSettle = null
        cb()
      }
      if (Object.keys(root.pendingServices).length > 0) {
        Qt.callLater(root.drainPendingServices)
      }
    }

    function abortWithError(message, deferAbort) {
      if (settled) return
      settled = true
      cleanup()
      if (root.baseUrl === reqOrigin) root.fail(message)
      if (deferAbort) Qt.callLater(function() { xhr.abort() })
      else xhr.abort()
    }

    timer.triggered.connect(function() {
      abortWithError(View.TIMEOUT_ERROR, false)
    })

    root.activeRequests = root.activeRequests.concat([handle])

    xhr.open(method, reqOrigin + path)
    xhr.setRequestHeader("Authorization", "Bearer " + root.token)
    xhr.setRequestHeader("Content-Type", "application/json")
    xhr.onreadystatechange = function() {
      if (settled) return

      if (xhr.readyState === XMLHttpRequest.HEADERS_RECEIVED) {
        if (View.exceedsByteCap(xhr.getResponseHeader("Content-Length"), 0, maxBytes)) {
          abortWithError(View.OVERSIZE_ERROR, true)
        }
        return
      }

      if (xhr.readyState === XMLHttpRequest.LOADING) {
        if (View.exceedsByteCap(xhr.getResponseHeader("Content-Length"), (xhr.responseText || "").length, maxBytes)) {
          abortWithError(View.OVERSIZE_ERROR, true)
        }
        return
      }

      if (xhr.readyState !== XMLHttpRequest.DONE) return
      settled = true
      cleanup()

      // Discard responses from a server the user has since switched away from.
      if (root.baseUrl !== reqOrigin) return

      let responseText = String(xhr.responseText || "")
      if (View.exceedsByteCap(xhr.getResponseHeader("Content-Length"), responseText.length, maxBytes)) {
        root.fail(View.OVERSIZE_ERROR)
        return
      }

      if (xhr.status >= 200 && xhr.status < 300) {
        root.lastError = ""
        root.phase = "ready"
        if (!onDone) return
        if (rawText) { onDone(responseText); return }
        try { onDone(JSON.parse(responseText || "null")) }
        catch (e) { root.fail(View.PARSE_ERROR) }
      } else {
        root.fail(View.httpError(xhr.status, reqOrigin))
      }
    }

    timer.start()
    xhr.send(body ? JSON.stringify(body) : "")
    return handle
  }

  function fail(message) {
    root.lastError = message
    root.phase = "error"
  }

  function dispatchService(domain, service, data) {
    return request("POST", "/api/services/" + domain + "/" + service, data || {}, function() {
      // Dyson acknowledges over MQTT a beat after HA returns, so refreshing on
      // the same tick would read back the stale value and undo the optimistic
      // update the panel has already drawn.
      settleTimer.restart()
    }, false, { timeoutMs: root.pollTimeoutMs, maxBytes: root.smallMaxBytes })
  }

  function callService(domain, service, data) {
    if (!root.ready) return
    if (dispatchService(domain, service, data)) return
    // Concurrency cap reached (e.g. fast slider drag against a slow server):
    // coalesce by target command so the user's latest intent runs as soon as
    // a slot frees up rather than being silently dropped.
    let payload = data || ({})
    let key = domain + "/" + service + ":" + String(payload.entity_id || payload.device_id || "")
    let keys = Object.keys(root.pendingServices)
    if (!(key in root.pendingServices) && keys.length >= root.maxPendingServices) return
    let next = {}
    for (let i = 0; i < keys.length; i++) next[keys[i]] = root.pendingServices[keys[i]]
    next[key] = { domain: domain, service: service, data: payload }
    root.pendingServices = next
  }

  function refresh() {
    if (!root.baseUrl || !root.token) return
    if (root.refreshInFlight) return
    if (root.phase === "idle") root.phase = "connecting"
    root.refreshInFlight = true
    let handle = request("GET", "/api/states", null, function(data) {
      if (!Array.isArray(data)) return
      root.entityStates = data
      root.everLoaded = true
      root.stateRevision++
    }, false, {
      timeoutMs: root.pollTimeoutMs,
      maxBytes: root.statesMaxBytes,
      onSettle: function() { root.refreshInFlight = false }
    })
    if (!handle) root.refreshInFlight = false
  }

  // The product type lives in HA's device registry, which the REST API does not
  // expose — but the template endpoint reaches it with a plain POST, rather than
  // the websocket subscription a registry read would otherwise need.
  function fetchModel(fanEntity, onName) {
    if (!fanEntity) return
    request("POST", "/api/template",
      { template: "{{ device_attr('" + fanEntity + "', 'model') }}" },
      function(text) { onName(Dyson.modelName(text)) }, true,
      { timeoutMs: root.pollTimeoutMs, maxBytes: root.smallMaxBytes })
  }

  // hass-dyson's filter reset is keyed by device_id rather than entity_id,
  // and the device registry is websocket-only — so the id is resolved through
  // the template API, the same route the model name already takes. Cached per
  // fan: it cannot change without the entity itself changing.
  property var deviceIds: ({})

  function withDeviceId(fanEntity, onId) {
    if (!fanEntity) return
    if (deviceIds[fanEntity]) { onId(deviceIds[fanEntity]); return }
    request("POST", "/api/template",
      { template: "{{ device_id('" + fanEntity + "') }}" },
      function(text) {
        var id = String(text || "").trim()
        // An unresolved template renders as the literal "None".
        if (!id || id === "None") {
          root.lastError = "Home Assistant could not identify that device"
          return
        }
        let next = {}
        for (let key in root.deviceIds) next[key] = root.deviceIds[key]
        next[fanEntity] = id
        root.deviceIds = next
        onId(id)
      }, true, { timeoutMs: root.pollTimeoutMs, maxBytes: root.smallMaxBytes })
  }

  function resetFilter(fanEntity, filterType) {
    withDeviceId(fanEntity, function(deviceId) {
      root.callService("hass_dyson", "reset_filter",
        { device_id: deviceId, filter_type: filterType })
    })
  }

  function fetchHistory(entity, hours, onPoints) {
    if (!entity) return
    let key = String(entity) + "|" + String(hours)
    // Preserve an in-flight history request for the same entity and window so
    // the 2s open-panel state poll never aborts a slower recorder query.
    if (root.historyHandle && root.historyKey === key) {
      if (root.historySink) root.historySink.fn = onPoints
      return
    }
    if (root.historyHandle) {
      let prev = root.historyHandle
      root.historyHandle = null
      root.historyKey = ""
      root.historySink = null
      prev.cancel()
    }
    let start = new Date(Date.now() - hours * 3600 * 1000).toISOString()
    let sink = { fn: onPoints }
    let handle = null
    handle = request("GET", "/api/history/period/" + start
              + "?filter_entity_id=" + entity + "&minimal_response&no_attributes",
      null, function(data) {
        if (sink.fn) sink.fn(Dyson.parseHistory(data))
      }, false, {
        timeoutMs: root.historyTimeoutMs,
        maxBytes: root.historyMaxBytes,
        onSettle: function() {
          if (root.historyHandle === handle) {
            root.historyHandle = null
            root.historyKey = ""
            root.historySink = null
          }
        }
      })
    root.historyHandle = handle
    root.historyKey = handle ? key : ""
    root.historySink = handle ? sink : null
  }

  // --- credentials --------------------------------------------------------

  property CredentialManager credentials: CredentialManager {
    onTokenReady: function(value, origin) {
      // A keyring operation that completes for a connection the user has since
      // changed must be discarded, not applied.
      if (origin !== root.currentOrigin()) return
      root.token = value
      root.tokenOrigin = origin
      root.lastError = ""
      root.phase = "connecting"
      root.refresh()
    }
    onCleared: function(origin) {
      if (origin !== root.currentOrigin()) return
      root.abortAllRequests()
      root.token = ""
      root.tokenOrigin = ""
      root.entityStates = []
      root.everLoaded = false
      root.phase = "idle"
    }
    onFailed: function(message, origin) {
      if (origin && origin !== root.currentOrigin()) return
      root.fail(message)
    }
  }

  function loadToken() {
    if (!root.baseUrl) return
    // lookup() returns false without a signal when the keyring is mid-operation,
    // so a short retry is what keeps startup from stranding on "connecting".
    if (!credentials.lookup(root.baseUrl)) credentialRetry.restart()
  }

  function storeToken(value) { return credentials.store(value, root.baseUrl) }
  function forgetToken() { return credentials.clear(root.baseUrl) }

  property Timer credentialRetry: Timer {
    interval: 400
    onTriggered: root.loadToken()
  }

  onBaseUrlChanged: {
    root.abortAllRequests()
    root.token = ""
    root.entityStates = []
    root.deviceIds = ({})
    root.everLoaded = false
    root.phase = root.baseUrl ? "connecting" : "idle"
    root.lastError = ""
    if (root.baseUrl) root.loadToken()
  }

  // --- config persistence -------------------------------------------------

  function applyConfig(patch) {
    var next = Config.merge(root.config, patch)
    root.config = next
    configFile.setText(Config.serialize(next))
  }

  // FileView will not create a missing parent directory, so the config dir is
  // made once at startup rather than on first write.
  property Process mkdirProcess: Process {
    command: ["mkdir", "-p", root.configDir]
    running: true
  }

  property FileView configFile: FileView {
    path: root.configPath
    watchChanges: true
    printErrors: false
    atomicWrites: true
    onLoaded: {
      var parsed = Config.parse(text())
      root.config = parsed
      if (parsed.error) root.fail(parsed.error)
    }
    onLoadFailed: root.config = Config.parse("")
    onFileChanged: reload()
  }

  // --- polling ------------------------------------------------------------

  property Timer pollTimer: Timer {
    // A closed panel only needs the bar's number current; an open one is being
    // watched, so it polls fast enough to reflect changes made from the fan's
    // own remote while you are looking at it. Single-flight guarded in refresh().
    interval: root.openPanels > 0 ? 2000 : Math.max(5, root.config.pollSeconds) * 1000
    running: root.baseUrl !== "" && root.token !== ""
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  property Timer settleTimer: Timer {
    interval: 700
    onTriggered: root.refresh()
  }
}
