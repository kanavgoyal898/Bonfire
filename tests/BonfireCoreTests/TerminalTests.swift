// The real command in a pseudo-terminal, with fake sensors and workers at zero effort.

import Foundation
import Testing

private let deadline = 15.0
/// Below the fake case temperature, so the workers stay idle.
private let noHeat = ["--target", "0"]
/// Enter starts the session with the values on the setup screen.
private let keepValues = "\n"
private let setupKeys = "enter to start"
/// The start of the summary with the fake case temperature.
private let warmed = "Case 40.0 C -> 40.0 C in 0:0"
private let enterScreen = "\u{1B}[?1049h"
private let leaveScreen = "\u{1B}[?1049l"

/// The fake command is built into the directory that holds the test bundle.
private let command: String = {
  var image = Dl_info()
  dladdr(#dsohandle, &image)
  var directory = URL(filePath: String(cString: image.dli_fname))
  while directory.path != "/" {
    directory.deleteLastPathComponent()
    let candidate = directory.appending(path: "FakeBonfire").path
    if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
  }
  fatalError("FakeBonfire is not built")
}()

private struct TimedOut: Error { let output: String }

private final class Terminal {
  let master: Int32
  let slave: Int32
  private let process: pid_t
  private(set) var bytes = Data()
  private var status: Int32?

  var output: String { String(decoding: bytes, as: UTF8.self) }

  init(
    _ arguments: [String] = [], answers: [UInt8] = Array(keepValues.utf8),
    environment: [String: String] = [:], errorsTo errors: String? = nil
  ) throws {
    var (master, slave): (Int32, Int32) = (0, 0)
    var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    try #require(openpty(&master, &slave, nil, nil, &size) == 0)
    (self.master, self.slave) = (master, slave)
    let path = String(cString: ttyname(slave))

    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, 0, path, O_RDWR, 0)
    posix_spawn_file_actions_adddup2(&actions, 0, 1)
    if let errors {
      posix_spawn_file_actions_addopen(&actions, 2, errors, O_WRONLY, 0)
    } else {
      posix_spawn_file_actions_adddup2(&actions, 0, 2)
    }
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    var signals = sigset_t()
    sigfillset(&signals)
    posix_spawnattr_setsigdefault(&attributes, &signals)
    // Test threads block signals, and a new program would inherit that.
    sigemptyset(&signals)
    posix_spawnattr_setsigmask(&attributes, &signals)
    let flags =
      POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF
      | POSIX_SPAWN_SETSIGMASK
    posix_spawnattr_setflags(&attributes, Int16(flags))

    var variables = ProcessInfo.processInfo.environment
    variables["NO_COLOR"] = nil
    variables.merge(environment) { $1 }
    let argv = ([command] + noHeat + arguments).map { strdup($0) } + [nil]
    let envp = variables.map { strdup("\($0)=\($1)") } + [nil]
    defer { for text in argv + envp { free(text) } }
    var process: pid_t = 0
    try #require(posix_spawn(&process, command, &actions, &attributes, argv, envp) == 0)
    self.process = process
    // The program drops what is typed before its screen is ready.
    if !answers.isEmpty {
      try wait(for: setupKeys)
      type(answers)
    }
  }

  deinit {
    if status == nil { kill(process, SIGKILL) }
    // First let go of the terminal: a killed program waits for its last output to be read.
    close(master)
    close(slave)
    if status == nil { waitpid(process, nil, 0) }
  }

  func type(_ keys: [UInt8]) {
    _ = keys.withUnsafeBytes { write(master, $0.baseAddress, $0.count) }
  }
  func type(_ keys: String) { type(Array(keys.utf8)) }
  func send(_ signal: Int32) { kill(process, signal) }

  private func read() {
    var ready = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
    guard poll(&ready, 1, 50) > 0 else { return }
    var buffer = [UInt8](repeating: 0, count: 65536)
    let count = Darwin.read(master, &buffer, buffer.count)
    if count > 0 { bytes.append(contentsOf: buffer[..<count]) }
  }

  func wait(until condition: () -> Bool) throws {
    let end = Date(timeIntervalSinceNow: deadline)
    while !condition() {
      guard Date() < end else { throw TimedOut(output: output) }
      read()
    }
  }

  func wait(for text: String) throws { try wait { output.contains(text) } }

  var frames: Int { output.components(separatedBy: "q to stop").count - 1 }

  /// The exit code, or 128 plus the signal that ended the program.
  func waitForExit() throws -> Int32 {
    var raw: Int32 = 0
    try wait { waitpid(process, &raw, WNOHANG) == process }
    status = raw
    read()
    return raw & 0x7F == 0 ? raw >> 8 & 0xFF : 128 + raw & 0x7F
  }

  var afterTheDashboard: String { output.components(separatedBy: leaveScreen).last ?? "" }

  func expectRestored() {
    #expect(output.components(separatedBy: "\u{1B}[?1000h").count == 2)
    #expect(output.components(separatedBy: "\u{1B}[?1000l").count == 2)
    #expect(output.components(separatedBy: enterScreen).count == 2)
    #expect(output.components(separatedBy: leaveScreen).count == 2)
    #expect(output.contains("settings restored: true"))
  }
}

@Test(arguments: ["q", "Q", "\u{3}"])
func aStopKeyEndsTheSessionAndRestoresTheTerminal(key: String) throws {
  let screen = try Terminal()
  try screen.wait(for: "q to stop")
  screen.type("x\u{1B}[A" + key)
  #expect(try screen.waitForExit() == 0)
  screen.expectRestored()
  #expect(screen.afterTheDashboard.contains(warmed))
  #expect(screen.afterTheDashboard.contains("Stopped."))
}

@Test func aClickInTheOldMouseFormatDoesNotStopTheSession() throws {
  let screen = try Terminal(["--target", "-20"])
  try screen.wait(for: "target -20 C")
  screen.type("\u{1B}[M qq\u{1B}[A")
  try screen.wait(for: "target -19 C")
  screen.type("q")
  #expect(try screen.waitForExit() == 0)
}

@Test func theArrowKeysChangeTheRunningSession() throws {
  let screen = try Terminal(["--target", "-20", "--minutes", "30"])
  try screen.wait(for: "target -20 C  ·  30:00 left")
  screen.type("\u{1B}[B")
  try screen.wait(for: "target -21 C")
  screen.type("\u{1B}[C")
  try screen.wait(for: "target -21 C  ·  34:5")
  screen.type("r")
  try screen.wait(for: "target -20 C  ·  29:5")
  screen.type("q")
  #expect(try screen.waitForExit() == 0)
  screen.expectRestored()
}

@Test func theTerminalIsRestoredWhenTheTimeIsUp() throws {
  let screen = try Terminal(["--minutes", "0.02"])
  #expect(try screen.waitForExit() == 0)
  screen.expectRestored()
  #expect(screen.afterTheDashboard.contains(warmed))
  #expect(screen.afterTheDashboard.contains("Time is up."))
}

@Test func theTerminalIsRestoredWhenTheProgramIsTerminated() throws {
  let screen = try Terminal()
  try screen.wait(for: "q to stop")
  screen.send(SIGTERM)
  #expect(try screen.waitForExit() == 128 + SIGTERM)
  screen.expectRestored()
}

@Test func ctrlSDoesNotFreezeTheSession() throws {
  let screen = try Terminal()
  try screen.wait(for: "q to stop")
  screen.type("\u{13}")
  let frames = screen.frames
  try screen.wait { screen.frames >= frames + 2 }
  screen.type("q")
  #expect(try screen.waitForExit() == 0)
}

@Test func noKeyCanSuspendOrKillTheDashboard() throws {
  let screen = try Terminal()
  try screen.wait(for: "q to stop")
  var settings = termios()
  try #require(tcgetattr(screen.slave, &settings) == 0)
  let keys = withUnsafeBytes(of: &settings.c_cc) { [$0[Int(VSUSP)], $0[Int(VQUIT)]] }
  let off = UInt8(fpathconf(screen.slave, _PC_VDISABLE))
  #expect(keys == [off, off])
  // macOS suspends on Ctrl-Y too, as one of the "extended" keys.
  #expect(settings.c_lflag & tcflag_t(IEXTEN) == 0)
}

@Test(arguments: [false, true]) func noColorTurnsTheColorOff(noColor: Bool) throws {
  let screen = try Terminal(
    ["--minutes", "0.02"], environment: noColor ? ["NO_COLOR": "1"] : [:])
  #expect(try screen.waitForExit() == 0)
  #expect(screen.output.contains("38;5;") == !noColor)
}

@Test func theSetupShowsTheGivenOptionsEvenWhenErrorsGoElsewhere() throws {
  let screen = try Terminal(["--minutes", "0.02"], errorsTo: "/dev/null")
  #expect(try screen.waitForExit() == 0)
  #expect(screen.output.contains("[0 C]"))
  #expect(screen.output.contains("0.02 min"))
}

@Test(arguments: [
  ("0", "Already that warm  ·  heats only below 0 C"), ("50", "Ready to heat"),
])
func theSetupShowsHowWarmTheMacIsWithoutHeatingIt(target: String, words: String) throws {
  let screen = try Terminal(["--target", target], answers: [])
  try screen.wait(for: setupKeys)
  #expect(screen.output.contains("40.0 C") && screen.output.contains(words))
  #expect(!screen.output.contains("q to stop"))
}

@Test func aFailedReadingInTheSetupIsAnError() throws {
  let screen = try Terminal(answers: [], environment: ["FAKE_READINGS": "0"])
  #expect(try screen.waitForExit() == 1)
  screen.expectRestored()
  #expect(
    screen.afterTheDashboard.contains(
      "bonfire: cannot start: the temperature could not be read."))
}

@Test(arguments: ["0", "-5"]) func aTimeWithoutMinutesIsExplained(minutes: String) throws {
  let screen = try Terminal(answers: Array("\t\(minutes)\n\n".utf8))
  try screen.wait(for: "Nothing to do  ·  set more than 0 minutes")
  screen.type("q")
  #expect(try screen.waitForExit() == 0)
  #expect(!screen.output.contains("q to stop"))
  let piped = try runPiped(noHeat + ["--minutes", minutes])
  #expect(piped.code == 0)
  #expect(
    piped.output
      == "Nothing to do: Bonfire heats only when the time is more than 0 minutes.\n")
}

@Test func valuesFromTheSetupReplaceTheOptions() throws {
  let screen = try Terminal(["--minutes", "inf"], answers: Array("-5\n0.02\n\n".utf8))
  #expect(try screen.waitForExit() == 0)
  #expect(screen.output.contains("target -5 C"))
  #expect(screen.output.contains("Time is up."))
  screen.expectRestored()
}

@Test func aBadValueInTheSetupCanBeCorrected() throws {
  let screen = try Terminal(answers: Array("1-2\n".utf8))
  try screen.wait(for: "'1-2' is not a number  ·  type a number or inf")
  screen.type("\u{7F}\u{7F}\u{7F}-5\n0.02\n\n")
  #expect(try screen.waitForExit() == 0)
  #expect(screen.output.contains("target -5 C"))
}

@Test(arguments: ["q", "\tQ", "\u{3}", "\u{4}"])
func leavingTheSetupNeverStartsASession(keys: String) throws {
  let screen = try Terminal(answers: Array(keys.utf8))
  #expect(try screen.waitForExit() == 0)
  screen.expectRestored()
  #expect(screen.afterTheDashboard.contains("Stopped."))
  #expect(!screen.output.contains("q to stop"))
}

@Test func theSetupCanBeTerminated() throws {
  let screen = try Terminal(answers: [])
  try screen.wait(for: setupKeys)
  screen.send(SIGTERM)
  #expect(try screen.waitForExit() == 128 + SIGTERM)
  screen.expectRestored()
}

@Test func theDashboardShowsTheMatricesAndTheBattery() throws {
  let screen = try Terminal(["--minutes", "0.02"])
  #expect(try screen.waitForExit() == 0)
  #expect(screen.output.contains("CPU 1024 × 1024  ·  GPU 4096 × 4096  ·  on battery, 45%"))
}

private func runPiped(_ arguments: [String], interruptAfterFirstLine: Bool = false) throws
  -> (code: Int32, output: String, errors: String)
{
  let process = Process()
  process.executableURL = URL(filePath: command)
  process.arguments = arguments
  process.standardInput = FileHandle.nullDevice
  let (output, errors) = (Pipe(), Pipe())
  (process.standardOutput, process.standardError) = (output, errors)
  try process.run()
  var text = Data()
  if interruptAfterFirstLine {
    text = output.fileHandleForReading.availableData
    process.interrupt()
  }
  text += output.fileHandleForReading.readDataToEndOfFile()
  let problems = errors.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (
    process.terminationStatus, String(decoding: text, as: UTF8.self),
    String(decoding: problems, as: UTF8.self)
  )
}

@Test func pipedOutputStaysPlain() throws {
  let result = try runPiped(noHeat + ["--minutes", "0.01"])
  #expect(result.code == 0)
  #expect(result.output.hasPrefix("case  40.0 C"))
  #expect(result.output.contains("\n\(warmed)"))
  #expect(result.output.hasSuffix("Time is up.\n"))
  #expect(!result.output.contains("\u{1B}"))
  #expect(result.errors.isEmpty)
}

@Test func aLogEndsWithTheReasonForASafetyStop() throws {
  let process = Process()
  process.executableURL = URL(filePath: command)
  process.arguments = noHeat
  process.environment = ["FAKE_READINGS": "1"]
  process.standardInput = FileHandle.nullDevice
  let log = Pipe()
  (process.standardOutput, process.standardError) = (log, log)
  try process.run()
  let text = String(decoding: log.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  process.waitUntilExit()
  #expect(process.terminationStatus == 1)
  #expect(text.contains("\n\(warmed)"))
  #expect(text.hasSuffix("bonfire: Stopped: the temperature could not be read.\n"))
}

@Test func ctrlCStopsAPipedSession() throws {
  let result = try runPiped(noHeat, interruptAfterFirstLine: true)
  #expect(result.code == 0)
  #expect(result.output.contains("\n\(warmed)"))
  #expect(result.output.hasSuffix("Stopped.\n"))
}

@Test func aSecondCtrlCEndsASessionWhoseOutputIsStuck() throws {
  let process = Process()
  process.executableURL = URL(filePath: command)
  process.arguments = noHeat
  process.standardInput = FileHandle.nullDevice
  // A full pipe that nobody reads, like `bonfire | less` left on its first page.
  let output = Pipe()
  let end = output.fileHandleForWriting.fileDescriptor
  let flags = fcntl(end, F_GETFL)
  _ = fcntl(end, F_SETFL, flags | O_NONBLOCK)
  while write(end, "x", 1) == 1 {}
  _ = fcntl(end, F_SETFL, flags)
  process.standardOutput = output
  try process.run()
  defer { kill(process.processIdentifier, SIGKILL) }
  for _ in 0..<2 {
    Thread.sleep(forTimeInterval: 1)
    process.interrupt()
  }
  let limit = Date(timeIntervalSinceNow: 5)
  while process.isRunning && Date() < limit { Thread.sleep(forTimeInterval: 0.05) }
  #expect(!process.isRunning)
}

@Test func helpAndMistakesNeverStartASession() throws {
  let help = try runPiped(["--help"])
  #expect(help.code == 0 && help.output.hasPrefix("usage: bonfire"))
  let mistake = try runPiped(["--target", "hot"])
  #expect(mistake.code == 2 && mistake.output.isEmpty)
  #expect(mistake.errors.contains("bonfire: argument --target: 'hot' is not a number"))
}
