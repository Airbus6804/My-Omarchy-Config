import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bell in the bar that opens the notification history as a scrollable list.
// The omarchy.notifications service owns the data: it writes what is on
// screen to live.json and what has closed to history.json (last 24 hours),
// and Do Not Disturb to quiet.json. This widget only reads those files.
Panel {
  id: root
  moduleName: "alessio.notifications"
  ipcTarget: "alessio.notifications"

  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omarchy/notifications"
  readonly property int retentionSeconds: 24 * 3600
  readonly property int maxEntries: 100

  property var historyRows: []
  property var liveRows: []
  property bool doNotDisturb: false
  // Bumped every minute so the "5 min ago" labels stay current.
  property real now: Date.now() / 1000

  readonly property var entries: {
    var cutoff = now - retentionSeconds
    var live = liveRows.slice().reverse()   // live.json is oldest first
    var seen = {}
    var out = []
    var all = live.concat(historyRows)       // history.json is newest first
    for (var i = 0; i < all.length && out.length < maxEntries; i++) {
      var row = all[i]
      if (!row || seen[row.key]) continue
      seen[row.key] = true
      if (Number(row.ts || 0) < cutoff && Number(row.closed_ts || 0) < cutoff) continue
      out.push(row)
    }
    return out
  }

  function parseList(text) {
    try {
      var data = JSON.parse(String(text || "[]"))
      return Array.isArray(data) ? data : []
    } catch (e) {
      return []
    }
  }

  function parseQuiet(text) {
    try { return JSON.parse(String(text || "{}")).dnd === true } catch (e) { return false }
  }

  function ago(ts) {
    var diff = Math.max(0, now - Number(ts || 0))
    if (diff < 60) return "now"
    if (diff < 3600) return Math.floor(diff / 60) + " min ago"
    if (diff < 86400) return Math.floor(diff / 3600) + " h ago"
    return Qt.formatDateTime(new Date(Number(ts) * 1000), "d MMM HH:mm")
  }

  function oneLine(text) {
    return String(text || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim()
  }

  function iconFor(row) {
    var names = [row.appIcon, row.source, row.app]
    for (var i = 0; i < names.length; i++) {
      var name = String(names[i] || "")
      if (!name) continue
      if (name.charAt(0) === "/") return "file://" + name
      var candidates = [name, name.toLowerCase().replace(/[^a-z0-9._-]+/g, "-")]
      for (var c = 0; c < candidates.length; c++) {
        if (!/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,255}$/.test(candidates[c])) continue
        var path = Quickshell.iconPath(candidates[c], true)
        if (path) return path
      }
    }
    return ""
  }

  function runIpc(method) {
    actionProc.command = ["omarchy-shell", "-q", "notifications", method]
    actionProc.running = true
  }

  function openLink(row) {
    var link = String(row.link || "")
    if (!/^https?:\/\//i.test(link)) return
    Quickshell.execDetached(["xdg-open", link])
    root.close()
  }

  FileView {
    path: root.stateDir + "/history.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.historyRows = root.parseList(text())
    onLoadFailed: root.historyRows = []
  }

  FileView {
    path: root.stateDir + "/live.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.liveRows = root.parseList(text())
    onLoadFailed: root.liveRows = []
  }

  FileView {
    path: root.stateDir + "/quiet.json"
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.doNotDisturb = root.parseQuiet(text())
    onLoadFailed: root.doNotDisturb = false
  }

  Process { id: actionProc }

  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: root.now = Date.now() / 1000
  }

  onOpenedChanged: if (opened) now = Date.now() / 1000

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-md-bell / nf-md-bell_off
    text: root.doNotDisturb ? "\u{F009B}" : "\u{F009A}"
    tooltipText: root.setting("tooltip", "Notifications\n\nLeft: list · Right: Do Not Disturb")
    onPressed: function(b) {
      if (b === Qt.RightButton) root.runIpc("toggleDnd")
      else root.toggle()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: PanelKeyCatcher {
      anchors.fill: parent
      implicitHeight: column.implicitHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onMoveRequested: function(dx, dy) { if (dy !== 0) list.flick(0, -dy * 800) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(10)

        // ---------- Header: title · count · actions ----------
        Item {
          width: parent.width
          implicitHeight: Math.max(titleCol.implicitHeight, actions.implicitHeight)

          Column {
            id: titleCol
            anchors.left: parent.left
            anchors.right: actions.left
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              text: "Notifications"
              textFormat: Text.PlainText
              color: root.bar.foreground
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.title
              font.bold: true
            }

            Text {
              text: (root.doNotDisturb ? "DO NOT DISTURB · " : "")
                    + (root.entries.length === 1 ? "1 IN THE LAST 24H" : root.entries.length + " IN THE LAST 24H")
              textFormat: Text.PlainText
              color: Qt.darker(root.bar.foreground, 1.4)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 1.2
            }
          }

          Row {
            id: actions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)

            PanelActionButton {
              iconText: root.doNotDisturb ? "\u{F009B}" : "\u{F009A}"
              tooltipText: root.doNotDisturb ? "Turn off Do Not Disturb" : "Turn on Do Not Disturb"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.runIpc("toggleDnd")
            }

            PanelActionButton {
              iconText: "\u{F045A}"   // nf-md-notification_clear_all
              tooltipText: "Dismiss the cards on screen"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              onClicked: root.runIpc("dismissAll")
            }
          }
        }

        PanelSeparator { foreground: root.bar.foreground }

        Text {
          visible: root.entries.length === 0
          width: parent.width
          topPadding: Style.space(12)
          bottomPadding: Style.space(12)
          horizontalAlignment: Text.AlignHCenter
          text: "No notifications in the last 24 hours"
          textFormat: Text.PlainText
          color: root.bar.foreground
          opacity: 0.6
          font.family: root.bar.fontFamily
          font.pixelSize: Style.font.bodySmall
        }

        ListView {
          id: list
          visible: root.entries.length > 0
          width: parent.width
          height: Math.min(contentHeight, Style.space(460))
          spacing: Style.space(4)
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height
          model: root.entries

          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          delegate: Rectangle {
            id: card
            required property var modelData
            readonly property string iconSource: root.iconFor(modelData)
            readonly property bool hasLink: /^https?:\/\//i.test(String(modelData.link || ""))
            readonly property bool urgent: Number(modelData.urgency) === 2

            width: ListView.view.width - (list.ScrollBar.vertical.visible ? Style.space(8) : 0)
            implicitHeight: row.implicitHeight + Style.space(16)
            radius: Style.cornerRadius
            color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b,
                           hover.hovered && hasLink ? 0.12 : 0.06)
            border.width: urgent ? 1 : 0
            border.color: root.bar.urgent || root.bar.foreground

            HoverHandler { id: hover; cursorShape: card.hasLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
            TapHandler { enabled: card.hasLink; onTapped: root.openLink(card.modelData) }

            Row {
              id: row
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(8)
              spacing: Style.space(10)

              Item {
                width: Style.space(28)
                height: Style.space(28)

                Image {
                  id: appIcon
                  anchors.fill: parent
                  source: card.iconSource
                  sourceSize.width: width * 2
                  sourceSize.height: height * 2
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  visible: status === Image.Ready
                }

                Text {
                  anchors.centerIn: parent
                  visible: !appIcon.visible
                  text: card.modelData.glyph || "\u{F009A}"
                  textFormat: Text.PlainText
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.iconLarge
                }
              }

              Column {
                width: row.width - Style.space(28) - row.spacing
                spacing: Style.space(2)

                Item {
                  width: parent.width
                  implicitHeight: Math.max(appName.implicitHeight, when.implicitHeight)

                  Text {
                    id: appName
                    anchors.left: parent.left
                    anchors.right: when.left
                    anchors.rightMargin: Style.space(8)
                    text: String(card.modelData.app || card.modelData.source || "").toUpperCase()
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.bar.foreground
                    opacity: 0.6
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    font.letterSpacing: 1
                  }

                  Text {
                    id: when
                    anchors.right: parent.right
                    text: root.ago(card.modelData.ts)
                    textFormat: Text.PlainText
                    color: root.bar.foreground
                    opacity: 0.6
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                Text {
                  width: parent.width
                  visible: text !== ""
                  text: root.oneLine(card.modelData.summary)
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                  color: root.bar.foreground
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: true
                }

                Text {
                  width: parent.width
                  visible: text !== ""
                  text: root.oneLine(card.modelData.body)
                  textFormat: Text.PlainText
                  wrapMode: Text.Wrap
                  maximumLineCount: 3
                  elide: Text.ElideRight
                  color: root.bar.foreground
                  opacity: 0.8
                  font.family: root.bar.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }
        }
      }
    }
  }
}
