import Testing

@testable import BonfireCore

@Test func withoutOptionsThereAreNoLimits() throws {
  #expect(try parse([]) == .run(Options(target: .infinity, minutes: .infinity)))
}

@Test(arguments: [("-40", -40.0), ("0", 0), ("36.5", 36.5), ("5000", 5000), ("inf", .infinity)])
func anyNumberIsAccepted(text: String, value: Double) throws {
  let expected = Command.run(Options(target: value, minutes: value))
  #expect(try parse(["--target", text, "--minutes", text]) == expected)
  #expect(try parse(["--target=\(text)", "--minutes=\(text)"]) == expected)
}

@Test(arguments: ["--target", "--minutes"], ["hot", "", "nan", "35 C"])
func valuesThatAreNotNumbersAreRejected(option: String, value: String) {
  #expect(throws: UsageError("argument \(option): '\(value)' is not a number")) {
    try parse([option, value])
  }
}

@Test func controlCharactersInAnErrorAreEscaped() {
  #expect(throws: UsageError("argument --target: '\\u{1B}[2J' is not a number")) {
    try parse(["--target", "\u{1B}[2J"])
  }
}

@Test func aMissingValueAndAnUnknownOptionAreRejected() {
  #expect(throws: UsageError("argument --target: a value is missing")) { try parse(["--target"]) }
  #expect(throws: UsageError("unknown argument '--taget'")) { try parse(["--taget", "35"]) }
}

@Test(arguments: ["-h", "--help"]) func helpIsRecognized(option: String) throws {
  #expect(try parse([option]) == .help)
}
