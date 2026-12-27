import BonfireCore
import Foundation

func terminalSettings() -> Data? {
  var settings = termios()
  guard tcgetattr(STDIN_FILENO, &settings) == 0 else { return nil }
  return withUnsafeBytes(of: &settings) { Data($0) }
}

/// The sensors fail after this many readings, if it is set.
var readingsLeft = ProcessInfo.processInfo.environment["FAKE_READINGS"].flatMap { Int($0) } ?? .max
struct SensorsGone: Error {}

let warm = Machine(
  sensors: {
    {
      guard readingsLeft > 0 else { throw SensorsGone() }
      readingsLeft -= 1
      return Reading(case: 40, chip: 60)
    }
  },
  pressure: { 0 },
  battery: { 45 },
  workers: { sizes in
    sizes.setProcessor(1024, worker: 0)
    sizes.setGraphics(4096)
    return [{ { true } }]
  }
)
// Ctrl-C reaches a program only from its own terminal, and the tests start it without one.
_ = ioctl(STDIN_FILENO, UInt(TIOCSCTTY), 0)
let before = terminalSettings()
let code = bonfire(Array(CommandLine.arguments.dropFirst()), on: warm)
if before != nil { print("settings restored:", terminalSettings() == before) }
exit(code)
