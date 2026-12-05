import QtQuick
import QtQuick.Controls as Controls
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Dyson.js" as Dyson
import "Origin.js" as Origin
import "View.js" as View

// Fluid setup & device studio overlay: guided Home Assistant connection on one
// tab, per-widget device assignment and bar display preferences on the other.
//
// Summoned by the shell via shell.summon(id, '{"tab":"connection"}'). A bare
// toggle without a tab (e.g. bar hotkey) is handed straight back to the panel.
Item {
  id: root

  // Injected by the shell's panel loader.
  property var shell: null
  property var manifest: null
  property var service: null
  property var pluginRegistry: null

  property bool opened: false
  property string tab: "connection"
  property string urlDraft: ""
  property string tokenDraft: ""
  property bool showToken: false
  property string notice: ""

  readonly property color fg: Commons.Color.menu.text
  readonly property color bg: Commons.Color.menu.background
  readonly property color accent: Commons.Color.accent
  readonly property color warningColor: Commons.Color.warning
  readonly property color urgentColor: Commons.Color.urgent
  readonly property real innerRadius: Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(6)
  readonly property color subtleFill: Util.alpha(fg, 0.045)
  readonly property var subtleBorder: Border.flat(Util.alpha(fg, 0.16), Math.max(1, Style.normalBorderWidth))

  readonly property string pluginId: manifest && manifest.id
    ? manifest.id : "io.github.allstars101-sudo.dyson-air"
  readonly property string draftOrigin: Origin.normalizeOrigin(urlDraft)
  readonly property bool draftValid: draftOrigin !== ""
  readonly property bool configured: !!service && service.configured
  readonly property bool ready: !!service && service.ready
  readonly property bool hasToken: !!service && service.token !== ""
  readonly property bool keyringBusy: !!service && service.credentials && service.credentials.busy

  readonly property var connStatus: View.connectionStatus({
    notice: root.notice,
    hasService: !!root.service,
    lastError: root.service ? root.service.lastError : "",
    ready: root.ready,
    configured: root.configured,
    fanCount: root.fans.length
  })

  function open(payloadJson) {
    var next = View.settingsTab(payloadJson)
    if (!next) {
      root.showPanelInstead()
      return
    }
    root.tab = next
    root.urlDraft = service ? service.config.baseUrl : ""
    root.tokenDraft = ""
    root.showToken = false
    root.notice = ""
    root.opened = true
    if (next === "connection") {
      Qt.callLater(function() {
        if (!root.opened) return
        if (!root.urlDraft && urlField) urlField.forceActiveFocus()
        else if (root.draftValid && !root.hasToken && tokenField) tokenField.forceActiveFocus()
      })
    }
  }

  function showPanelInstead() {
    var bar = shell && shell.bar ? shell.bar : null
    if (bar && typeof bar.isBarWidgetOpen === "function"
        && typeof bar.summonBarWidget === "function"
        && typeof bar.hideBarWidget === "function") {
      if (bar.isBarWidgetOpen(root.pluginId)) bar.hideBarWidget(root.pluginId)
      else bar.summonBarWidget(root.pluginId)
    }
    root.opened = false
    if (shell && typeof shell.hide === "function") shell.hide(root.pluginId)
  }

  function close() {
    root.showToken = false
    root.opened = false
  }

  function dismiss() {
    root.showToken = false
    root.opened = false
    if (shell && typeof shell.hide === "function") shell.hide(root.pluginId)
  }

  // --- actions ------------------------------------------------------------

  function applyConnection() {
    if (!service) return
    if (!draftValid) {
      root.notice = "That does not look like a Home Assistant address."
      return
    }
    var originChanged = draftOrigin !== Origin.normalizeOrigin(service.config.baseUrl)
    if (originChanged) service.applyConfig({ baseUrl: draftOrigin })

    if (tokenDraft) {
      if (service.storeToken(tokenDraft)) {
        root.tokenDraft = ""
        root.showToken = false
        root.notice = "Saved — connecting to Home Assistant…"
      }
    } else if (originChanged) {
      root.notice = "Address saved. Paste a long-lived access token to connect."
      Qt.callLater(function() { if (tokenField) tokenField.forceActiveFocus() })
    } else {
      if (root.configured && root.hasToken) {
        service.refresh()
        root.notice = "Refreshing connection…"
      } else {
        root.notice = "Nothing to change."
      }
    }
  }

  function forgetConnection() {
    if (!service) return
    service.forgetToken()
    service.applyConfig({ baseUrl: "" })
    root.urlDraft = ""
    root.tokenDraft = ""
    root.showToken = false
    root.notice = "Connection removed."
  }

  // --- placed widgets -----------------------------------------------------

  readonly property int layoutRevision: shell && shell.barConfig ? 1 : 0
  readonly property var placements: shell && shell.barConfig
    ? View.placements(shell.barConfig.layout, root.pluginId) : []

  readonly property var fans: service && service.entityStates.length
    ? Dyson.listFans(service.entityStates) : []

  function fanOptions() { return View.deviceOptions(root.fans, true) }

  function assignDevice(placement, entityId) {
    if (!pluginRegistry || typeof pluginRegistry.setBarWidget !== "function") {
      root.notice = "This Omarchy build cannot write widget settings."
      return
    }
    var error = pluginRegistry.setBarWidget(root.pluginId, "fanEntity", entityId,
      { section: placement.section, index: placement.index })
    root.notice = error ? error : "Saved widget assignment."
  }

  function applyDisplay(patch) {
    if (service) service.applyConfig(patch)
  }

  // --- overlay window -----------------------------------------------------

  OverlayWindow {
    id: window
    shown: root.opened
    WlrLayershell.namespace: "dyson-air-settings"

    // Smooth scrim backdrop.
    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.opened ? 1 : 0

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }

      MouseArea {
        anchors.fill: parent
        onClicked: root.dismiss()
      }
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(600), Math.max(Style.space(340), window.width - Style.gapsOut * 2))
      height: Math.min(Style.space(620), Math.max(Style.space(340), window.height - Style.gapsOut * 2))
      color: root.bg
      radius: Style.cornerRadius
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border,
                                     Math.max(1, Style.space(2)))

      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(180)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      // Swallow clicks inside the card so they never dismiss the overlay.
      MouseArea { anchors.fill: parent }

      // Plain Item rather than PanelKeyCatcher: PanelKeyCatcher uses
      // Keys.BeforeItem and intercepts h/j/k/l/x/Space/Delete/Enter before
      // focused inputs. Escape falls through after Dropdown/TextField handle it.
      Item {
        anchors.fill: parent
        anchors.margins: Style.space(20)
        focus: root.opened
        Keys.onEscapePressed: root.dismiss()

        Column {
          id: chromeCol
          anchors.fill: parent
          spacing: Style.space(14)

          // ---------- Header ----------
          Item {
            width: parent.width
            implicitHeight: Math.max(headerBrand.implicitHeight, headerRight.implicitHeight)

            Row {
              id: headerBrand
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(10)

              BorderSurface {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(36)
                height: Style.space(36)
                radius: width / 2
                color: root.ready
                  ? Util.alpha(root.accent, 0.16)
                  : Style.normalFillFor(root.fg, root.accent)
                borderSpec: root.ready
                  ? Border.flat(Util.alpha(root.accent, 0.55), Math.max(1, Style.normalBorderWidth))
                  : Border.controlSpec("normal", root.fg, root.accent)

                Text {
                  textFormat: Text.PlainText
                  anchors.centerIn: parent
                  text: "󰈐"
                  color: root.ready ? root.accent : root.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.iconLarge

                  RotationAnimator on rotation {
                    running: root.opened && root.ready && !Style.reduceMotion
                    from: 0
                    to: 360
                    duration: 4200
                    loops: Animation.Infinite
                  }
                }
              }

              Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(1)

                Text {
                  textFormat: Text.PlainText
                  text: "Dyson Air"
                  color: root.fg
                  font.family: Style.font.family
                  font.pixelSize: Style.font.heading
                  font.bold: true
                }

                Text {
                  textFormat: Text.PlainText
                  text: "Home Assistant bridge & bar preferences"
                  color: root.fg
                  opacity: 0.56
                  font.family: Style.font.family
                  font.pixelSize: Style.font.caption
                }
              }
            }

            Row {
              id: headerRight
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              BorderSurface {
                anchors.verticalCenter: parent.verticalCenter
                readonly property color pillColor: root.connStatus.error
                  ? root.urgentColor
                  : (root.ready ? root.accent : root.fg)
                implicitWidth: statusPillRow.implicitWidth + Style.space(14)
                implicitHeight: statusPillRow.implicitHeight + Style.space(8)
                radius: Style.cornerRadius
                color: Util.alpha(pillColor, root.ready || root.connStatus.error ? 0.14 : 0.06)
                borderSpec: Border.flat(Util.alpha(pillColor, root.ready || root.connStatus.error ? 0.5 : 0.25),
                                        Math.max(1, Style.normalBorderWidth))

                Row {
                  id: statusPillRow
                  anchors.centerIn: parent
                  spacing: Style.space(6)

                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(6)
                    height: Style.space(6)
                    radius: width / 2
                    color: root.connStatus.error
                      ? root.urgentColor
                      : (root.ready ? root.accent : (root.configured ? root.warningColor : root.fg))
                    opacity: root.ready || root.configured || root.connStatus.error ? 1.0 : 0.45
                  }

                  Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.connStatus.error
                      ? "Error"
                      : (root.ready
                        ? "Connected"
                        : (root.configured ? "Connecting…" : "Setup required"))
                    color: root.connStatus.error ? root.urgentColor : (root.ready ? root.accent : root.fg)
                    opacity: root.ready || root.connStatus.error ? 1.0 : 0.72
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }

              PanelActionButton {
                anchors.verticalCenter: parent.verticalCenter
                iconText: "󰅖"
                foreground: root.fg
                tooltipText: "Close (Esc)"
                onClicked: root.dismiss()
              }
            }
          }

          // ---------- Gliding Tab Bar ----------
          SegmentedBar {
            width: parent.width
            options: [
              { value: "connection", label: "Connection", icon: "󰒍" },
              { value: "devices", label: "Devices & Display", icon: "󰈐" }
            ]
            value: root.tab
            foreground: root.fg
            background: root.bg
            accent: root.accent
            onChanged: function(v) {
              if (!root.opened || v === root.tab) return
              root.tab = v
              root.notice = ""
              settingsFlick.contentY = 0
            }
          }

          // ---------- Scrollable Tab Body ----------
          Flickable {
            id: settingsFlick
            width: parent.width
            height: Math.max(0, chromeCol.height - y)
            contentWidth: width
            contentHeight: root.tab === "connection" ? connectionCol.implicitHeight : devicesCol.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            interactive: contentHeight > height
            Controls.ScrollBar.vertical: Controls.ScrollBar {
              policy: settingsFlick.interactive ? Controls.ScrollBar.AsNeeded : Controls.ScrollBar.AlwaysOff
            }

            // ---------------- Connection Setup Tab ----------------
            Column {
              id: connectionCol
              width: settingsFlick.width
              spacing: Style.space(12)
              visible: root.tab === "connection"

              // Step 1: Server Address Card
              BorderSurface {
                width: parent.width
                implicitHeight: step1Col.implicitHeight + Style.space(22)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: step1Col
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(8)

                  Item {
                    width: parent.width
                    implicitHeight: Math.max(step1Title.implicitHeight, originBadge.implicitHeight)

                    Row {
                      id: step1Title
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(7)

                      Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(18)
                        height: Style.space(18)
                        radius: width / 2
                        color: root.draftValid ? Util.alpha(root.accent, 0.22) : Util.alpha(root.fg, 0.12)

                        Text {
                          textFormat: Text.PlainText
                          anchors.centerIn: parent
                          text: root.draftValid ? "✓" : "1"
                          color: root.draftValid ? root.accent : root.fg
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          font.bold: true
                        }
                      }

                      Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Home Assistant address"
                        color: root.fg
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        font.bold: true
                      }
                    }

                    Text {
                      id: originBadge
                      textFormat: Text.PlainText
                      anchors.left: step1Title.right
                      anchors.leftMargin: Style.space(10)
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      horizontalAlignment: Text.AlignRight
                      visible: root.draftValid
                      text: root.draftOrigin
                      color: root.accent
                      opacity: 0.85
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                    }
                  }

                  BoundedTextField {
                    id: urlField
                    width: parent.width
                    text: root.urlDraft
                    placeholderText: "http://homeassistant.local:8123"
                    foreground: root.fg
                    onTextChanged: root.urlDraft = text
                    Keys.onReturnPressed: if (root.draftValid && tokenField) tokenField.forceActiveFocus()
                    Keys.onEnterPressed: if (root.draftValid && tokenField) tokenField.forceActiveFocus()
                  }

                  // Quick-fill preset chips for instant setup.
                  Flow {
                    width: parent.width
                    spacing: Style.space(6)

                    Text {
                      textFormat: Text.PlainText
                      height: Style.space(22)
                      verticalAlignment: Text.AlignVCenter
                      text: "Quick fill:"
                      color: root.fg
                      opacity: 0.55
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }

                    Repeater {
                      model: View.quickUrlPresets()

                      Item {
                        id: presetDelegate
                        required property string modelData
                        implicitWidth: presetBtn.implicitWidth
                        implicitHeight: presetBtn.implicitHeight

                        Button {
                          id: presetBtn
                          text: presetDelegate.modelData.replace(/^https?:\/\//, "")
                          bordered: true
                          horizontalPadding: Style.space(8)
                          verticalPadding: Style.space(2)
                          fontSize: Style.font.caption
                          selected: root.draftOrigin === Origin.normalizeOrigin(presetDelegate.modelData)
                          foreground: root.fg
                          background: root.bg
                          accent: root.accent
                          onClicked: {
                            root.urlDraft = presetDelegate.modelData
                            if (tokenField) Qt.callLater(function() { tokenField.forceActiveFocus() })
                          }
                        }
                      }
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: "Include http:// or https:// (bare hosts default to https, while standard Home Assistant serves http on port 8123)."
                    color: root.fg
                    opacity: 0.56
                    wrapMode: Text.WordWrap
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  // Plaintext remote network warning.
                  BorderSurface {
                    width: parent.width
                    visible: Origin.isPlaintextRemote(root.draftOrigin)
                    implicitHeight: plainWarnText.implicitHeight + Style.space(12)
                    radius: Style.cornerRadius
                    color: Util.alpha(root.warningColor, 0.14)
                    borderSpec: Border.flat(Util.alpha(root.warningColor, 0.55), Math.max(1, Style.normalBorderWidth))

                    Text {
                      id: plainWarnText
                      textFormat: Text.PlainText
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      anchors.leftMargin: Style.space(10)
                      anchors.rightMargin: Style.space(10)
                      text: "󰀪  Unencrypted remote address — your access token will cross the network in plain text."
                      color: root.warningColor
                      wrapMode: Text.WordWrap
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
              }

              // Step 2: Long-Lived Access Token Card
              BorderSurface {
                width: parent.width
                implicitHeight: step2Col.implicitHeight + Style.space(22)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: step2Col
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(8)

                  Item {
                    width: parent.width
                    implicitHeight: Math.max(step2Title.implicitHeight, keyringBadge.implicitHeight)

                    Row {
                      id: step2Title
                      anchors.left: parent.left
                      anchors.right: keyringBadge.left
                      anchors.rightMargin: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(7)

                      Rectangle {
                        id: step2Num
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(18)
                        height: Style.space(18)
                        radius: width / 2
                        color: root.hasToken || root.tokenDraft !== ""
                          ? Util.alpha(root.accent, 0.22) : Util.alpha(root.fg, 0.12)

                        Text {
                          textFormat: Text.PlainText
                          anchors.centerIn: parent
                          text: root.hasToken ? "✓" : "2"
                          color: root.hasToken || root.tokenDraft !== "" ? root.accent : root.fg
                          font.family: Style.font.family
                          font.pixelSize: Style.font.caption
                          font.bold: true
                        }
                      }

                      Text {
                        textFormat: Text.PlainText
                        width: Math.max(0, step2Title.width - step2Num.width - Style.space(7))
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.hasToken ? "Access token · leave blank to keep" : "Long-lived access token"
                        color: root.fg
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        font.bold: true
                        elide: Text.ElideRight
                      }
                    }

                    Text {
                      id: keyringBadge
                      textFormat: Text.PlainText
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      text: "󰌆 System keyring"
                      color: root.fg
                      opacity: 0.56
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }

                  Row {
                    width: parent.width
                    spacing: Style.space(6)

                    BoundedTextField {
                      id: tokenField
                      width: Math.max(0, parent.width - pasteBtn.implicitWidth - revealBtn.implicitWidth - Style.space(12))
                      text: root.tokenDraft
                      password: !root.showToken
                      placeholderText: root.draftValid
                        ? (root.hasToken ? "Paste a new token to replace" : "Paste your Home Assistant token")
                        : "Enter the address above first"
                      foreground: root.fg
                      enabled: root.draftValid
                      opacity: root.draftValid ? 1 : 0.45
                      onTextChanged: root.tokenDraft = text
                      Keys.onReturnPressed: if (root.draftValid && !root.keyringBusy) root.applyConnection()
                      Keys.onEnterPressed: if (root.draftValid && !root.keyringBusy) root.applyConnection()
                    }

                    PanelActionButton {
                      id: pasteBtn
                      anchors.verticalCenter: parent.verticalCenter
                      iconText: "󰆒"
                      bordered: true
                      enabled: root.draftValid
                      foreground: root.fg
                      tooltipText: "Paste token from clipboard"
                      onClicked: {
                        tokenField.forceActiveFocus()
                        tokenField.pasteBounded()
                      }
                    }

                    PanelActionButton {
                      id: revealBtn
                      anchors.verticalCenter: parent.verticalCenter
                      iconText: root.showToken ? "󰈉" : "󰈈"
                      bordered: true
                      enabled: root.draftValid
                      foreground: root.fg
                      tooltipText: root.showToken ? "Hide token" : "Show token"
                      onClicked: root.showToken = !root.showToken
                    }
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: "In Home Assistant: Profile → Security → Long-lived access tokens → Create token. Never written to config.json."
                    color: root.fg
                    opacity: 0.56
                    wrapMode: Text.WordWrap
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }
                }
              }

              // Action Buttons Row
              Item {
                width: parent.width
                implicitHeight: actionRow.implicitHeight

                Row {
                  id: actionRow
                  anchors.left: parent.left
                  spacing: Style.space(8)

                  Button {
                    text: root.keyringBusy ? "Saving…" : "Save & Connect"
                    iconText: "󰄬"
                    bordered: true
                    selected: true
                    enabled: root.draftValid && !root.keyringBusy
                    opacity: enabled ? 1 : 0.42
                    foreground: root.fg
                    background: root.bg
                    accent: root.accent
                    onClicked: root.applyConnection()
                  }

                  Button {
                    text: "Remove"
                    bordered: true
                    visible: root.configured
                    foreground: root.urgentColor
                    background: root.bg
                    accent: root.urgentColor
                    onClicked: root.forgetConnection()
                  }
                }

                Button {
                  anchors.right: parent.right
                  visible: root.ready
                  text: "Devices →"
                  bordered: true
                  foreground: root.fg
                  background: root.bg
                  accent: root.accent
                  onClicked: { root.tab = "devices"; root.notice = ""; settingsFlick.contentY = 0 }
                }
              }

              // Live Connection Status & Discovered Hardware Card
              BorderSurface {
                width: parent.width
                visible: root.connStatus.text !== "" || root.fans.length > 0
                implicitHeight: feedbackCol.implicitHeight + Style.space(18)
                radius: Style.cornerRadius
                color: root.connStatus.error
                  ? Util.alpha(root.urgentColor, 0.14)
                  : (root.ready ? Util.alpha(root.accent, 0.10) : Style.normalFillFor(root.fg, root.accent))
                borderSpec: root.connStatus.error
                  ? Border.flat(Util.alpha(root.urgentColor, 0.55), Math.max(1, Style.normalBorderWidth))
                  : (root.ready
                    ? Border.flat(Util.alpha(root.accent, 0.45), Math.max(1, Style.normalBorderWidth))
                    : Border.controlSpec("normal", root.fg, root.accent))

                Column {
                  id: feedbackCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(6)

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    text: root.connStatus.text
                    color: root.connStatus.error ? root.urgentColor : (root.ready ? root.accent : root.fg)
                    opacity: root.connStatus.error || root.ready ? 1.0 : 0.72
                    wrapMode: Text.WordWrap
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                    font.bold: root.ready || root.connStatus.error
                  }

                  Flow {
                    width: parent.width
                    visible: root.ready && root.fans.length > 0
                    spacing: Style.space(6)

                    Repeater {
                      model: root.fans

                      Item {
                        id: fanPillWrap
                        required property var modelData
                        implicitWidth: fanPill.implicitWidth
                        implicitHeight: fanPill.implicitHeight

                        BorderSurface {
                          id: fanPill
                          implicitWidth: fanPillText.implicitWidth + Style.space(14)
                          implicitHeight: fanPillText.implicitHeight + Style.space(6)
                          radius: Style.cornerRadius
                          color: Style.normalFillFor(root.fg, root.accent)
                          borderSpec: Border.controlSpec("normal", root.fg, root.accent)

                          Text {
                            id: fanPillText
                            textFormat: Text.PlainText
                            anchors.centerIn: parent
                            text: "󰈐  " + String(fanPillWrap.modelData.name || fanPillWrap.modelData.entityId || "Dyson")
                            color: root.fg
                            font.family: Style.font.family
                            font.pixelSize: Style.font.caption
                          }
                        }
                      }
                    }
                  }
                }
              }
            }

            // ---------------- Devices & Display Tab ----------------
            Column {
              id: devicesCol
              width: settingsFlick.width
              spacing: Style.space(12)
              visible: root.tab === "devices"

              // Placed Bar Widgets Card
              BorderSurface {
                width: parent.width
                implicitHeight: widgetsCardCol.implicitHeight + Style.space(22)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: widgetsCardCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(8)

                  PanelSectionHeader {
                    width: parent.width
                    text: "Widgets on the bar"
                    foreground: root.fg
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    visible: root.placements.length === 0
                    text: "No Dyson Air widget is on the bar yet. Add one with:\n  omarchy bar put " + root.pluginId
                    color: root.fg
                    opacity: 0.72
                    wrapMode: Text.WordWrap
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    visible: root.placements.length > 1
                    text: "Assign each bar widget to a specific Dyson, or leave on Automatic to follow the first device found."
                    color: root.fg
                    opacity: 0.6
                    wrapMode: Text.WordWrap
                    font.family: Style.font.family
                    font.pixelSize: Style.font.caption
                  }

                  Repeater {
                    model: root.placements

                    Row {
                      id: placementRow
                      required property var modelData
                      width: widgetsCardCol.width
                      spacing: Style.space(10)

                      Text {
                        textFormat: Text.PlainText
                        width: Style.space(104)
                        visible: root.placements.length > 1
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(placementRow.modelData.label || "")
                        color: root.fg
                        opacity: 0.72
                        font.family: Style.font.family
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }

                      Dropdown {
                        width: root.placements.length > 1
                          ? Math.max(0, widgetsCardCol.width - Style.space(114)) : widgetsCardCol.width
                        showLabel: false
                        foreground: root.fg
                        options: root.fanOptions()
                        value: String(placementRow.modelData.fanEntity || "")
                        onChanged: function(v) { root.assignDevice(placementRow.modelData, v) }
                      }
                    }
                  }
                }
              }

              // Bar Display Card with Live Bar Preview
              BorderSurface {
                width: parent.width
                implicitHeight: displayCardCol.implicitHeight + Style.space(22)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: displayCardCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(10)

                  Item {
                    width: parent.width
                    implicitHeight: Math.max(dispHeader.implicitHeight, barPreviewPill.implicitHeight)

                    PanelSectionHeader {
                      id: dispHeader
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      text: "Bar readout"
                      foreground: root.fg
                    }

                    BorderSurface {
                      id: barPreviewPill
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      implicitWidth: barPreviewText.implicitWidth + Style.space(16)
                      implicitHeight: Style.space(24)
                      radius: Style.cornerRadius
                      color: Commons.Color.bar.background
                      borderSpec: Border.controlSpec("normal", root.fg, root.accent)

                      Text {
                        id: barPreviewText
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        text: View.barMetricPreview(root.service ? root.service.config.barMetric : "Fan speed")
                        color: Commons.Color.bar.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                      }
                    }
                  }

                  SegmentedBar {
                    width: parent.width
                    options: ["Fan speed", "PM2.5", "None"]
                    value: root.service ? root.service.config.barMetric : "Fan speed"
                    foreground: root.fg
                    background: root.bg
                    accent: root.accent
                    onChanged: function(v) { root.applyDisplay({ barMetric: v }) }
                  }
                }
              }

              // Polling & Freshness Preferences Card
              BorderSurface {
                width: parent.width
                implicitHeight: prefsCardCol.implicitHeight + Style.space(22)
                radius: root.innerRadius
                color: root.subtleFill
                borderSpec: root.subtleBorder

                Column {
                  id: prefsCardCol
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.leftMargin: Style.space(12)
                  anchors.rightMargin: Style.space(12)
                  spacing: Style.space(10)

                  PanelSectionHeader {
                    width: parent.width
                    text: "Telemetry & freshness"
                    foreground: root.fg
                  }

                  Flow {
                    width: parent.width
                    spacing: Style.space(14)

                    NumberField {
                      label: "Graph window (hours)"
                      foreground: root.fg
                      value: root.service ? root.service.config.historyHours : 24
                      from: 1
                      to: 240
                      stepSize: 1
                      onModified: function(v) { root.applyDisplay({ historyHours: v }) }
                    }

                    NumberField {
                      label: "Closed poll (seconds)"
                      foreground: root.fg
                      value: root.service ? root.service.config.pollSeconds : 10
                      from: 5
                      to: 300
                      stepSize: 5
                      onModified: function(v) { root.applyDisplay({ pollSeconds: v }) }
                    }

                    NumberField {
                      label: "Stale timeout (seconds)"
                      foreground: root.fg
                      value: root.service ? root.service.config.staleSeconds : 300
                      from: 60
                      to: 3600
                      stepSize: 30
                      onModified: function(v) { root.applyDisplay({ staleSeconds: v }) }
                    }
                  }

                  Toggle {
                    width: parent.width
                    label: "Reconnect automatically when stale"
                    description: "Presses the hass-dyson reconnect button at most once every two minutes when Home Assistant loses MQTT updates."
                    checked: root.service ? root.service.config.autoReconnect : true
                    foreground: root.fg
                    onClicked: root.applyDisplay({
                      autoReconnect: !(root.service && root.service.config.autoReconnect)
                    })
                  }
                }
              }

              Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.notice
                visible: root.notice !== ""
                color: root.accent
                wrapMode: Text.WordWrap
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }
        }
      }
    }
  }
}
