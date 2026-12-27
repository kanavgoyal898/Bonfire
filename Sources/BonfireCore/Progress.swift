// How the warming goes, from the case temperatures so far.

import Foundation

/// The readings that show the current speed, one per second. In an 8-minute run on an M3 Pro, a
/// straight line through them was typically 0.4 minutes off, and mostly too early.
private let speedReadings = 60
/// A Mac that has not warmed for this long will not.
private let levelReadings = 300
/// Below these speeds in degrees per minute, the sensor's steps of 0.05 C hide the warming.
private let slowestWarming = 0.05
private let levelSpeed = 0.02
/// Smaller changes are rounded away.
private let smallestGainC = 0.05
private let longestEstimateMinutes = 60.0

/// The case temperatures since the start, one per second.
struct History {
  private(set) var values: [Double]
  /// How many of the newest readings came at full effort without a break.
  private(set) var atFullEffort: Int

  init(_ values: [Double] = []) { (self.values, atFullEffort) = (values, values.count) }

  mutating func record(_ caseC: Double, effort: Double) {
    values.append(caseC)
    atFullEffort = effort >= 1 ? atFullEffort + 1 : 0
  }
}

/// The slope of the straight line that fits the newest readings best, in degrees per minute.
private func speed(_ readings: ArraySlice<Double>, over count: Int) -> Double? {
  guard readings.count > count else { return nil }
  let values = readings.suffix(count)
  let middle = Double(count - 1) / 2
  let mean = values.reduce(0, +) / Double(count)
  var (rise, run) = (0.0, 0.0)
  for (second, value) in values.enumerated() {
    let offset = Double(second) - middle
    rise += offset * (value - mean)
    run += offset * offset
  }
  return rise / run * 60
}

/// The gain so far, and what to expect, in parts. The history is not empty.
func progress(_ history: History, _ status: Status, target: Double) -> [String] {
  let caseC = status.reading.case
  let gain = caseC - history.values[0]
  let soFar =
    abs(gain) < smallestGainC ? "no change yet" : String(format: "%+.1f C so far", gain)
  guard status.effort > 0 else { return [soFar] }
  // Minutes of holding say nothing about how fast full effort warms the case.
  let isFull = status.effort >= 1
  let readings = isFull ? history.values.suffix(history.atFullEffort) : history.values[...]
  if isFull, let speed = speed(readings, over: levelReadings), abs(speed) < levelSpeed {
    return [soFar, "levelled off at \(fixed(caseC)) C"]
  }
  guard let speed = speed(readings, over: speedReadings), speed >= slowestWarming else {
    return [soFar]
  }
  guard target.isFinite else { return [soFar, "warming \(fixed(speed)) C per minute"] }
  let minutes = (target - caseC) / speed
  let time =
    if minutes < 1 { "less than a minute" } else if minutes < longestEstimateMinutes {
      String(format: "about %.0f min", minutes)
    } else { "over an hour" }
  return [soFar, "\(time) to \(short(target)) C"]
}
