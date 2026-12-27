import Testing

@testable import BonfireCore

/// A fake Mac: scripted sensors, a recorded heater and a clock that only waiting moves.
private final class FakeMac {
  var cases: [Double?]
  var pressures: [Int]
  var failsAt = Double.infinity
  var userStopsAt = Double.infinity
  var now = 0.0
  /// New options, and the time from which they hold.
  var change: (at: Double, to: Options)?
  var efforts: [Double] = []
  var reports: [Status] = []

  init(cases: [Double?] = [30], pressures: [Int] = [0]) {
    self.cases = cases
    self.pressures = pressures
  }

  func next<Value>(_ values: inout [Value]) -> Value {
    values.count > 1 ? values.removeFirst() : values[0]
  }

  func run(target: Double = 35, minutes: Double = 1, tick: Double = 5) -> Stop {
    runSession(
      options: {
        if let change = self.change, self.now >= change.at { return change.to }
        return Options(target: target, minutes: minutes)
      },
      tick: tick,
      read: {
        guard let value = self.next(&self.cases) else { throw SensorError("gone") }
        return Reading(case: value, chip: 60)
      },
      pressure: { self.next(&self.pressures) },
      isHeating: { self.now < self.failsAt },
      setEffort: { self.efforts.append($0) },
      report: { self.reports.append($0) },
      clock: { self.now },
      wait: {
        self.now += $0
        return self.now < self.userStopsAt
      }
    )
  }
}

@Test(arguments: [
  (20.0, 35.0, 1.0),
  (34, 35, 1),
  (34.5, 35, 0.5),
  (35, 35, 0),
  (40, 35, 0),
  (90, 1000, 1),
  (20, -50, 0),
  (20, .infinity, 1),
])
func effortEasesOffOverTheLastDegree(caseC: Double, target: Double, expected: Double) {
  #expect(abs(effort(case: caseC, target: target) - expected) < 1e-9)
}

@Test func stopsWhenTheTimeIsUp() {
  let mac = FakeMac()
  #expect(mac.run(minutes: 1) == .timeUp)
  #expect(abs(mac.now - 60) < 1e-9)
  #expect(mac.reports[0].secondsLeft == 60)
}

@Test func checksOncePerTick() {
  let mac = FakeMac()
  _ = mac.run(minutes: 1, tick: 1)
  #expect(mac.reports.count == 60)
}

@Test func reportsTheTimeSinceTheStart() {
  let mac = FakeMac()
  mac.now = 100
  _ = mac.run(minutes: 0.25)
  #expect(mac.reports.map(\.elapsed) == [0, 5, 10])
}

@Test func neverWaitsPastTheEnd() {
  let mac = FakeMac()
  _ = mac.run(minutes: 0.05)
  #expect(abs(mac.now - 3) < 1e-9)
}

@Test(arguments: [0.0, -5]) func noTimeMeansNoHeat(minutes: Double) {
  let mac = FakeMac()
  #expect(mac.run(minutes: minutes) == .timeUp)
  #expect(mac.efforts.isEmpty)
}

@Test func aSessionWithoutLimitsKeepsGoing() {
  let mac = FakeMac(pressures: Array(repeating: 0, count: 5000) + [2])
  #expect(mac.run(target: .infinity, minutes: .infinity) == .thermalPressure)
  #expect(mac.now > 120 * 60)
}

@Test func stopsOnSeriousThermalPressureButNotOnFair() {
  let mac = FakeMac(pressures: [0, 1, 1, 2])
  #expect(mac.run() == .thermalPressure)
  #expect(mac.efforts.count == 3)
}

@Test func stopsOnAFailedReading() {
  let mac = FakeMac(cases: [30, nil])
  #expect(mac.run() == .sensorsFailed)
  #expect(mac.efforts.count == 1)
}

@Test func aFailedFirstReadingNeverStartsHeating() {
  let mac = FakeMac(cases: [nil])
  #expect(mac.run() == .sensorsFailed)
  #expect(mac.efforts.isEmpty)
}

@Test func aHotBatteryDoesNotStopTheSession() {
  let mac = FakeMac(cases: [45])
  #expect(mac.run(target: 50) == .timeUp)
  #expect(Set(mac.efforts) == [1])
}

@Test func stopsWhenTheHeaterFails() {
  let mac = FakeMac()
  mac.failsAt = 10
  #expect(mac.run() == .heaterFailed)
}

@Test func aChangeOfTheOptionsAppliesFromTheNextCheck() {
  let mac = FakeMac()
  mac.change = (at: 10, to: Options(target: 20, minutes: 0.5))
  #expect(mac.run(target: 35, minutes: 10) == .timeUp)
  #expect(mac.efforts == [1, 1, 0, 0, 0, 0])
  #expect(mac.reports.map(\.secondsLeft) == [600, 595, 20, 15, 10, 5])
}

@Test func stopsWhenTheUserAsks() {
  let mac = FakeMac()
  mac.userStopsAt = 10
  #expect(mac.run(minutes: .infinity) == .user)
  #expect(mac.efforts.count == 2)
}
