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
