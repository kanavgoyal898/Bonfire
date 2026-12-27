// The dashboard's layout. Everything here is pure; the terminal is handled elsewhere.

import Foundation

struct Span: Equatable {
  let style: String
  let text: String
  init(_ style: String, _ text: String) {
    self.style = style
    self.text = text
  }
}

typealias Line = [Span]

/// 256-color codes with enough contrast on both light and dark terminals; paler shades vanish
/// on white. Text keeps the terminal's own color, so it is readable everywhere.
enum Style {
  static let violet = "38;5;98"
  static let blue = "38;5;68"
  static let teal = "38;5;30"
  static let green = "38;5;64"
  static let yellow = "38;5;136"
  static let orange = "38;5;166"
  static let red = "38;5;167"
  static let gray = "38;5;244"
  static let plain = "0"
  static let bold = "1"
  /// The colors of the chip, and with it of the graph, from cool to hot.
  static let heatScale = [blue, teal, green, yellow, orange, red]

  static func heat(chip: Double) -> String {
    let share = min(1, max(0, (chip - coolChipC) / (hotChipC - coolChipC)))
    return heatScale[Int((share * Double(heatScale.count - 1)).rounded())]
  }
}

/// An M3 Pro's chip is at about 45 C when idle and just under 75 C at full effort.
private let coolChipC = 45.0
private let hotChipC = 75.0
private let blocks = Array(" ▁▂▃▄▅▆▇█")
private let steps = blocks.count - 1
/// A flat line should look flat, so the graph never zooms in further than this.
private let smallestSpanC = 1.0
private let targetLabel = Array("target ")
private let largestGraphRows = 8
private let smallestGraphRows = 2
/// Empty rows around the dashboard, if they leave the graph at least this high.
private let air = 2
private let airyGraphRows = 4
private let widestContent = 72
private let margin = 2
/// Three values side by side need this much room; below it they are stacked.
private let narrowestColumns = 36
private let columnsPerRow = 3
private let dot = "●"

func fixed(_ value: Double) -> String { String(format: "%.1f", value) }
private func percent(_ effort: Double) -> String { String(format: "%.0f%%", effort * 100) }
/// A number in its shortest form: 35, 36.5 or inf.
func short(_ value: Double) -> String { String(format: "%g", value) }

private let noLimit = "no limit"

func formatLeft(_ seconds: Double) -> String {
  // Longer than an Int can hold is as good as endless.
  guard let total = Int(exactly: seconds.rounded(.toNearestOrEven)) else { return noLimit }
  let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
  return hours > 0
    ? "\(hours)" + String(format: ":%02d:%02d", minutes, rest)
    : String(format: "%d:%02d", minutes, rest)
}

func describe(_ status: Status) -> String {
  let time = formatLeft(status.secondsLeft)
  return String(
    format: "case %5.1f C   chip %5.1f C   effort %3.0f%%   %@",
    status.reading.case, status.reading.chip, status.effort * 100,
    time == noLimit ? "no time limit" : "left \(time)")
}

/// What a session achieved.
func summary(from first: Double, to last: Double, seconds: Double) -> String {
  "Case \(fixed(first)) C -> \(fixed(last)) C in \(formatLeft(seconds))"
}

/// Draw values as columns over the whole width, oldest on the left, with a line at the target.
func graph(_ values: [Double], width: Int, rows: Int, target: Double = .infinity) -> [String] {
  let newest = values.count - 1
  let columns = (0..<width).map { values[$0 * newest / max(1, width - 1)] }
  var (low, high) = (columns.min() ?? 0, columns.max() ?? 0)
  if target.isFinite { (low, high) = (min(low, target), max(high, target)) }
  let span = max(high - low, smallestSpanC)
  func height(_ value: Double) -> Int {
    max(1, Int(((value - low) / span * Double(rows * steps)).rounded(.toNearestOrEven)))
  }
  let heights = columns.map(height)
  let targetRow = target.isFinite ? (height(target) - 1) / steps : nil
  return (0..<rows).reversed().map { row in
    let line = heights.map { blocks[min(steps, max(0, $0 - row * steps))] }
    guard row == targetRow else { return String(line) }
    return String(
      line.enumerated().map { column, block in
        if column < targetLabel.count { return targetLabel[column] }
        // The tops of the columns stay; the line runs through the rest.
        let continues = heights[column] > (row + 1) * steps
        return block == blocks.first || continues ? "─" : block
      })
  }
}

private func plain(_ text: String) -> Line { [Span(Style.plain, text)] }

/// Join parts with dots in between, on as few lines as fit, with about as many parts on each.
func wrapped(_ parts: [String], room: Int) -> [String] {
  for lines in 1...max(1, parts.count) {
    let each = max(1, (parts.count + lines - 1) / lines)
    let text = stride(from: 0, to: parts.count, by: each).map {
      parts[$0..<min($0 + each, parts.count)].joined(separator: "  ·  ")
    }
    if lines >= parts.count || text.allSatisfy({ $0.count <= room }) { return text }
  }
  return parts
}

/// What Bonfire is doing now, in words.
private func activity(_ effort: Double) -> String {
  if effort >= 1 { return "Heating at full effort" }
  return effort > 0 ? "Easing off near the target" : "Warm enough, holding"
}

private let banner: [Line] = [[Span(Style.bold, "Bonfire")]]

private func limits(_ status: Status, target: Double, room: Int) -> [Line] {
  let goal = target == .infinity ? "no target" : "target \(short(target)) C"
  let time = formatLeft(status.secondsLeft)
  return wrapped([goal, time == noLimit ? "no time limit" : "\(time) left"], room: room)
    .map(plain)
}

/// What the Mac is working on and with, in parts. A charger needs no words.
func details(sizes: (processor: Int, graphics: Int)?, battery: Int?) -> [String] {
  let work = sizes.map {
    ["CPU \($0.processor) × \($0.processor)", "GPU \($0.graphics) × \($0.graphics)"]
  }
  return (work ?? []) + (battery.map { ["on battery, \($0)%"] } ?? [])
}

private func centered(_ text: String, _ width: Int) -> (before: String, after: String) {
  let padding = max(0, width - text.count)
  // An odd space goes to the left in an odd column, so that neighbors stay evenly spaced.
  let before = padding / 2 + (padding & width & 1)
  return (
    String(repeating: " ", count: before), String(repeating: " ", count: padding - before)
  )
}

private struct Stat {
  let name: String
  let value: String
  /// The color of the dot. Without one there is no dot.
  var color: String?
}

private func temperatures(_ reading: Reading) -> [Stat] {
  [
    Stat(name: "case", value: "\(fixed(reading.case)) C", color: Style.violet),
    Stat(name: "chip", value: "\(fixed(reading.chip)) C", color: Style.heat(chip: reading.chip)),
  ]
}

/// Values over their names, side by side, or one below the other where there is no room.
private func stats(_ stats: [Stat], room: Int) -> [Line] {
  func name(_ stat: Stat) -> Line {
    let label = Span(Style.plain, stat.color == nil ? stat.name : " \(stat.name)")
    return stat.color.map { [Span($0, dot), label] } ?? [label]
  }
  if room < narrowestColumns {
    return stats.map { name($0) + [Span(Style.plain, " "), Span(Style.bold, $0.value)] }
  }
  let column = room / columnsPerRow
  let numbers = stats.map { stat in
    let (before, after) = centered(stat.value, column)
    return Span(Style.bold, before + stat.value + after)
  }
  let names = stats.flatMap { stat in
    let label = name(stat)
    let (before, after) = centered(label.map(\.text).joined(), column)
    return [Span(Style.plain, before)] + label + [Span(Style.plain, after)]
  }
  return [numbers, names]
}

private func bar(_ effort: Double, room: Int) -> [Line] {
  let full = Int((effort * Double(room)).rounded(.toNearestOrEven))
  return [
    [
      Span(Style.green, String(repeating: "━", count: full)),
      Span(Style.gray, String(repeating: "─", count: room - full)),
    ]
  ]
}

/// The ends of the graph in time, around the range, or only the range where there is no room.
private func timeAxis(from elapsed: Double, range: String, room: Int) -> String {
  let (start, end) = ("\(formatLeft(elapsed)) ago", "now")
  let (before, after) = centered(range, room)
  guard before.count > start.count, after.count > end.count else { return range }
  return start + before.dropFirst(start.count) + range + after.dropLast(end.count) + end
}

/// Color the columns of a graph row; the target line keeps the terminal's own color.
private func colored(_ row: String, _ color: String) -> Line {
  row.reduce(into: []) { line, character in
    // A space shows no color, so it joins the text before it.
    let own = blocks.contains(character) ? color : Style.plain
    let style = character == " " ? line.last?.style ?? color : own
    let before = line.last?.style == style ? line.removeLast().text : ""
    line.append(Span(style, before + String(character)))
  }
}

private func historyBlock(
  _ history: [Double], target: Double, elapsed: Double, color: String, room: Int, rows: Int
) -> [Line] {
  let lines = graph(history, width: room, rows: rows, target: target)
  let range = "\(fixed(history.min() ?? 0)) C to \(fixed(history.max() ?? 0)) C"
  return lines.map { colored($0, color) } + [
    [Span(Style.plain, timeAxis(from: elapsed, range: range, room: room))]
  ]
}

/// Clip a line to the width and pad it to the middle.
private func center(_ line: Line, width: Int) -> Line {
  var room = width
  let clipped = line.map { span in
    let text = String(span.text.prefix(room))
    room -= text.count
    return Span(span.style, text)
  }
  return [Span(Style.plain, String(repeating: " ", count: room / 2))] + clipped
}

/// Blocks of lines from top to bottom. The last one lists the keys.
private struct Arrangement {
  var blocks: [[Line]]
  var hasGaps = true

  var height: Int { blocks.map(\.count).reduce(0, +) + (hasGaps ? blocks.count - 1 : 0) }
}

/// Center the first arrangement that fits the terminal. The last one is cut if it does not fit,
/// but it keeps its last line, the way out.
private func place(_ arrangements: [Arrangement], width: Int, height: Int) -> [Line] {
  let chosen = arrangements.first { $0.height <= height } ?? arrangements[arrangements.count - 1]
  let all = Array(chosen.blocks.joined(separator: chosen.hasGaps ? [[]] : []))
  let lines = all.dropLast().prefix(max(0, height - 1)) + all.suffix(1)
  let above = max(0, (height - lines.count) / 2)
  let below = max(0, height - above - lines.count)
  return Array(repeating: [], count: above) + lines.map { center($0, width: width) }
    + Array(repeating: [], count: below)
}

private func roomIn(_ width: Int) -> Int { max(1, min(widestContent, width - 2 * margin)) }

private let stopKey = "q to stop"

/// Lay the dashboard out as centered lines that fit the terminal.
func render(
  _ status: Status, target: Double, history: History, details: [String] = [], width: Int,
  height: Int
) -> [Line] {
  let room = roomIn(width)
  let words = [plain(activity(status.effort))]
  let limits = limits(status, target: target, room: room)
  let values = stats(
    temperatures(status.reading)
      + [Stat(name: "effort", value: percent(status.effort), color: Style.green)], room: room)
  let progress = wrapped(progress(history, status, target: target), room: room).map(plain)
  let bar = bar(status.effort, room: room)
  // An empty line keeps the place of details that are still to come.
  let machine = wrapped(details.isEmpty ? [""] : details, room: room).map(plain)
  let keys = wrapped(["↑↓ target", "←→ time", "r reset", stopKey], room: room).map(plain)

  func withGraph(_ below: [[Line]]) -> Arrangement? {
    var arrangement = Arrangement(blocks: [banner + words + limits, values, progress, []] + below)
    // The time axis takes a row too, and a little air around everything looks better.
    let free = height - arrangement.height - 1
    let rows = min(largestGraphRows, free - air >= airyGraphRows ? free - air : free)
    guard rows >= smallestGraphRows else { return nil }
    arrangement.blocks[3] = historyBlock(
      history.values, target: target, elapsed: status.elapsed,
      color: Style.heat(chip: status.reading.chip), room: room, rows: rows)
    return arrangement
  }
  let stop = [plain(stopKey)]
  // The smaller the window, the less matters: first the graph shrinks, then the rest goes.
  return place(
    [withGraph([bar, machine, keys]), withGraph([bar, keys])].compactMap { $0 } + [
      Arrangement(blocks: [banner + words + limits, values, progress, bar, keys]),
      Arrangement(blocks: [banner + words + limits, values, progress, bar, stop], hasGaps: false),
      Arrangement(blocks: [banner + words + limits, values, bar, stop], hasGaps: false),
      // The numbers matter more than the words for what Bonfire is doing.
      Arrangement(blocks: [banner + limits, values, bar, stop], hasGaps: false),
    ], width: width, height: height)
}

/// The value of a field. Brackets mark the selected one, also without colors.
private func field(_ setup: Setup, _ field: Setup.Field) -> String {
  let isSelected = setup.selected == field
  if isSelected, let typed = setup.typed { return "[\(typed)_]" }
  let value =
    switch field {
    case .target:
      setup.options.target == .infinity ? "no target" : "\(short(setup.options.target)) C"
    case .time:
      setup.options.minutes == .infinity ? noLimit : "\(short(setup.options.minutes)) min"
    }
  return isSelected ? "[\(value)]" : value
}

/// Lay out the screen before a session, in the same style as the dashboard.
func render(_ setup: Setup, _ reading: Reading, details: [String], width: Int, height: Int)
  -> [Line]
{
  let room = roomIn(width)
  let note = setup.note(case: reading.case)
  let words = wrapped(note.isEmpty ? ["Ready to heat"] : note, room: room).map(plain)
  let values = stats(temperatures(reading), room: room)
  let fields = stats(
    [
      Stat(name: "↑↓ target", value: field(setup, .target)),
      Stat(name: "←→ time", value: field(setup, .time)),
    ], room: room)
  let machine = details.isEmpty ? [] : [wrapped(details, room: room).map(plain)]
  let help = wrapped(["type a number or inf", "tab switch", "r reset"], room: room).map(plain)
  let enter = setup.typed == nil ? "enter to start" : "enter to accept"
  let keys = wrapped([enter, "q to quit"], room: room).map(plain)
  return place(
    [
      Arrangement(blocks: [banner + words, values, fields] + machine + [help + keys]),
      Arrangement(blocks: [banner + words, values, fields, help + keys]),
      Arrangement(blocks: [banner + words, values, fields, keys]),
      Arrangement(blocks: [banner + words, values, fields, keys], hasGaps: false),
      Arrangement(blocks: [words, fields, keys], hasGaps: false),
      Arrangement(blocks: [fields, keys], hasGaps: false),
    ], width: width, height: height)
}

func paint(_ line: Line) -> String {
  line.map { "\u{1B}[\($0.style)m\($0.text)\u{1B}[0m" }.joined()
}
