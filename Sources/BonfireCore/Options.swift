struct Options: Equatable {
  var target = Double.infinity
  var minutes = Double.infinity
}

enum Command: Equatable {
  case run(Options)
  case help
}

struct UsageError: Error, Equatable {
  let message: String
  init(_ message: String) { self.message = message }
}

let usage = """
  usage: bonfire [-h] [--target C] [--minutes M]

  Warm a cold MacBook by running heavy computation. Press q or Ctrl-C to stop.

  options:
    -h, --help   show this help message and exit
    --target C   case temperature to reach, in Celsius (default: no target, full effort)
    --minutes M  how long to heat (default: until you stop it)
  """

/// Text in quotes, with control characters escaped so that they cannot reach the terminal.
func quoted(_ text: String) -> String {
  let safe = text.unicodeScalars.map { scalar in
    switch scalar.properties.generalCategory {
    case .control, .format: scalar.escaped(asASCII: true)
    default: String(scalar)
    }
  }
  return "'\(safe.joined())'"
}

func number(_ text: String) throws(UsageError) -> Double {
  guard let value = Double(text), !value.isNaN else {
    throw UsageError("\(quoted(text)) is not a number")
  }
  return value
}

/// Read the command line, without the program's own name.
func parse(_ arguments: [String]) throws(UsageError) -> Command {
  var options = Options()
  var rest = arguments[...]
  while let argument = rest.popFirst() {
    if argument == "-h" || argument == "--help" { return .help }
    let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
    let name = String(parts[0])
    guard name == "--target" || name == "--minutes" else {
      throw UsageError("unknown argument \(quoted(argument))")
    }
    guard let text = parts.count > 1 ? String(parts[1]) : rest.popFirst() else {
      throw UsageError("argument \(name): a value is missing")
    }
    let value: Double
    do { value = try number(text) } catch {
      throw UsageError("argument \(name): \(error.message)")
    }
    if name == "--target" { options.target = value } else { options.minutes = value }
  }
  return .run(options)
}

/// A key that changes or stops the running session.
enum Control { case warmer, cooler, longer, shorter, reset, stop }

/// A key as the setup screen sees it. A session uses only the controls.
enum Key: Equatable {
  case control(Control)
  case enter, tab, backspace, endOfInput
  /// A part of what should be a number or inf.
  case character(Character)
}

private let arrows: [UInt8: Control] = [
  UInt8(ascii: "A"): .warmer, UInt8(ascii: "B"): .cooler,
  UInt8(ascii: "C"): .longer, UInt8(ascii: "D"): .shorter,
]

/// Finds the controls among typed keys. An arrow is ESC [ A, or ESC O A in some terminal modes.
/// Other special keys and the mouse send longer sequences, which can end in any letter.
struct KeyReader {
  private enum Place {
    case outside, afterEscape, afterBracket, inSequence
    case inClick(left: Int)
  }
  /// Kept between reads, because a slow connection can deliver a sequence in parts.
  private var place = Place.outside

  mutating func keys(in bytes: [UInt8]) -> [Key] { bytes.compactMap { key($0) } }

  mutating func controls(in bytes: [UInt8]) -> [Control] {
    keys(in: bytes).compactMap { key in
      if case .control(let control) = key { control } else { nil }
    }
  }

  private mutating func key(_ key: UInt8) -> Key? {
    let before = place
    place = .outside
    switch (before, key) {
    case (_, 0x1B): place = .afterEscape
    case (.afterEscape, UInt8(ascii: "[")): place = .afterBracket
    case (.afterEscape, UInt8(ascii: "O")): place = .inSequence
    // Old terminals, such as the `screen` of macOS, send a click as ESC [ M and three raw bytes.
    case (.afterBracket, UInt8(ascii: "M")): place = .inClick(left: 3)
    case (.inClick(let left), _): place = left > 1 ? .inClick(left: left - 1) : .outside
    case (.afterBracket, 0x40...0x7E), (.inSequence, 0x40...0x7E):
      return arrows[key].map { .control($0) }
    case (.afterBracket, _), (.inSequence, _): place = .inSequence
    case (_, UInt8(ascii: "r")), (_, UInt8(ascii: "R")): return .control(.reset)
    case (_, UInt8(ascii: "q")), (_, UInt8(ascii: "Q")): return .control(.stop)
    case (_, 0x0A), (_, 0x0D): return .enter
    case (_, 0x09): return .tab
    case (_, 0x08), (_, 0x7F): return .backspace
    case (_, 0x04): return .endOfInput
    default:
      // Anything visible counts, so that 36,5 is a mistake and not 365. Bytes of other alphabets
      // only have to make the number invalid.
      return key < 0x20 ? nil : .character(key < 0x7F ? Character(UnicodeScalar(key)) : "?")
    }
    return nil
  }
}

private let targetStepC = 1.0
private let timeStepMinutes = 5.0
/// The time left after the first step down from no time limit.
private let firstTimeLimitMinutes = 30.0
/// Only q ends a session: a key that sets the time leaves at least this much.
private let leastTimeMinutes = 1.0

extension Options {
  /// The options after a key, for a session that started with `start`.
  func changed(by control: Control, start: Options, case caseC: Double, elapsed: Double)
    -> Options
  {
    var new = self
    let elapsedMinutes = elapsed / 60
    let earliestEnd = elapsedMinutes + leastTimeMinutes
    switch control {
    case .warmer: new.target += targetStepC
    case .cooler:
      // Without a target there is nothing to step down from, so hold the warmth of now.
      new.target = target == .infinity ? caseC.rounded(.up) : target - targetStepC
    case .longer: new.minutes += timeStepMinutes
    case .shorter:
      if minutes == .infinity {
        new.minutes = elapsedMinutes + firstTimeLimitMinutes
      } else if minutes - timeStepMinutes >= earliestEnd {
        new.minutes -= timeStepMinutes
      }
    case .reset:
      new.target = start.target
      if start.minutes >= earliestEnd { new.minutes = start.minutes }
    case .stop: break
    }
    return new
  }
}
