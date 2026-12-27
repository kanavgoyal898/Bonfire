import Testing

@testable import BonfireCore

private let caseC = 31.3

/// Presses keys as a terminal sends them, and returns the first outcome.
@discardableResult
private func press(_ keys: String, _ setup: inout Setup) -> Setup.Outcome? {
  var reader = KeyReader()
  for key in reader.keys(in: Array(keys.utf8)) {
    if let outcome = setup.press(key, case: caseC) { return outcome }
  }
  return nil
}

@Test func enterStartsWithTheGivenOptions() {
  var setup = Setup(Options(target: 36.5, minutes: 30))
  #expect(press("\n", &setup) == .start)
  #expect(setup.options == Options(target: 36.5, minutes: 30))
}

@Test func exactValuesCanBeTyped() {
  var setup = Setup(Options())
  // The first Enter accepts a typed value and goes to the other one, so it never starts early.
  #expect(press("36.5\n", &setup) == nil)
  #expect(setup.options.target == 36.5 && setup.selected == .time)
  #expect(press("0.5\n", &setup) == nil)
  #expect(setup.options.minutes == 0.5)
  #expect(press("\n", &setup) == .start)
}

@Test func tabSwitchesAndKeepsWhatWasTyped() {
  var setup = Setup(Options(target: 35))
  press("\t45\t", &setup)
  #expect(setup.options == Options(target: 35, minutes: 45))
  #expect(setup.selected == .target)
}

@Test func theArrowsWorkAsInASession() {
  var setup = Setup(Options())
  press("\u{1B}[B", &setup)
  #expect(setup.options.target == 32 && setup.selected == .target)
  press("\u{1B}[D\u{1B}[C", &setup)
  #expect(setup.options.minutes == 35 && setup.selected == .time)
  press("r", &setup)
  #expect(setup.options == Options())
}

@Test func anArrowAcceptsTheTypedValueFirst() {
  var setup = Setup(Options())
  press("36.5\u{1B}[A", &setup)
  #expect(setup.options.target == 37.5)
}

@Test func backspaceEditsTheValueAndEmptyKeepsIt() {
  var setup = Setup(Options(target: 36.5))
  press("\u{7F}\u{7F}", &setup)
  #expect(setup.typed == "36")
  press("\u{7F}\u{7F}\u{7F}\t", &setup)
  #expect(setup.options.target == 36.5)
}

@Test func infTakesALimitAway() {
  var setup = Setup(Options(target: 35, minutes: 30))
  press("inf\ninf\n", &setup)
  #expect(setup.options == Options())
}

@Test(arguments: ["1-2", ".", "nif", "--5", "36,5", "1e1x", "35 C"])
func aMistakeIsExplainedAndCanBeFixed(text: String) {
  var setup = Setup(Options(target: 35))
  #expect(press(text + "\n\n", &setup) == nil)
  #expect(setup.note(case: caseC).first == "'\(text)' is not a number")
  #expect(setup.options.target == 35 && setup.selected == .target)
  press(String(repeating: "\u{7F}", count: text.count) + "36\n", &setup)
  #expect(setup.options.target == 36 && setup.note(case: caseC).isEmpty)
}

@Test func aCharacterFromAnotherAlphabetIsNotDroppedSilently() {
  var setup = Setup(Options(target: 35))
  press("3\u{E9}6\n", &setup)
  #expect(setup.options.target == 35 && !setup.note(case: caseC).isEmpty)
}

@Test func longInputStopsAtTheWidthOfItsColumn() {
  var setup = Setup(Options())
  press("123456789012345", &setup)
  #expect(setup.typed == "12345678")
}

@Test(arguments: [0.0, -5]) func withoutTimeThereIsNothingToStart(minutes: Double) {
  var setup = Setup(Options(minutes: minutes))
  #expect(press("\n", &setup) == nil)
  #expect(setup.note(case: caseC) == ["Nothing to do", "set more than 0 minutes"])
}

@Test(arguments: [(31.3, true), (20, true), (31.4, false), (.infinity, false)])
func aTargetThatIsAlreadyReachedIsExplained(target: Double, explained: Bool) {
  let note = Setup(Options(target: target)).note(case: caseC)
  #expect(
    note == (explained ? ["Already that warm", "heats only below \(short(target)) C"] : []))
}

@Test(arguments: ["q", "Q", "\u{4}", "36q"]) func theSetupCanBeLeft(keys: String) {
  var setup = Setup(Options())
  #expect(press(keys, &setup) == .quit)
}

@Test func mouseAndOtherSpecialKeysTypeNothing() {
  var setup = Setup(Options())
  press("\u{1B}[<64;10;5M\u{1B}[M 11\u{1B}[3~\u{1B}[15~\u{1B}[1;2A", &setup)
  #expect(setup.typed == nil)
}
