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

/// A key that changes the running session.
enum Control { case warmer, cooler, longer, shorter, reset }

private let arrows: [Character: Control] = [
  "A": .warmer, "B": .cooler, "C": .longer, "D": .shorter,
]

/// The controls among typed keys. An arrow is ESC [ A, or ESC O A in some terminal modes.
func controls(in keys: [UInt8]) -> [Control] {
  let text = Array(String(decoding: keys, as: UTF8.self))
  return text.indices.compactMap { index in
    if text[index] == "r" || text[index] == "R" { return .reset }
    guard index >= 2, text[index - 2] == "\u{1B}", "[O".contains(text[index - 1]) else {
      return nil
    }
    return arrows[text[index]]
  }
}

private let targetStepC = 1.0
private let timeStepMinutes = 5.0
/// The time left after the first step down from no time limit.
private let firstTimeLimitMinutes = 30.0

extension Options {
  /// The options after a key, for a session that started with `start`.
  func changed(by control: Control, start: Options, case caseC: Double, elapsed: Double)
    -> Options
  {
    var new = self
    let elapsedMinutes = elapsed / 60
    switch control {
    case .warmer: new.target += targetStepC
    case .cooler:
      // Without a target there is nothing to step down from, so hold the warmth of now.
      new.target = target == .infinity ? caseC.rounded(.up) : target - targetStepC
    case .longer: new.minutes += timeStepMinutes
    case .shorter:
      if minutes == .infinity {
        new.minutes = elapsedMinutes + firstTimeLimitMinutes
      } else if minutes - elapsedMinutes > timeStepMinutes {
        // Only q ends a session; less time never does.
        new.minutes -= timeStepMinutes
      }
    case .reset:
      new.target = start.target
      if start.minutes > elapsedMinutes { new.minutes = start.minutes }
    }
    return new
  }
}
