import BonfireCore
import Foundation

func terminalSettings() -> Data? {
  var settings = termios()
  guard tcgetattr(STDIN_FILENO, &settings) == 0 else { return nil }
  return withUnsafeBytes(of: &settings) { Data($0) }
}

let warm = Machine(
  sensors: { { Reading(case: 40, chip: 60) } },
  pressure: { 0 },
  workers: { [{ { true } }] }
)
// Ctrl-C reaches a program only from its own terminal, and the tests start it without one.
_ = ioctl(STDIN_FILENO, UInt(TIOCSCTTY), 0)
let before = terminalSettings()
let code = bonfire(Array(CommandLine.arguments.dropFirst()), on: warm)
if before != nil { print("settings restored:", terminalSettings() == before) }
exit(code)
