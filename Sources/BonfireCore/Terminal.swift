// Everything that talks to the terminal: signals, keys, the start menu and the dashboard.

import Foundation

/// Turns Ctrl-C and SIGTERM into bytes in a pipe, so that a wait for keys also sees them.
/// A signal handler may do almost nothing, but it may write to a pipe.
private nonisolated(unsafe) var signalPipe: (read: Int32, write: Int32) = (-1, -1)

enum Event: Equatable {
  case timeout
  case input([UInt8])
  case endOfInput
  case signal(Int32)
}

func catchSignals() {
  var ends: [Int32] = [0, 0]
  precondition(pipe(&ends) == 0, "no pipe for signals")
  signalPipe = (ends[0], ends[1])
  var action = sigaction()
  action.__sigaction_u.__sa_handler = { number in
    var byte = UInt8(number)
    write(signalPipe.write, &byte, 1)
  }
  // Only the first signal asks for an orderly stop. A second one ends the program at once, in
  // case it is stuck on output that nobody reads.
  action.sa_flags = SA_RESTART | Int32(bitPattern: UInt32(SA_RESETHAND))
  for number in [SIGINT, SIGTERM] { sigaction(number, &action, nil) }
}

/// Wait for a signal, and for keys if asked. Without a time limit it waits as long as it takes.
func waitForEvent(seconds: Double = .infinity, keys: Bool) -> Event {
  let end = SuspendingClock.now + .seconds(min(seconds, 1e9))
  while true {
    var sources = [pollfd(fd: signalPipe.read, events: Int16(POLLIN), revents: 0)]
    if keys { sources.append(pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)) }
    let left = (end - .now) / .milliseconds(1)
    guard left > 0 else { return .timeout }
    // Zero or less means a timeout or a signal; the next round finds out which.
    guard poll(&sources, nfds_t(sources.count), Int32(min(left.rounded(.up), 1e6))) > 0 else {
      continue
    }
    if sources[0].revents != 0 {
      var number: UInt8 = 0
      if read(signalPipe.read, &number, 1) == 1 { return .signal(Int32(number)) }
    } else {
      var buffer = [UInt8](repeating: 0, count: 1024)
      let count = read(STDIN_FILENO, &buffer, buffer.count)
      return count > 0 ? .input(Array(buffer[..<count])) : .endOfInput
    }
  }
}

func show(_ text: String) {
  print(text, terminator: "")
  fflush(stdout)
}

/// The user left before or during a session, or something terminated the program.
struct Left: Error { let signal: Int32? }

/// Ask for a number until the answer is one. An empty answer keeps the value.
private func ask(_ question: String, _ value: Double) throws(Left) -> Double {
  while true {
    show("\(question) [\(short(value))]: ")
    let event = waitForEvent(keys: true)
    guard case .input(let line) = event else {
      throw Left(signal: event == .signal(SIGTERM) ? SIGTERM : nil)
    }
    let answer = String(decoding: line, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if answer.isEmpty { return value }
    if answer.lowercased() == "q" { throw Left(signal: nil) }
    do { return try number(answer) } catch {
      print("\(error.message). Type a number, inf or q.")
    }
  }
}

/// Let the user change the options before the heating starts.
func menu(_ options: Options, case caseC: Double) throws(Left) -> Options {
  print("Bonfire: Enter keeps the value in brackets, inf means no limit, q quits.")
  print("The case is at \(fixed(caseC)) C now.")
  let target = try ask("Target in C", options.target)
  if target <= caseC {
    print(
      "The case is already that warm. Bonfire heats only when it cools below \(short(target)) C.")
  }
  return Options(target: target, minutes: try ask("Minutes", options.minutes))
}

/// Turns a special key off: _POSIX_VDISABLE, which Swift cannot import.
private let noKey: UInt8 = 0xFF

/// The live view. The terminal is put back by `close`.
final class Dashboard {
  static let tick = 1.0
  private let colored = ProcessInfo.processInfo.environment["NO_COLOR"] == nil
  private var history: [Double] = []
  private var settings = termios()

  init() {
    tcgetattr(STDIN_FILENO, &settings)
    var changed = settings
    changed.c_lflag &= ~tcflag_t(ECHO | ICANON)
    // Ctrl-S would block the next redraw, and with it every check on the heat.
    changed.c_iflag &= ~tcflag_t(IXON)
    // Ctrl-Z, Ctrl-Y on macOS, and Ctrl-\ would leave the shell on the dashboard's screen.
    changed.c_lflag &= ~tcflag_t(IEXTEN)
    withUnsafeMutableBytes(of: &changed.c_cc) { keys in
      keys[Int(VSUSP)] = noKey
      keys[Int(VQUIT)] = noKey
      keys[Int(VMIN)] = 1
      keys[Int(VTIME)] = 0
    }
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &changed)
    // Without mouse reports, many terminals turn the wheel into arrow keys, and scrolling would
    // change the target. The reports themselves are ignored.
    BonfireCore.show("\u{1B}[?1049h\u{1B}[?25l\u{1B}[?1000h\u{1B}[?1006h")
  }

  func close() {
    BonfireCore.show("\u{1B}[?1006l\u{1B}[?1000l\u{1B}[?25h\u{1B}[?1049l")
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &settings)
  }

  /// Add a value to the graph. Its values are one tick apart, so a redraw must not add one.
  func record(_ caseC: Double) { history.append(caseC) }

  func show(_ status: Status, target: Double) {
    var size = winsize()
    _ = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size)
    let lines = render(
      status, target: target, history: history, width: Int(size.ws_col), height: Int(size.ws_row))
    // Clearing comes before the text: after a full line it would erase the last character.
    let text = lines.map { line in
      "\u{1B}[K" + (colored ? paint(line) : line.map(\.text).joined())
    }
    BonfireCore.show("\u{1B}[H" + text.joined(separator: "\r\n"))
  }
}
