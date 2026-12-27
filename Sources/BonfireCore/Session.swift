/// The case and chip temperatures in Celsius.
package struct Reading: Equatable {
  let `case`: Double
  let chip: Double

  package init(`case`: Double, chip: Double) {
    self.case = `case`
    self.chip = chip
  }
}

/// A temperature or thermal pressure reading failed.
package struct SensorError: Error, Equatable {
  let message: String
  init(_ message: String) { self.message = message }
}

enum Stop: String {
  case timeUp = "Time is up."
  case user = "Stopped."
  case thermalPressure =
    "Stopped: macOS reports serious thermal pressure. Let the Mac cool down."
  case sensorsFailed = "Stopped: the temperature could not be read."
  case heaterFailed = "Stopped: the GPU work failed unexpectedly."
}

struct Status {
  let reading: Reading
  let effort: Double
  /// Seconds since the start.
  let elapsed: Double
  let secondsLeft: Double
}

/// Effort falls from full to none over this many degrees below the target.
let easeOffC = 1.0
/// ProcessInfo.ThermalState: 0 nominal, 1 fair, 2 serious, 3 critical.
let seriousPressure = 2

/// Effort from 0 to 1 for a case temperature.
func effort(case caseC: Double, target: Double) -> Double {
  min(1, max(0, (target - caseC) / easeOffC))
}

/// Heat towards the target until the time is up or something forces a stop.
/// `options` is asked at every check, because the user can change them.
/// `wait` returns false when the user wants to stop.
func runSession(
  options: () -> Options,
  tick: Double,
  read: () throws -> Reading,
  pressure: () -> Int,
  isHeating: () -> Bool,
  setEffort: (Double) -> Void,
  report: (Status) -> Void,
  clock: () -> Double,
  wait: (Double) -> Bool
) -> Stop {
  let start = clock()
  while true {
    let elapsed = clock() - start
    let options = options()
    let left = options.minutes * 60 - elapsed
    guard left > 0 else { return .timeUp }
    guard let reading = try? read() else { return .sensorsFailed }
    guard pressure() < seriousPressure else { return .thermalPressure }
    guard isHeating() else { return .heaterFailed }
    let effort = effort(case: reading.case, target: options.target)
    setEffort(effort)
    report(Status(reading: reading, effort: effort, elapsed: elapsed, secondsLeft: left))
    guard wait(min(tick, left)) else { return .user }
  }
}
