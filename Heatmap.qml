import QtQuick
import qs.Commons
import qs.Commons as Commons

// Contribution heatmap drawn on one Canvas. `range` is "12m", a year ("2025"),
// or "all" (one block per year, newest first). Columns are weeks, rows Sun..Sat.
Item {
  id: root

  property var counts: []
  property string start: ""          // ISO date of counts[0]; the last entry is today
  property var levels: [1, 2, 3]     // quartile cut-offs from the fetcher
  property string range: "12m"
  property color accent: Commons.Color.accent
  property color fg: Commons.Color.popups.text
  property var hovered: null         // { date, count, x, y } for the tooltip

  readonly property real gap: Style.space(2)
  readonly property real labelW: range === "all" ? Style.space(36) : 0
  readonly property int columns: range === "12m" ? 53 : 54
  readonly property real cell: Math.max(3, Math.min(range === "all" ? Style.space(7) : Infinity, (width - labelW - (columns - 1) * gap) / columns))
  readonly property real blockH: 7 * cell + 6 * gap
  readonly property real blockGap: Style.space(8)
  readonly property var blocks: computeBlocks()

  implicitHeight: blocks.length * blockH + Math.max(0, blocks.length - 1) * blockGap

  function startDate() {
    var p = start.split("-")
    return new Date(Number(p[0]), Number(p[1]) - 1, Number(p[2]))
  }
  function dayAfter(d, n) { return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n) }
  function sunday(d) { return dayAfter(d, -d.getDay()) }

  function computeBlocks() {
    if (!start || !counts || counts.length === 0) return []
    var today = dayAfter(startDate(), counts.length - 1)
    if (range === "12m") return [{ year: 0, first: sunday(dayAfter(today, -364)) }]
    var years = []
    if (range === "all") {
      for (var y = today.getFullYear(); y >= startDate().getFullYear(); y--) years.push(y)
    } else {
      years.push(Number(range))
    }
    return years.map(function(y) { return { year: y, first: sunday(new Date(y, 0, 1)) } })
  }

  function cellAt(b, col, row) {
    var blk = blocks[b]
    if (!blk || col < 0 || col >= columns || row < 0 || row > 6) return null
    var d = dayAfter(blk.first, col * 7 + row)
    if (blk.year && d.getFullYear() !== blk.year) return null
    // Round, not floor: a DST change makes one day 23 or 25 hours long.
    var i = Math.round((d - startDate()) / 86400000)
    if (i < 0 || i >= counts.length) return null
    return { date: d, count: counts[i], today: i === counts.length - 1 }
  }

  function levelOf(n) {
    if (n <= 0) return 0
    for (var i = 0; i < 3; i++) if (n <= levels[i]) return i + 1
    return 4
  }

  function colorFor(level) {
    return level === 0 ? Util.alpha(fg, 0.07) : Util.alpha(accent, [0, 0.3, 0.5, 0.75, 1][level])
  }

  onBlocksChanged: canvas.requestPaint()
  onCellChanged: canvas.requestPaint()
  onLevelsChanged: canvas.requestPaint()
  onAccentChanged: canvas.requestPaint()

  Canvas {
    id: canvas
    anchors.fill: parent
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      var r = Math.max(1, root.cell / 4)
      for (var b = 0; b < root.blocks.length; b++) {
        var y0 = b * (root.blockH + root.blockGap)
        for (var col = 0; col < root.columns; col++) {
          for (var row = 0; row < 7; row++) {
            var c = root.cellAt(b, col, row)
            if (!c) continue
            var x = root.labelW + col * (root.cell + root.gap)
            var y = y0 + row * (root.cell + root.gap)
            ctx.fillStyle = root.colorFor(root.levelOf(c.count))
            ctx.beginPath()
            ctx.roundedRect(x, y, root.cell, root.cell, r, r)
            ctx.fill()
            if (c.today) {
              ctx.strokeStyle = root.fg
              ctx.lineWidth = 1.5
              ctx.stroke()
            }
          }
        }
      }
    }
  }

  Repeater {
    model: root.range === "all" ? root.blocks : []
    Text {
      required property var modelData
      required property int index
      textFormat: Text.PlainText
      text: String(modelData.year)
      y: index * (root.blockH + root.blockGap) + root.blockH / 2 - height / 2
      color: Util.alpha(root.fg, 0.5)
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onExited: root.hovered = null
    onPositionChanged: function(mouse) {
      var stride = root.blockH + root.blockGap
      var b = Math.floor(mouse.y / stride)
      var col = Math.floor((mouse.x - root.labelW) / (root.cell + root.gap))
      var row = Math.floor((mouse.y - b * stride) / (root.cell + root.gap))
      var c = mouse.x < root.labelW ? null : root.cellAt(b, col, row)
      root.hovered = c ? { date: c.date, count: c.count,
                           x: root.labelW + col * (root.cell + root.gap) + root.cell / 2,
                           y: b * stride + row * (root.cell + root.gap) } : null
    }
  }
}
