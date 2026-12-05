import QtQuick
import QtTest
import "../.." as Plugin

// Exercises Service.qml's in-flight guards, concurrency limits, and cleanup.
Item {
  id: root
  width: 100
  height: 100

  Plugin.Service {
    id: svc
    pollTimeoutMs: 120
    historyTimeoutMs: 120
    maxConcurrentRequests: 2
  }

  TestCase {
    name: "ServiceBounds"
    when: windowShown

    function init() {
      svc.abortAllRequests()
      svc.config = ({
        baseUrl: "", barMetric: "Fan speed", historyHours: 24,
        pollSeconds: 300, staleSeconds: 300, autoReconnect: true
      })
      svc.token = ""
      svc.lastError = ""
      svc.phase = "idle"
      svc.everLoaded = false
    }

    function test_refresh_single_flight_and_abort_on_origin_change() {
      // Unroutable TEST-NET address keeps the socket pending until aborted or timed out.
      svc.config = ({
        baseUrl: "http://192.0.2.1:8123", barMetric: "Fan speed", historyHours: 24,
        pollSeconds: 300, staleSeconds: 300, autoReconnect: true
      })
      svc.token = "test-token"
      svc.pollTimer.stop()

      svc.refresh()
      compare(svc.refreshInFlight, true)
      compare(svc.activeRequests.length, 1)

      // Second overlapping poll is skipped rather than stacking another request.
      svc.refresh()
      compare(svc.activeRequests.length, 1)

      // Switching servers cancels every in-flight request cleanly.
      svc.config = ({
        baseUrl: "", barMetric: "Fan speed", historyHours: 24,
        pollSeconds: 300, staleSeconds: 300, autoReconnect: true
      })
      compare(svc.refreshInFlight, false)
      compare(svc.activeRequests.length, 0)
    }

    function test_deadline_timeout_aborts_and_frees_slot() {
      svc.config = ({
        baseUrl: "http://192.0.2.1:8123", barMetric: "Fan speed", historyHours: 24,
        pollSeconds: 300, staleSeconds: 300, autoReconnect: true
      })
      svc.token = "test-token"
      svc.pollTimer.stop()

      svc.refresh()
      compare(svc.refreshInFlight, true)
      tryCompare(svc, "refreshInFlight", false, 1500)
      compare(svc.activeRequests.length, 0)
      compare(svc.phase, "error")
      verify(svc.lastError.indexOf("too long") !== -1)
    }

    function test_history_supersedes_prior_request_and_respects_cap() {
      svc.config = ({
        baseUrl: "http://192.0.2.1:8123", barMetric: "Fan speed", historyHours: 24,
        pollSeconds: 300, staleSeconds: 300, autoReconnect: true
      })
      svc.token = "test-token"
      svc.pollTimer.stop()

      svc.fetchHistory("sensor.pm25", 24, function() {})
      let first = svc.historyHandle
      verify(first !== null)
      compare(svc.activeRequests.length, 1)

      // Starting another history request cancels the previous one.
      svc.fetchHistory("sensor.pm25", 12, function() {})
      verify(svc.historyHandle !== first)
      compare(svc.activeRequests.length, 1)

      // Global cap (2) blocks a 3rd simultaneous request.
      svc.refresh()
      compare(svc.activeRequests.length, 2)
      let extra = svc.request("GET", "/api/states", null, null)
      compare(extra, null)
      compare(svc.activeRequests.length, 2)

      svc.abortAllRequests()
      compare(svc.activeRequests.length, 0)
      compare(svc.historyHandle, null)
    }
  }
}
