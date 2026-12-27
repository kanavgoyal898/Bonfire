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
  /// The visible spectrum of white light, the graph's colors from bottom to top.
  static let spectrum = [violet, blue, teal, green, yellow, orange, red]
}

private let blocks = Array(" ▁▂▃▄▅▆▇█")
private let steps = blocks.count - 1
/// A flat line should look flat, so the graph never zooms in further than this.
private let smallestSpanC = 1.0
/// The graph stretches to show a target this close. A target further away would flatten it.
private let farthestTargetC = 10.0
private let targetLabel = Array("target ")
private let largestGraphRows = 8
private let smallestGraphRows = 2
private let widestContent = 72
private let margin = 2
/// Three values side by side need this much room; below it they are stacked.
private let narrowestColumns = 36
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
  let showsTarget = target >= low - farthestTargetC && target <= high + farthestTargetC
  if showsTarget { (low, high) = (min(low, target), max(high, target)) }
  let span = max(high - low, smallestSpanC)
  func height(_ value: Double) -> Int {
    max(1, Int(((value - low) / span * Double(rows * steps)).rounded(.toNearestOrEven)))
  }
  let heights = columns.map(height)
  let targetRow = showsTarget ? (height(target) - 1) / steps : nil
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

/// What Bonfire is doing now, in words.
private func activity(_ effort: Double) -> String {
  if effort >= 1 { return "Heating at full effort" }
  return effort > 0 ? "Easing off near the target" : "Warm enough, holding"
}

private let activityRow = 1

private func header(_ status: Status, target: Double, room: Int) -> [Line] {
  let goal = target == .infinity ? "no target" : "target \(short(target)) C"
  let time = formatLeft(status.secondsLeft)
  let left = time == noLimit ? "no time limit" : "\(time) left"
  let together = "\(goal)  ·  \(left)"
  let details = together.count <= room ? [together] : [goal, left]
  return [[Span(Style.bold, "Bonfire")]]
    + ([activity(status.effort)] + details).map { [Span(Style.plain, $0)] }
}

private func centered(_ text: String, _ width: Int) -> (before: String, after: String) {
  let padding = max(0, width - text.count)
  // An odd space goes to the left in an odd column, so that neighbors stay evenly spaced.
  let before = padding / 2 + (padding & width & 1)
  return (
    String(repeating: " ", count: before), String(repeating: " ", count: padding - before)
  )
}

private func values(_ status: Status, room: Int) -> [Line] {
  let values = [
    ("case", "\(fixed(status.reading.case)) C", Style.red),
    ("chip", "\(fixed(status.reading.chip)) C", Style.violet),
    ("effort", percent(status.effort), Style.green),
  ]
  if room < narrowestColumns {
    return values.map { name, value, color in
      [Span(color, dot), Span(Style.plain, " \(name) "), Span(Style.bold, value)]
    }
  }
  let column = room / values.count
  let numbers = values.map { _, value, _ in
    let (before, after) = centered(value, column)
    return Span(Style.bold, before + value + after)
  }
  let names = values.flatMap { name, _, color in
    let (before, after) = centered("\(dot) \(name)", column)
    return [Span(Style.plain, before), Span(color, dot), Span(Style.plain, " \(name)\(after)")]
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
  _ history: [Double], target: Double, elapsed: Double, room: Int, rows: Int
) -> [Line] {
  let lines = graph(history, width: room, rows: rows, target: target)
  let columns = zip((0..<rows).reversed(), lines).map { row, line in
    colored(line, Style.spectrum[row * (Style.spectrum.count - 1) / (rows - 1)])
  }
  let range = "\(fixed(history.min() ?? 0)) C to \(fixed(history.max() ?? 0)) C"
  return columns + [[Span(Style.plain, timeAxis(from: elapsed, range: range, room: room))]]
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

private let stopKey = "q to stop"
private let allKeys = "↑↓ target  ·  ←→ time  ·  r reset  ·  \(stopKey)"

/// Lay the dashboard out as centered lines that fit the terminal.
func render(_ status: Status, target: Double, history: [Double], width: Int, height: Int)
  -> [Line]
{
  let room = max(1, min(widestContent, width - 2 * margin))
  var blocks = [
    header(status, target: target, room: room),
    values(status, room: room),
    bar(status.effort, room: room),
  ]
  var used = blocks.map(\.count).reduce(0, +) + 1
  if used > height {
    // The numbers matter more than the words for what Bonfire is doing.
    blocks[0].remove(at: activityRow)
    used -= 1
  }
  let gaps = blocks.count + 1
  let rows = min(largestGraphRows, height - used - gaps - 1)
  if rows >= smallestGraphRows {
    blocks.insert(
      historyBlock(history, target: target, elapsed: status.elapsed, room: room, rows: rows), at: 2)
  }
  var lines = blocks.flatMap { used + gaps <= height ? $0 + [[]] : $0 }
  lines =
    lines.prefix(max(0, height - 1)) + [
      [Span(Style.plain, allKeys.count <= room ? allKeys : stopKey)]
    ]
  let above = max(0, (height - lines.count) / 2)
  let below = max(0, height - above - lines.count)
  return Array(repeating: [], count: above) + lines.map { center($0, width: width) }
    + Array(repeating: [], count: below)
}

func paint(_ line: Line) -> String {
  line.map { "\u{1B}[\($0.style)m\($0.text)\u{1B}[0m" }.joined()
}
