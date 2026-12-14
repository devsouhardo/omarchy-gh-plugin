import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "souhardo.github-pulse"

  // ---- data -------------------------------------------------------------
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
  property var snapshot: null          // last good fetch
  property string error: ""
  property int now: Math.floor(Date.now() / 1000)
  property bool popupOpen: false
  property bool attentionOpen: false
  property string pollOverride: ""     // set from the card until shell.json catches up

  readonly property var pollChoices: ["5m", "15m", "30m", "1h", "off"]
  readonly property string poll: pollOverride || String(setting("poll", "15m"))
  readonly property int pollMinutes: ({ "5m": 5, "15m": 15, "30m": 30, "1h": 60 })[poll] || 0

  readonly property var cal: snapshot ? snapshot.calendar : null
  readonly property var attention: snapshot ? snapshot.attention : []
  // Unread comments are counted in the card but don't take over the pill.
  readonly property var urgent: attention.filter(function(a) { return a.kind !== "comment" })
  readonly property bool atRisk: !!cal && cal.today === 0 && cal.streak > 0 && new Date(now * 1000).getHours() >= 20

  function refresh() {
    if (!fetchProc.running) fetchProc.running = true
  }

  function ingest(raw) {
    try {
      var d = JSON.parse(String(raw || "").trim())
      if (d.ok) { snapshot = d; error = "" } else { error = String(d.error || "fetch failed").slice(0, 200) }
    } catch (e) {
      error = "gh-pulse returned no data"
    }
  }

  function openUrl(url) {
    url = String(url || "")
    if (url.indexOf("https://github.com/") === 0) Util.execArgv(["xdg-open", url])
    close()
  }

  function openInT3(repo) {
    if (/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(String(repo))) Util.execArgv([pluginDir + "gh-pulse", "open-t3", repo])
    close()
  }

  // Hide right away; gh-pulse remembers it and marks GitHub notifications read.
  function markRead(items) {
    var keys = items.map(function(a) { return String(a.key || "") }).filter(function(k) { return k !== "" })
    if (!snapshot || keys.length === 0) return
    Util.execArgv([pluginDir + "gh-pulse", "read"].concat(keys))
    var s = Object.assign({}, snapshot)
    s.attention = snapshot.attention.filter(function(a) { return keys.indexOf(a.key) < 0 })
    snapshot = s
  }

  function cyclePoll() {
    var next = pollChoices[(pollChoices.indexOf(poll) + 1) % pollChoices.length]
    pollOverride = next
    Util.execArgv(["omarchy", "bar", "set", moduleName, "poll", next])
  }

  // Shape the bar's summon/hide/toggle routing expects, so a hotkey can run
  // `omarchy-shell shell toggle souhardo.github-pulse`.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true }
  function close() { popupOpen = false }

  function ago(ts) {
    var s = Math.max(0, now - ts)
    if (s < 60) return strings.t("ago.now")
    if (s < 3600) return strings.t("ago.m").arg(Math.floor(s / 60))
    if (s < 86400) return strings.t("ago.h").arg(Math.floor(s / 3600))
    if (s < 86400 * 30) return strings.t("ago.d").arg(Math.floor(s / 86400))
    if (s < 86400 * 365) return strings.t("ago.mo").arg(Math.floor(s / 86400 / 30))
    return strings.t("ago.y").arg(Math.floor(s / 86400 / 365))
  }

  function kindColor(kind) {
    if (kind === "ci") return Commons.Color.urgent
    if (kind === "changes") return Commons.Color.warning
    if (kind === "comment" || kind === "quiet") return Util.alpha(Commons.Color.popups.text, 0.5)
    return Commons.Color.accent
  }

  function kindGlyph(kind) {
    return ({ review: "\u{F06D0}", ci: "\u{F0159}", changes: "\u{F05D6}", mention: "\u{F0065}", comment: "\u{F0189}" })[kind] || "\u{F02A4}"
  }

  function shortRepo(name) {
    var n = String(name).split("/")[1] || name
    return n.length > 22 ? n.slice(0, 21) + "…" : n
  }

  // One line of plain words per repo, most urgent first; [kind, text] pairs.
  function repoStatus(r) {
    var out = []
    if (r.reviews > 0) out.push(["review", strings.tn("status.review", r.reviews).arg(r.reviews)])
    if (r.ciFailing.length > 0) out.push(["ci", strings.t("status.ciPr").arg(r.ciFailing[0])])
    else if (r.mainCi === "failure" || r.mainCi === "error") out.push(["ci", strings.t("status.ciMain")])
    if (r.changes.length > 0) out.push(["changes", strings.t("status.changes").arg(r.changes[0])])
    if (r.comments > 0) out.push(["comment", strings.tn("status.comments", r.comments).arg(r.comments)])
    if (out.length < 2 && r.prs > 0) out.push(["quiet", strings.tn("status.prs", r.prs).arg(r.prs)])
    if (out.length < 2 && r.issues > 0) out.push(["quiet", strings.tn("status.issues", r.issues).arg(r.issues)])
    if (out.length === 0) out.push(["quiet", ""])
    return out.slice(0, 2)
  }

  function breakdown() {
    var order = ["review", "ci", "changes", "mention", "comment"], n = {}, parts = []
    var items = urgent.length ? urgent : attention
    items.forEach(function(a) { n[a.kind] = (n[a.kind] || 0) + 1 })
    order.forEach(function(k) { if (n[k]) parts.push(strings.tn("count." + k, n[k]).arg(n[k])) })
    return parts.join(" · ")
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: fetchProc
    command: [root.pluginDir + "gh-pulse", "fetch"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.ingest(text)
    }
  }

  // ponytail: each monitor's bar polls on its own; share via a service plugin if that ever matters.
  Timer {
    interval: Math.max(1, root.pollMinutes) * 60000
    running: root.pollMinutes > 0
    repeat: true
    onTriggered: root.refresh()
  }

  // Minute tick for "2m ago" and the 8pm streak check; starts no process.
  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: root.now = Math.floor(Date.now() / 1000)
  }

  Component.onCompleted: refresh()
  onPopupOpenChanged: {
    if (!popupOpen) { attentionOpen = false; return }
    now = Math.floor(Date.now() / 1000)
    if (!snapshot || now - snapshot.fetchedAt > 60) refresh()
  }

  // ---- the pill ---------------------------------------------------------
  readonly property string pillKind: urgent.length > 0 ? urgent[0].kind : (atRisk ? "risk" : "")
  readonly property color pillTint: pillKind === "risk" ? Commons.Color.warning : (pillKind ? kindColor(pillKind) : Commons.Color.foreground)
  // Glyph + one number: today's count, the urgent count, or the streak at risk.
  readonly property string pillText: {
    if (vertical) return ""
    if (!cal) return error ? "!" : ""
    if (urgent.length > 0) return String(urgent.length)
    if (atRisk) return String(cal.streak)
    return Commons.I18n.formatNumber(cal.today)
  }

  implicitWidth: vertical ? barSize : pill.width + Style.space(6)
  implicitHeight: vertical ? pill.height + Style.space(6) : barSize

  Rectangle {
    id: pill
    anchors.centerIn: parent
    height: Math.round(root.barSize * 0.62)
    width: root.vertical || !pillLabel.visible ? height : pillRow.implicitWidth + Style.space(14)
    radius: height / 2
    color: root.pillKind && root.pillKind !== "risk"
      ? Util.alpha(root.pillTint, pillMouse.containsMouse ? 0.26 : 0.18)
      : Util.alpha(Commons.Color.foreground, pillMouse.containsMouse ? 0.12 : 0.07)
    border.width: root.pillKind === "risk" ? 1 : 0
    border.color: root.pillTint
    scale: pillMouse.pressed ? 0.96 : 1

    Behavior on color { ColorAnimation { duration: Style.duration(180) } }
    Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: Style.space(4)
      Text {
        textFormat: Text.PlainText
        text: root.pillKind && root.pillKind !== "risk" ? root.kindGlyph(root.pillKind) : (root.pillKind === "risk" ? "\u{F0238}" : "\u{F02A4}")
        color: root.pillKind ? root.pillTint : Commons.Color.accent
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
        anchors.verticalCenter: parent.verticalCenter
        opacity: root.error && !root.cal ? 0.45 : 1
      }
      Text {
        id: pillLabel
        visible: text !== ""
        textFormat: Text.PlainText
        text: root.pillText
        color: root.pillKind ? root.pillTint : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.bodySmall
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    MouseArea {
      id: pillMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      onClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton) root.popupOpen = !root.popupOpen
        else if (mouse.button === Qt.MiddleButton) root.refresh()
        else root.openUrl("https://github.com/notifications")
      }
    }
  }

  // ---- the card ---------------------------------------------------------
  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Chip: Rectangle {
    id: chip
    property string label: ""
    property bool on: false
    property color tint: Commons.Color.popups.text
    readonly property alias hovered: chipMouse.containsMouse
    signal clicked()
    implicitWidth: chipText.implicitWidth + Style.space(14)
    implicitHeight: chipText.implicitHeight + Style.space(4)
    radius: Style.space(5)
    color: on ? Util.alpha(Commons.Color.accent, 0.2) : Util.alpha(tint, chipMouse.containsMouse ? 0.14 : 0.07)
    Text {
      id: chipText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: chip.label
      color: chip.on ? Commons.Color.accent : chip.tint
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
    MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
  }

  // A stat tile: caption, number, a small chart (its children), note.
  component Tile: Item {
    id: tile
    property string caption: ""
    property int value: 0
    property string note: ""
    property bool highlight: false
    default property alias chart: chartSlot.data
    width: tiles.tileWidth
    height: tileCol.implicitHeight
    Rectangle {
      visible: !tile.highlight
      x: -tiles.spacing / 2
      width: 1
      height: parent.height
      color: Util.alpha(Commons.Color.popups.text, 0.1)
    }
    Column {
      id: tileCol
      width: parent.width
      spacing: Style.space(4)
      Label { width: parent.width; text: tile.caption; color: Util.alpha(Commons.Color.popups.text, 0.65); font.pixelSize: Style.font.caption }
      Label {
        width: parent.width
        text: Commons.I18n.formatNumber(tile.value)
        color: tile.highlight ? Commons.Color.accent : Commons.Color.popups.text
        font.pixelSize: Style.font.display
        font.bold: true
        height: Style.font.display * 1.25
        verticalAlignment: Text.AlignBottom
      }
      Item { id: chartSlot; width: parent.width; height: Style.space(22) }
      Label { width: parent.width; text: tile.note; color: Util.alpha(Commons.Color.popups.text, 0.65); font.pixelSize: Style.font.caption }
    }
  }

  // Thin progress bar, fill capped at 100%.
  component Bar: Item {
    property real fraction: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    Rectangle {
      id: track
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width; height: Style.space(4); radius: height / 2
      color: Util.alpha(Commons.Color.popups.text, 0.1)
      Rectangle { width: parent.width * Math.max(0, Math.min(1, parent.parent.fraction)); height: parent.height; radius: parent.radius; color: Commons.Color.accent }
    }
  }

  component Divider: Rectangle {
    width: parent ? parent.width : 0
    height: 1
    color: Util.alpha(Commons.Color.popups.text, 0.08)
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(390))
    contentHeight: popup.fittedContentHeight(card.implicitHeight)

    // Keep desktop text from showing through the compact rows.
    Rectangle {
      anchors.fill: parent
      anchors.margins: -popup.padding
      radius: Style.cornerRadius
      color: Util.alpha(Commons.Color.popups.background, 1)
    }

    // Scrolls only when the card is taller than the screen (expanded list).
    Flickable {
      anchors.fill: parent
      contentHeight: card.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

    Column {
      id: card
      width: parent.width
      spacing: Style.space(12)

      Item {
        width: parent.width
        height: heading.implicitHeight
        Label { id: heading; text: "\u{F02A4}  GitHub Pulse"; font.bold: true }
        Label {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: new Date(root.now * 1000).toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd, MMM d")
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.pixelSize: Style.font.caption
        }
      }

      // Today / this week / this month
      Row {
        id: tiles
        width: parent.width
        spacing: Style.space(20)
        visible: !!root.cal
        readonly property real tileWidth: (width - spacing * 2) / 3

        Tile {
          caption: strings.t("tile.today")
          value: root.cal ? root.cal.today : 0
          highlight: true
          note: root.cal ? strings.t("tile.avg").arg(Commons.I18n.formatNumber(Math.round(root.cal.avg30))) : ""
          Bar { fraction: root.cal && root.cal.avg30 > 0 ? root.cal.today / root.cal.avg30 : (root.cal && root.cal.today > 0 ? 1 : 0) }
        }

        Tile {
          id: weekTile
          caption: strings.t("tile.week")
          value: root.cal ? root.cal.week : 0
          readonly property var days: root.cal ? root.cal.weekDays : []
          readonly property int peak: Math.max.apply(null, [1].concat(days.map(function(d) { return d.count || 0 })))
          Row {
            id: weekBars
            width: parent.width
            spacing: Style.space(3)
            readonly property real barWidth: (width - spacing * 6) / 7
            Repeater {
              model: weekTile.days
              Column {
                id: dayCol
                required property var modelData
                required property int index
                readonly property bool future: modelData.count === null
                readonly property bool isToday: !future && (index === 6 || weekTile.days[index + 1].count === null)
                width: weekBars.barWidth
                spacing: Style.space(2)
                Item {
                  width: parent.width
                  height: Style.space(22)
                  Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width
                    radius: Style.space(2)
                    height: dayCol.future || !dayCol.modelData.count ? Style.space(2)
                      : Math.max(Style.space(3), parent.height * dayCol.modelData.count / weekTile.peak)
                    color: dayCol.future ? Util.alpha(Commons.Color.popups.text, 0.08)
                      : !dayCol.modelData.count ? Util.alpha(Commons.Color.popups.text, 0.25)
                      : dayCol.isToday ? Commons.Color.popups.text : Commons.Color.accent
                  }
                  MouseArea { id: dayMouse; anchors.fill: parent; hoverEnabled: true }
                  Rectangle {
                    visible: dayMouse.containsMouse && !dayCol.future
                    z: 2
                    color: Commons.Color.tooltip.background
                    border.width: 1
                    border.color: Util.alpha(Commons.Color.tooltip.border, 0.25)
                    radius: Style.space(6)
                    width: tipText.implicitWidth + Style.space(14)
                    height: tipText.implicitHeight + Style.space(8)
                    x: (parent.width - width) / 2
                    y: -height - Style.space(4)
                    Text {
                      id: tipText
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: dayCol.future ? "" : strings.tn("tip.count", dayCol.modelData.count)
                        .arg(new Date(dayCol.modelData.date + "T00:00:00").toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd, MMM d"))
                        .arg(Commons.I18n.formatNumber(dayCol.modelData.count))
                      color: Commons.Color.tooltip.text
                      font.family: Style.font.family
                      font.pixelSize: Style.font.caption
                    }
                  }
                }
                Label {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  text: new Date(dayCol.modelData.date + "T00:00:00").toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd").charAt(0)
                  color: Util.alpha(Commons.Color.popups.text, dayCol.isToday ? 0.8 : 0.4)
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideNone
                }
              }
            }
          }
        }

        Tile {
          caption: strings.t("tile.month")
          value: root.cal ? root.cal.month : 0
          readonly property string lastName: root.cal ? new Date(root.cal.lastMonthStart + "T00:00:00").toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "MMM") : ""
          note: !root.cal ? "" : root.cal.lastMonth > 0
            ? strings.t("tile.ofLast").arg(Math.round(100 * root.cal.month / root.cal.lastMonth)).arg(lastName).arg(Commons.I18n.formatNumber(root.cal.lastMonth))
            : strings.t("tile.noLast").arg(lastName)
          Bar { fraction: root.cal && root.cal.lastMonth > 0 ? root.cal.month / root.cal.lastMonth : (root.cal && root.cal.month > 0 ? 1 : 0) }
        }
      }

      Item {
        width: parent.width
        height: streak.implicitHeight
        Label {
          id: streak
          width: parent.width - best.width
          text: root.cal ? "↗ " + strings.t("streak").arg(Commons.I18n.formatNumber(root.cal.streak))
            : (root.error ? root.error : strings.t("loading"))
          color: root.error && !root.cal ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.7)
          font.pixelSize: Style.font.caption
        }
        Label {
          id: best
          anchors.right: parent.right
          text: root.cal ? strings.tn("best", root.cal.best).arg(Commons.I18n.formatNumber(root.cal.best)) : ""
          color: Util.alpha(Commons.Color.popups.text, 0.65)
          font.pixelSize: Style.font.caption
        }
      }

      // Needs you: one calm line, expands in place
      Column {
        width: parent.width
        spacing: Style.space(2)
        visible: root.attention.length > 0

        Rectangle {
          width: parent.width
          height: attnRow.implicitHeight + Style.space(14)
          radius: Style.space(8)
          color: Util.alpha(root.urgent.length > 0 ? Commons.Color.warning : Commons.Color.popups.text, attnMouse.containsMouse ? 0.12 : 0.06)
          Row {
            id: attnRow
            anchors.verticalCenter: parent.verticalCenter
            x: Style.space(10)
            spacing: Style.space(8)
            Label {
              text: "● " + (root.urgent.length > 0
                ? strings.tn("attention.title", root.urgent.length).arg(root.urgent.length)
                : strings.t("attention.onlyComments"))
              color: root.urgent.length > 0 ? Commons.Color.warning : Util.alpha(Commons.Color.popups.text, 0.6)
            }
          }
          Label {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(28)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - attnRow.implicitWidth - Style.space(40))
            text: root.breakdown()
            color: Util.alpha(Commons.Color.popups.text, 0.5)
            font.pixelSize: Style.font.caption
            horizontalAlignment: Text.AlignRight
          }
          Label {
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            text: root.attentionOpen ? "\u{F0140}" : "\u{F0142}"
            font.pixelSize: Style.font.caption
          }
          MouseArea { id: attnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.attentionOpen = !root.attentionOpen }
        }

        Repeater {
          model: root.attentionOpen ? root.attention.slice(0, 8) : []
          Rectangle {
            id: item
            required property var modelData
            width: card.width
            height: Style.space(28)
            radius: Style.space(6)
            color: itemMouse.containsMouse ? Util.alpha(Commons.Color.popups.text, 0.06) : "transparent"
            MouseArea { id: itemMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openUrl(item.modelData.url) }
            Row {
              anchors.verticalCenter: parent.verticalCenter
              x: Style.space(8)
              spacing: Style.space(8)
              Label { text: root.kindGlyph(item.modelData.kind); color: root.kindColor(item.modelData.kind); anchors.verticalCenter: parent.verticalCenter }
              Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, item.width - itemActions.width - Style.space(44))
                text: root.shortRepo(item.modelData.repo) + (item.modelData.number ? " #" + item.modelData.number : "") + "  " + item.modelData.title
                font.pixelSize: Style.font.bodySmall
              }
            }
            Row {
              id: itemActions
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              Chip { id: itemRead; label: strings.t("action.read"); anchors.verticalCenter: parent.verticalCenter; onClicked: root.markRead([item.modelData]) }
              Chip { id: itemT3; visible: itemMouse.containsMouse || itemRead.hovered || itemT3.hovered; label: "T3"; anchors.verticalCenter: parent.verticalCenter; onClicked: root.openInT3(item.modelData.repo) }
              Label { text: root.ago(item.modelData.time); color: Util.alpha(Commons.Color.popups.text, 0.4); font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
            }
          }
        }

        Chip {
          visible: root.attentionOpen
          x: Style.space(8)
          label: "\u{F012C} " + strings.t("action.readAll")
          onClicked: root.markRead(root.attention)
        }

        Label {
          visible: root.attentionOpen && root.attention.length > 8
          x: Style.space(8)
          text: strings.t("attention.more").arg(root.attention.length - 8)
          color: Commons.Color.accent
          font.pixelSize: Style.font.caption
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openUrl("https://github.com/notifications") }
        }
      }

      // Recent repos
      Column {
        width: parent.width
        spacing: Style.space(2)
        visible: !!root.snapshot

        Label {
          text: strings.t("repos.title")
          color: Util.alpha(Commons.Color.popups.text, 0.6)
          font.pixelSize: Style.font.caption
          font.capitalization: Font.AllUppercase
          font.letterSpacing: 0.8
          bottomPadding: Style.space(4)
        }

        Repeater {
          model: root.snapshot ? root.snapshot.repos : []
          Rectangle {
            id: repoRow
            required property var modelData
            readonly property var status: root.repoStatus(modelData)
            readonly property bool hot: rowMouse.containsMouse || openChip.hovered || t3Chip.hovered
            width: card.width
            height: Style.space(34)
            radius: Style.space(8)
            color: hot ? Util.alpha(Commons.Color.popups.text, 0.06) : "transparent"
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            MouseArea { id: rowMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openUrl(repoRow.modelData.url) }

            Rectangle {
              x: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(7); height: width; radius: width / 2
              color: repoRow.status[0][0] === "quiet" ? Util.alpha(Commons.Color.popups.text, 0.2) : root.kindColor(repoRow.status[0][0])
            }
            Label {
              x: Style.space(24)
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(0, summary.x - x - Style.space(8))
              text: repoRow.hot ? repoRow.modelData.name : repoRow.modelData.name.split("/").pop()
              font.pixelSize: Style.font.bodySmall
            }
            Label {
              id: summary
              anchors.right: actions.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              width: repoRow.hot ? 0 : Math.min(implicitWidth, parent.width * 0.42)
              visible: !repoRow.hot
              text: repoRow.status.map(function(pair) { return pair[1] }).join(" · ")
              color: root.kindColor(repoRow.status[0][0])
              font.pixelSize: Style.font.caption
            }
            Divider { anchors.bottom: parent.bottom }
            Row {
              id: actions
              anchors.right: parent.right
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)
              Chip { id: openChip; visible: repoRow.hot; label: strings.t("action.open"); anchors.verticalCenter: parent.verticalCenter; onClicked: root.openUrl(repoRow.modelData.url) }
              Chip { id: t3Chip; visible: repoRow.hot; label: "T3"; anchors.verticalCenter: parent.verticalCenter; onClicked: root.openInT3(repoRow.modelData.name) }
              Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(30)
                horizontalAlignment: Text.AlignRight
                text: root.ago(repoRow.modelData.time)
                color: Util.alpha(Commons.Color.popups.text, 0.4)
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }

      // Footer: sync state, refresh, poll interval (saved to shell.json)
      Item {
        width: parent.width
        height: footRow.implicitHeight
        Label {
          anchors.verticalCenter: parent.verticalCenter
          text: fetchProc.running ? strings.t("foot.syncing")
            : root.snapshot ? strings.t("foot.synced").arg(root.ago(root.snapshot.fetchedAt)) + (root.error ? "  ·  " + root.error : "") : ""
          color: root.error && root.snapshot ? Commons.Color.urgent : Util.alpha(Commons.Color.popups.text, 0.4)
          font.pixelSize: Style.font.caption
          width: parent.width - footRow.implicitWidth - Style.space(12)
        }
        Row {
          id: footRow
          anchors.right: parent.right
          spacing: Style.space(4)
          Chip { label: "\u{F0450} " + strings.t("foot.refresh"); onClicked: root.refresh() }
          Chip { label: "\u{F0150} " + (root.pollMinutes > 0 ? strings.t("foot.every").arg(root.poll) : strings.t("foot.manual")); onClicked: root.cyclePoll() }
        }
      }
    }
    }
  }
}
