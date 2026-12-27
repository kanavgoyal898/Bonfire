// The bonfire command.

import Foundation

/// The parts of a Mac that a session needs, so that tests can replace them.
package struct Machine {
  let sensors: () throws(SensorError) -> () throws -> Reading
  let pressure: () -> Int
  let workers: () -> [@Sendable () -> Work]

  package init(
    sensors: @escaping () throws(SensorError) -> () throws -> Reading,
    pressure: @escaping () -> Int,
    workers: @escaping () -> [@Sendable () -> Work]
  ) {
    self.sensors = sensors
    self.pressure = pressure
    self.workers = workers
  }

  package static var thisMac: Machine {
    Machine(
      sensors: { () throws(SensorError) in try MacSensors().read },
      pressure: thermalPressure,
      workers: {
        let cores = ProcessInfo.processInfo.activeProcessorCount
        return Array(repeating: { RandomArithmetic.worker() }, count: cores)
          + [{ randomMatrixWorker() }]
      }
    )
  }
}

/// Seconds between two status lines in a pipe or a log, where a dashboard makes no sense.
private let plainTick = 5.0

private func complain(_ message: String) {
  FileHandle.standardError.write(Data("bonfire: \(message)\n".utf8))
}

/// Run the command and return its exit code.
package func bonfire(_ arguments: [String], on machine: Machine) -> Int32 {
  do {
    guard case .run(var options) = try parse(arguments) else {
      print(usage)
      return 0
    }
    let read = try machine.sensors()
    catchSignals()
    let inTerminal = isatty(STDIN_FILENO) == 1 && isatty(STDOUT_FILENO) == 1
    if inTerminal {
      guard let now = try? read() else { throw SensorError("the temperature could not be read") }
      options = try menu(options, case: now.case)
    }
    guard options.minutes > 0 else {
      print("Nothing to do: Bonfire heats only when the time is more than 0 minutes.")
      return 0
    }
    let stop = try heat(options, on: machine, read: read, inTerminal: inTerminal)
    switch stop {
    case .timeUp, .user: print(stop.rawValue)
    default:
      complain(stop.rawValue)
      return 1
    }
    return 0
  } catch let error as UsageError {
    complain("\(error.message). Try bonfire --help.")
    return 2
  } catch let error as SensorError {
    complain("cannot start: \(error.message).")
    return 1
  } catch {
    if let signal = (error as? Left)?.signal { return 128 + signal }
    print("\n\(Stop.user.rawValue)")
    return 0
  }
}

private func heat(
  _ chosen: Options, on machine: Machine, read: () throws -> Reading, inTerminal: Bool
) throws(Left) -> Stop {
  var options = chosen
  var keyReader = KeyReader()
  var terminated = false
  var (first, last): (Status?, Status?)
  var seconds = 0.0
  let stop = keepingAwake {
    let heater = Heater(workers: machine.workers())
    defer { heater.stop() }
    let dashboard = inTerminal ? Dashboard() : nil
    defer { dashboard?.close() }
    // This clock stops while the Mac sleeps, so closing the lid does not use up the time.
    let start = SuspendingClock.now
    defer { seconds = (.now - start) / .seconds(1) }
    return runSession(
      options: { options },
      tick: inTerminal ? Dashboard.tick : plainTick,
      read: read,
      pressure: machine.pressure,
      isHeating: { heater.isHeating },
      setEffort: { heater.setEffort($0) },
      report: { status in
        first = first ?? status
        last = status
        guard let dashboard else { return show(describe(status) + "\n") }
        dashboard.record(status.reading.case)
        dashboard.show(status, target: options.target)
      },
      clock: { (.now - start) / .seconds(1) },
      wait: { seconds in
        let end = SuspendingClock.now + .seconds(seconds)
        while true {
          switch waitForEvent(seconds: (end - .now) / .seconds(1), keys: inTerminal) {
          case .timeout: return true
          case .input(let keys):
            let controls = keyReader.controls(in: keys)
            if controls.contains(.stop) { return false }
            guard let dashboard, let last else { continue }
            let elapsed = (.now - start) / .seconds(1)
            for control in controls {
              options = options.changed(
                by: control, start: chosen, case: last.reading.case, elapsed: elapsed)
            }
            // The effort follows at the next check, within a second.
            dashboard.show(
              Status(
                reading: last.reading, effort: last.effort, elapsed: elapsed,
                secondsLeft: options.minutes * 60 - elapsed),
              target: options.target)
          case .signal(SIGTERM):
            terminated = true
            return false
          default: return false
          }
        }
      }
    )
  }
  if let first, let last {
    // The terminal shows ^C where the user pressed Ctrl-C, so start on a new line.
    let text = summary(from: first.reading.case, to: last.reading.case, seconds: seconds)
    // Not `print`, whose buffer would put this after the errors in a shared log.
    show((stop == .user ? "\n" : "") + text + "\n")
  }
  if terminated { throw Left(signal: SIGTERM) }
  return stop
}
