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

@Test func arrowKeysAndRAreControls() {
  #expect(
    controls(in: Array("\u{1B}[A\u{1B}[B\u{1B}[C\u{1B}[D".utf8)) == [
      .warmer, .cooler, .longer, .shorter,
    ])
  #expect(controls(in: Array("\u{1B}OA r R".utf8)) == [.warmer, .reset, .reset])
  #expect(controls(in: Array("xA[B\u{1B}[Z\u{1B}[".utf8)) == [])
}

private func change(
  _ control: Control, _ options: Options, elapsed: Double = 0, start: Options = Options()
) -> Options {
  options.changed(by: control, start: start, case: 30.6, elapsed: elapsed)
}

@Test func theTargetMovesByOneDegree() {
  #expect(change(.warmer, Options(target: 35.5)).target == 36.5)
  #expect(change(.cooler, Options(target: 35.5)).target == 34.5)
  #expect(change(.warmer, Options()).target == .infinity)
}

@Test func theFirstStepDownFromNoTargetHoldsTheCurrentWarmth() {
  #expect(change(.cooler, Options()).target == 31)
}

@Test func theTimeMovesByFiveMinutes() {
  #expect(change(.longer, Options(minutes: 30)).minutes == 35)
  #expect(change(.shorter, Options(minutes: 30)).minutes == 25)
  #expect(change(.longer, Options()).minutes == .infinity)
}

@Test func theFirstStepDownFromNoTimeLimitLeavesHalfAnHour() {
  #expect(change(.shorter, Options(), elapsed: 600).minutes == 40)
}

@Test func lessTimeNeverEndsTheSessionAtOnce() {
  #expect(change(.shorter, Options(minutes: 30), elapsed: 25 * 60).minutes == 30)
  #expect(change(.shorter, Options(minutes: 30), elapsed: 24 * 60).minutes == 25)
}

@Test func resetGoesBackToTheStartUnlessThatTimeIsOver() {
  let (start, now) = (Options(target: .infinity, minutes: 10), Options(target: 33, minutes: 30))
  #expect(change(.reset, now, elapsed: 60, start: start) == start)
  #expect(
    change(.reset, now, elapsed: 900, start: start) == Options(target: .infinity, minutes: 30))
}
