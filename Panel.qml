import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// Bar widget: shows the focused monitor's refresh rate; the panel switches
// resolution and refresh rate. A new mode is applied live first and reverts
// on its own unless kept, then "Keep" saves it to ~/.config/hypr/monitors.lua.
Panel {
  id: root
  moduleName: "nibali.display-modes"
  ipcTarget: "nibali.display-modes"

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property int confirmSeconds: 15
  readonly property string persistScript: String(Qt.resolvedUrl("persist-mode.sh")).replace(/^file:\/\//, "")

  property var monitors: []
  property string selectedName: ""
  // Pending change awaiting confirmation: { output, previous, mode }
  property var pending: null
  property int secondsLeft: 0
  property bool justSaved: false

  readonly property var current: {
    for (var i = 0; i < monitors.length; i++)
      if (monitors[i].name === selectedName) return monitors[i]
    for (var j = 0; j < monitors.length; j++)
      if (monitors[j].focused) return monitors[j]
    return monitors.length ? monitors[0] : null
  }

  // ---- parsing ----
  function parseModes(list) {
    var out = []
    if (!Array.isArray(list)) return out
    for (var i = 0; i < list.length && i < 200; i++) {
      var m = /^(\d{2,5})x(\d{2,5})@(\d{1,3}(?:\.\d+)?)Hz$/.exec(String(list[i]))
      if (!m) continue
      out.push({ width: +m[1], height: +m[2], rate: +m[3],
                 mode: m[1] + "x" + m[2] + "@" + m[3] })
    }
    return out
  }

  function parseMonitors(text) {
    var raw = []
    try { raw = JSON.parse(String(text || "[]")) } catch (e) { raw = [] }
    if (!Array.isArray(raw)) raw = []
    var out = []
    for (var i = 0; i < raw.length && i < 16; i++) {
      var r = raw[i]
      if (!r || !/^[A-Za-z0-9_-]{1,32}$/.test(String(r.name))) continue
      out.push({
        name: String(r.name),
        description: String(r.model || r.description || "").slice(0, 60),
        focused: r.focused === true,
        width: Number(r.width) || 0,
        height: Number(r.height) || 0,
        rate: Number(r.refreshRate) || 0,
        scale: Number(r.scale) || 1,
        vrr: r.vrr === true,
        modes: parseModes(r.availableModes)
      })
    }
    return out
  }

  // ---- derived lists for the selected monitor ----
  function resolutions() {
    var m = current
    if (!m) return []
    var seen = {}, out = []
    for (var i = 0; i < m.modes.length; i++) {
      var key = m.modes[i].width + "x" + m.modes[i].height
      if (seen[key]) continue
      seen[key] = true
      out.push({ width: m.modes[i].width, height: m.modes[i].height })
    }
    out.sort(function(a, b) { return b.width * b.height - a.width * a.height || b.width - a.width })
    return out
  }

  function ratesFor(width, height) {
    var m = current
    if (!m) return []
    var out = []
    for (var i = 0; i < m.modes.length; i++) {
      var md = m.modes[i]
      if (md.width === width && md.height === height) out.push(md)
    }
    out.sort(function(a, b) { return b.rate - a.rate })
    // Label: whole number when close to one, unless two rates would collide.
    var labels = out.map(function(md) { return Math.round(md.rate) })
    for (var k = 0; k < out.length; k++) {
      var whole = Math.abs(out[k].rate - labels[k]) < 0.05
      var clash = labels.filter(function(l) { return l === labels[k] }).length > 1
      out[k] = { mode: out[k].mode, rate: out[k].rate,
                 label: (whole && !clash) ? String(labels[k]) : out[k].rate.toFixed(2) }
    }
    return out
  }

  function rateLabel(rate) {
    if (!rate) return ""
    var r = Math.round(rate)
    return Math.abs(rate - r) < 0.05 ? String(r) : rate.toFixed(2)
  }

  function currentModeString(m) {
    if (!m) return ""
    // Pick the advertised mode nearest the live one, so revert is exact.
    var best = null, bestDist = 1e9
    for (var i = 0; i < m.modes.length; i++) {
      var md = m.modes[i]
      if (md.width !== m.width || md.height !== m.height) continue
      var d = Math.abs(md.rate - m.rate)
      if (d < bestDist) { bestDist = d; best = md }
    }
    return best ? best.mode : (m.width + "x" + m.height + "@" + m.rate.toFixed(2))
  }

  // ---- actions ----
  function applyMode(output, mode) {
    if (!/^[A-Za-z0-9_-]+$/.test(output) || !/^\d+x\d+@\d+(\.\d+)?$/.test(mode)) return
    applyProc.command = ["hyprctl", "eval",
      'hl.monitor({ output = "' + output + '", mode = "' + mode + '" })']
    applyProc.running = true
  }

  function chooseMode(mode) {
    var m = current
    if (!m || applyProc.running) return
    var previous = pending && pending.output === m.name ? pending.previous : currentModeString(m)
    if (mode === previous && pending) { revert(); return }
    if (mode === currentModeString(m)) return
    pending = { output: m.name, previous: previous, mode: mode }
    secondsLeft = confirmSeconds
    justSaved = false
    countdown.restart()
    applyMode(m.name, mode)
  }

  function chooseResolution(width, height) {
    var rates = ratesFor(width, height)
    if (rates.length) chooseMode(rates[0].mode)
  }

  function keep() {
    if (!pending) return
    countdown.stop()
    persistProc.command = ["bash", persistScript, pending.output, pending.mode]
    persistProc.running = true
    pending = null
  }

  function revert() {
    if (!pending) return
    countdown.stop()
    var p = pending
    pending = null
    applyMode(p.output, p.previous)
  }

  function refresh() { if (!stateProc.running) stateProc.running = true }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()
  onOpenedChanged: if (opened) { refresh(); justSaved = false }

  Timer {
    interval: root.opened ? 3000 : 10000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Timer {
    id: countdown
    interval: 1000
    repeat: true
    onTriggered: {
      root.secondsLeft = root.secondsLeft - 1
      if (root.secondsLeft <= 0) root.revert()
    }
  }

  Process {
    id: stateProc
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.monitors = root.parseMonitors(text)
    }
  }

  Process {
    id: applyProc
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) refreshSoon.restart()
  }

  Process {
    id: persistProc
    stdout: StdioCollector { waitForEnd: true }
    onExited: function(code) { root.justSaved = code === 0; refreshSoon.restart() }
  }

  Timer { id: refreshSoon; interval: 600; onTriggered: root.refresh() }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰍹"
    labelText: !root.vertical && root.current ? root.rateLabel(root.current.rate) + "Hz" : ""
    slotSize: Style.bar.iconSlot * (labelText !== "" ? 2.6 : 1)
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(600))

    content: PanelKeyCatcher {
      implicitHeight: col.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onActivateRequested: root.keep()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

        Column {
          id: col
          width: scrollArea.availableWidth
          spacing: Style.space(14)

          // ---- Hero ----
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight)

            Text {
              id: heroIcon
              textFormat: Text.PlainText
              text: "󰍹"
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.display
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.space(14)
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                textFormat: Text.PlainText
                text: root.current ? (root.current.description || root.current.name) : strings.t("noMonitor")
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
                width: parent.width
              }

              Text {
                textFormat: Text.PlainText
                visible: root.current !== null
                text: root.current
                  ? strings.t("status").arg(root.current.width).arg(root.current.height)
                      .arg(root.rateLabel(root.current.rate))
                      .arg(Commons.I18n.formatNumber(root.current.scale))
                    + (root.current.vrr ? " · " + strings.t("vrrOn") : "")
                  : ""
                color: Qt.darker(root.bar.foreground, 1.4)
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
                width: parent.width
              }
            }
          }

          // ---- Confirm bar ----
          Column {
            width: parent.width
            spacing: Style.space(8)
            visible: root.pending !== null || root.justSaved

            Text {
              textFormat: Text.PlainText
              width: parent.width
              wrapMode: Text.WordWrap
              text: root.pending
                ? strings.tn("confirm", root.secondsLeft).arg(root.secondsLeft)
                : strings.t("saved")
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.body
            }

            Row {
              spacing: Style.spacing.xs
              visible: root.pending !== null

              Button {
                text: strings.t("keep")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                fontSize: Style.font.caption
                bordered: true
                active: true
                onClicked: root.keep()
              }
              Button {
                text: strings.t("revert")
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
                fontSize: Style.font.caption
                bordered: true
                onClicked: root.revert()
              }
            }
          }

          // ---- Monitor picker (only with several monitors) ----
          PanelSeparator { visible: root.monitors.length > 1; foreground: root.bar.foreground }

          Column {
            width: parent.width
            spacing: Style.space(10)
            visible: root.monitors.length > 1

            PanelSectionHeader {
              text: strings.t("monitor")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Flow {
              width: parent.width
              spacing: Style.spacing.xs
              Repeater {
                model: root.monitors
                Button {
                  required property var modelData
                  text: modelData.name
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  fontSize: Style.font.caption
                  bordered: true
                  active: root.current && root.current.name === modelData.name
                  onClicked: root.selectedName = modelData.name
                }
              }
            }
          }

          // ---- Refresh rate ----
          PanelSeparator { foreground: root.bar.foreground }

          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: strings.t("refreshRate")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Flow {
              width: parent.width
              spacing: Style.spacing.xs
              Repeater {
                model: root.current ? root.ratesFor(root.current.width, root.current.height) : []
                Button {
                  required property var modelData
                  text: modelData.label + " Hz"
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  fontSize: Style.font.caption
                  bordered: true
                  active: root.current && Math.abs(root.current.rate - modelData.rate) < 0.05
                  onClicked: root.chooseMode(modelData.mode)
                }
              }
            }
          }

          // ---- Resolution ----
          PanelSeparator { foreground: root.bar.foreground }

          Column {
            width: parent.width
            spacing: Style.space(10)

            PanelSectionHeader {
              text: strings.t("resolution")
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
            }

            Flow {
              width: parent.width
              spacing: Style.spacing.xs
              Repeater {
                model: root.current ? root.resolutions() : []
                Button {
                  required property var modelData
                  text: modelData.width + "×" + modelData.height
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  fontSize: Style.font.caption
                  bordered: true
                  active: root.current && root.current.width === modelData.width
                          && root.current.height === modelData.height
                  onClicked: root.chooseResolution(modelData.width, modelData.height)
                }
              }
            }
          }

          Item { width: parent.width; height: Style.space(4) }
        }
      }
    }
  }
}
