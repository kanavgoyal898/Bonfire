import Testing

@testable import BonfireCore

/// One reading per second, rising by `rate` degrees per minute from 30 C.
private func readings(_ seconds: Int, rate: Double) -> [Double] {
  (0..<seconds).map { 30 + rate * Double($0) / 60 }
}

private func parts(_ history: [Double], target: Double = .infinity) -> [String] {
  let now = history.last!
  let status = Status(
    reading: Reading(case: now, chip: 70), effort: effort(case: now, target: target),
    elapsed: Double(history.count), secondsLeft: .infinity)
  return progress(history, status, target: target)
}

@Test func theGainIsShownFromTheStart() {
  #expect(parts([30]) == ["no change yet"])
  #expect(parts([30, 30.04]) == ["no change yet"])
  #expect(parts([30, 31.2]) == ["+1.2 C so far"])
  #expect(parts([30, 29.5]) == ["-0.5 C so far"])
}

@Test func theTimeToTheTargetNeedsAMinuteOfReadings() {
  #expect(parts(readings(60, rate: 0.5), target: 35).count == 1)
  #expect(parts(readings(121, rate: 0.5), target: 35) == ["+1.0 C so far", "about 8 min to 35 C"])
}

@Test(arguments: [(31.6, "about 1 min to 31.6 C"), (33.1, "about 4 min to 33.1 C")])
func theEstimateIsInWholeMinutes(target: Double, text: String) {
  #expect(parts(readings(121, rate: 0.5), target: target).last == text)
}

@Test func nearAndFarTargetsHaveWordsInsteadOfNumbers() {
  let history = readings(121, rate: 0.5)
  #expect(parts(history, target: 31.2).last == "less than a minute to 31.2 C")
  #expect(parts(history, target: 5000).last == "over an hour to 5000 C")
}

@Test func onlyTheLastMinuteCounts() {
  let history = readings(600, rate: 0.1) + (1...61).map { 31 + Double($0) / 60 }
  #expect(parts(history, target: 35).last == "about 3 min to 35 C")
}

@Test func withoutATargetTheSpeedIsShown() {
  #expect(parts(readings(121, rate: 0.5)) == ["+1.0 C so far", "warming 0.5 C per minute"])
}

@Test func fiveFlatMinutesAtFullEffortAreLevelledOff() {
  let flat = [30.0] + Array(repeating: 35.5, count: 300)
  #expect(parts(flat, target: 40) == ["+5.5 C so far", "levelled off at 35.5 C"])
  #expect(parts(flat) == ["+5.5 C so far", "levelled off at 35.5 C"])
  #expect(parts([30.0] + Array(repeating: 35.5, count: 200), target: 40) == ["+5.5 C so far"])
  // Near the target Bonfire eases off, so a flat line is what it wants.
  #expect(parts(flat, target: 36) == ["+5.5 C so far"])
}

@Test func theNoiseOfTheSensorIsNotAWarmingMac() {
  let noise = (0..<120).map { $0 % 2 == 0 ? 35 : 35.05 }
  #expect(parts(noise, target: 40) == ["no change yet"])
}

@Test func whileHoldingThereIsNothingToWaitFor() {
  #expect(parts(readings(121, rate: 0.5), target: 30.5) == ["+1.0 C so far"])
}
