import Foundation
import Testing

@testable import BonfireCore

private let status = Status(
  reading: Reading(case: 34.04, chip: 71.26), effort: 0.5, elapsed: 125, secondsLeft: 90)

private func screen(
  _ width: Int, _ height: Int, status: Status = status, target: Double = 35,
  history: [Double] = [33.5, 34.04], details: [String] = []
) -> [String] {
  render(
    status, target: target, history: History(history), details: details, width: width,
    height: height
  )
  .map { $0.map(\.text).joined() }
}

private func trimmed(_ line: String) -> String { line.trimmingCharacters(in: .whitespaces) }

@Test(arguments: [
  (0.0, "0:00"), (59.6, "1:00"), (1800, "30:00"), (7325, "2:02:05"), (6e13, "16666666666:40:00"),
  (.infinity, "no limit"),
])
func timeLeft(seconds: Double, text: String) {
  #expect(formatLeft(seconds) == text)
}

@Test func statusLine() {
  #expect(describe(status) == "case  34.0 C   chip  71.3 C   effort  50%   left 1:30")
}

@Test func theStatusLineSaysWhenThereIsNoTimeLimit() {
  let endless = Status(reading: status.reading, effort: 1, elapsed: 0, secondsLeft: .infinity)
  #expect(describe(endless).hasSuffix("effort 100%   no time limit"))
}

@Test func theSummarySaysHowMuchTheCaseWarmedAndHowLongItTook() {
  #expect(summary(from: 30.62, to: 35, seconds: 1450) == "Case 30.6 C -> 35.0 C in 24:10")
}

@Test func graphRisesFromTheLowestToTheHighestValue() {
  #expect(graph([30, 31, 32], width: 3, rows: 2) == ["  █", "▁██"])
}

@Test func graphDoesNotBlowUpSensorNoise() {
  #expect(graph([34, 34, 34.1], width: 3, rows: 1) == ["▁▁▁"])
}

@Test func shortHistoryIsStretchedOverTheWholeWidth() {
  #expect(graph([30, 40], width: 6, rows: 1) == ["▁▁▁▁▁█"])
  #expect(graph([30], width: 4, rows: 1) == ["▁▁▁▁"])
}

@Test func longHistoryIsSqueezedAndKeepsTheNewestValue() {
  let history = Array(repeating: 30.0, count: 5000) + [40]
  #expect(graph(history, width: 10, rows: 1) == ["▁▁▁▁▁▁▁▁▁█"])
}

@Test func theTargetIsALineThatTheGraphClimbsTowards() {
  #expect(
    graph([30, 31, 32], width: 12, rows: 4, target: 34) == [
      "target ─────", "            ", "           █", "▁▁▁▁▁▁██████",
    ])
}

@Test func theTargetLineStaysVisibleBehindTheGraph() {
  #expect(graph([34, 34, 34], width: 9, rows: 2, target: 32) == ["█████████", "target ──"])
}

@Test func aColumnThatReachesTheTargetKeepsItsTop() {
  #expect(graph([30, 34], width: 9, rows: 2, target: 34) == ["target ─█", "▁▁▁▁▁▁▁▁█"])
}

@Test(arguments: [45.0, 100, 1e300]) func aHighTargetIsAlwaysOnTheGraph(target: Double) {
  let lines = graph([34, 34], width: 9, rows: 4, target: target)
  #expect(lines == ["target ──", "         ", "         ", "▁▁▁▁▁▁▁▁▁"])
}

@Test(arguments: [20.0, -50, -1e300]) func aLowTargetIsAlwaysOnTheGraph(target: Double) {
  #expect(graph([34, 34], width: 9, rows: 2, target: target) == ["█████████", "target ──"])
}

@Test(arguments: [Double.infinity, -Double.infinity])
func anEndlessTargetHasNoLine(target: Double) {
  #expect(graph([30, 31, 32], width: 3, rows: 2, target: target) == ["  █", "▁██"])
}

@Test func theTargetLineHasTheTerminalsOwnColor() throws {
  let lines = render(status, target: 35, history: History([33, 34]), width: 80, height: 24)
  let line = try #require(lines.first { $0.contains { $0.text.contains("target ─") } })
  #expect(line.filter { $0.text.contains("─") }.allSatisfy { $0.style == Style.plain })
}

@Test func dashboardShowsEveryValue() {
  let text = screen(80, 24).joined(separator: "\n")
  for part in [
    "Bonfire", "34.0 C", "target 35 C", "71.3 C", "50%", "1:30", "q to stop", "▁",
    "33.5 C to 34.0 C",
  ] {
    #expect(text.contains(part))
  }
}

@Test func withoutLimitsTheHeaderSaysSo() {
  let endless = Status(reading: status.reading, effort: 1, elapsed: 0, secondsLeft: .infinity)
  let text = screen(80, 24, status: endless, target: .infinity).joined(separator: "\n")
  #expect(text.contains("no target  ·  no time limit"))
}

@Test(arguments: [
  (1.0, "Heating at full effort"), (0.99, "Easing off near the target"),
  (0.01, "Easing off near the target"), (0, "Warm enough, holding"),
])
func theDashboardSaysWhatItIsDoing(effort: Double, text: String) {
  let now = Status(reading: status.reading, effort: effort, elapsed: 0, secondsLeft: 90)
  for (width, height) in [(80, 24), (30, 12), (60, 8)] {
    #expect(screen(width, height, status: now).map(trimmed).contains(text))
  }
}

@Test func theKeysAreListedWhereThereIsRoom() {
  #expect(screen(80, 24).joined().contains("↑↓ target  ·  ←→ time  ·  r reset  ·  q to stop"))
  let narrow = screen(40, 24).map(trimmed)
  #expect(narrow.contains("↑↓ target  ·  ←→ time") && narrow.contains("r reset  ·  q to stop"))
}

@Test func partsAreSpreadOverAsFewLinesAsFit() {
  let parts = ["one", "two", "three", "four"]
  #expect(wrapped(parts, room: 40) == ["one  ·  two  ·  three  ·  four"])
  #expect(wrapped(parts, room: 20) == ["one  ·  two", "three  ·  four"])
  #expect(wrapped(parts, room: 5) == parts)
  #expect(wrapped(parts, room: 1) == parts)
}

@Test func detailsNameTheWorkAndTheBattery() {
  #expect(
    details(sizes: (1024, 4096), battery: 45) == [
      "CPU 1024 × 1024", "GPU 4096 × 4096", "on battery, 45%",
    ])
  #expect(details(sizes: nil, battery: nil) == [])
}

@Test func theDetailsKeepTheirPlaceBeforeTheyAreKnown() {
  let before = screen(80, 24)
  let after = screen(80, 24, details: ["CPU 1 × 1"])
  let changed = zip(before, after).filter { $0 != $1 }
  #expect(changed.count == 1 && trimmed(changed[0].1) == "CPU 1 × 1")
}

private func setupScreen(_ width: Int, _ height: Int, _ options: Options = Options()) -> [String] {
  render(
    Setup(options), status.reading, details: ["on battery, 45%"], width: width, height: height
  ).map { $0.map(\.text).joined() }
}

@Test func theSetupShowsTheChoicesAndTheKeys() {
  let text = setupScreen(80, 24, Options(target: 36.5, minutes: 30)).joined(separator: "\n")
  for part in [
    "Ready to heat", "34.0 C", "[36.5 C]", "30 min", "↑↓ target", "←→ time", "on battery, 45%",
    "type a number or inf", "enter to start  ·  q to quit",
  ] {
    #expect(text.contains(part))
  }
  #expect(setupScreen(80, 24).joined().contains("[no target]"))
}

@Test(arguments: [1, 8, 20, 40, 80, 200], [1, 3, 5, 9, 12, 24, 60])
func theSetupAlwaysFitsTheTerminal(width: Int, height: Int) {
  let lines = setupScreen(width, height)
  #expect(lines.count == height)
  #expect(lines.allSatisfy { $0.count <= width })
}

@Test func theSetupHasNoHoleOnACharger() {
  let lines = render(Setup(Options()), status.reading, details: [], width: 80, height: 24)
    .map { trimmed($0.map(\.text).joined()) }
  let content = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
  #expect(!content.contains("\n\n\n"))
}

@Test(arguments: [(80, 6), (36, 9), (30, 8)])
func aSmallTerminalKeepsTheChoices(width: Int, height: Int) {
  let text = setupScreen(width, height, Options(target: 36.5, minutes: 30)).joined()
  #expect(text.contains("[36.5 C]") && text.contains("30 min") && text.contains("q to quit"))
}

@Test func theGraphShowsHowFarBackItGoes() throws {
  let wide = try #require(screen(80, 24).first { $0.contains("33.5 C to 34.0 C") })
  #expect(trimmed(wide).hasPrefix("2:05 ago ") && trimmed(wide).hasSuffix(" now"))
  // Without room for the time, the temperatures stay.
  #expect(screen(24, 24).map(trimmed).contains("33.5 C to 34.0 C"))
}

@Test(arguments: [1, 8, 20, 40, 80, 200], [1, 3, 5, 9, 12, 24, 60])
func dashboardAlwaysFitsTheTerminal(width: Int, height: Int) {
  let history = Array(repeating: [33.0, 34.0], count: 300).flatMap { $0 }
  let lines = screen(width, height, history: history)
  #expect(lines.count == height)
  #expect(lines.allSatisfy { $0.count <= width })
}

@Test(arguments: [20, 33, 40, 80, 121, 200]) func everyLineIsCentered(width: Int) {
  // A flat history, because a rising graph has more ink on its right side.
  for line in screen(width, 30, history: [34]) where !trimmed(line).isEmpty {
    let left = line.prefix { $0 == " " }.count
    let right = width - left - trimmed(line).count
    // Text inside a stat column can sit a little off, never a whole column.
    #expect(abs(left - right) <= 3, "\(line)")
  }
}

@Test(arguments: [24, 41, 60]) func dashboardIsCenteredFromTopToBottom(height: Int) throws {
  let lines = screen(80, height)
  let first = try #require(lines.firstIndex { !trimmed($0).isEmpty })
  let last = try #require(lines.lastIndex { !trimmed($0).isEmpty })
  #expect(abs(first - (height - 1 - last)) <= 1)
}

@Test func aNarrowTerminalStacksTheValues() {
  let lines = screen(24, 24).map(trimmed)
  #expect(lines.contains("● case 34.0 C"))
  #expect(lines.contains("● chip 71.3 C"))
  #expect(lines.contains("● effort 50%"))
}

@Test func aShortTerminalDropsTheGraphFirst() {
  let text = screen(60, 7).joined()
  #expect(text.contains("34.0 C") && text.contains("q to stop"))
  #expect(!text.contains("▁"))
}

@Test(arguments: [(80, 4), (24, 5)])
func aVeryShortTerminalKeepsTheTemperatureRatherThanTheActivity(width: Int, height: Int) {
  let text = screen(width, height).joined()
  #expect(text.contains("34.0 C") && !text.contains("Easing off"))
}

@Test(arguments: 1..<30) func theWayOutIsAlwaysVisible(height: Int) {
  #expect(screen(30, height).contains { $0.contains("q to stop") })
}

private func luminance(_ color: [Double]) -> Double {
  let linear = color.map { value -> Double in
    let channel = value / 255
    return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
  }
  return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
}

/// The RGB value of a "38;5;N" style from the 256-color cube or its grays.
private func terminalColor(_ style: String) throws -> [Double] {
  let index = try #require(Int(style.dropFirst("38;5;".count)))
  if index >= 232 { return Array(repeating: Double(8 + 10 * (index - 232)), count: 3) }
  let levels = [0.0, 95, 135, 175, 215, 255]
  let cube = index - 16
  return [levels[cube / 36], levels[cube / 6 % 6], levels[cube % 6]]
}

@Test(
  arguments: Style.heatScale + [Style.violet, Style.gray],
  [[255.0, 255, 255], [30, 30, 30], [0, 0, 0]]
)
func colorsStandOutOnLightAndDarkTerminals(style: String, background: [Double]) throws {
  let pair = [luminance(try terminalColor(style)), luminance(background)]
  // WCAG AA for graphics.
  #expect((pair.max()! + 0.05) / (pair.min()! + 0.05) >= 3)
}

@Test(arguments: [
  (-5.0, Style.blue), (45.0, Style.blue), (60.0, Style.yellow), (75.0, Style.red),
  (110.0, Style.red),
])
func theChipColorRunsFromBlueToRed(chip: Double, color: String) {
  #expect(Style.heat(chip: chip) == color)
}

@Test func aHotterChipNeverLooksCooler() throws {
  let steps = try (30...90).map { chip in
    try #require(Style.heatScale.firstIndex(of: Style.heat(chip: Double(chip))))
  }
  #expect(steps == steps.sorted())
  #expect(Set(steps).count == Style.heatScale.count)
}

@Test(arguments: [40.0, 60, 90]) func theWholeGraphHasTheColorOfTheChip(chip: Double) {
  let status = Status(
    reading: Reading(case: 34, chip: chip), effort: 1, elapsed: 60, secondsLeft: 90)
  let lines = render(
    status, target: 36, history: History([33, 34]), width: 80, height: 30)
  let area = lines.joined().filter { $0.text.contains { "▁▂▃▄▅▆▇█".contains($0) } }
  #expect(!area.isEmpty && area.allSatisfy { $0.style == Style.heat(chip: chip) })
  // The dot next to the chip's name explains the color.
  let dots = lines.joined().filter { $0.text == "●" }.map(\.style)
  #expect(dots == [Style.violet, Style.heat(chip: chip), Style.green])
}

@Test func textAndBackgroundStayTheTerminalsOwn() {
  for line in render(status, target: 35, history: History([33, 34]), width: 80, height: 24) {
    #expect(!paint(line).contains("48;"))
    for span in line where span.text.contains(where: { $0.isLetter || $0.isNumber }) {
      #expect(!span.style.contains("38;"))
    }
  }
}
