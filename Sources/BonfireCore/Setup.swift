// The choices before a session: the target and the time.

import Foundation

/// Longer input would not fit in its column.
private let longestInput = 8

/// The setup screen's state. The arrows and `r` work as in a session, and exact values are typed.
struct Setup {
  enum Field { case target, time }
  enum Outcome { case start, quit }

  private let start: Options
  private(set) var options: Options
  private(set) var selected = Field.target
  /// What the user has typed for the selected field so far.
  private(set) var typed: String?
  private var mistake: String?

  init(_ options: Options) { (start, self.options) = (options, options) }

  mutating func press(_ key: Key, case caseC: Double) -> Outcome? {
    mistake = nil
    switch key {
    case .control(.stop), .endOfInput: return .quit
    case .control(.reset): (options, typed) = (start, nil)
    case .control(let control):
      guard accept() else { return nil }
      options = options.changed(by: control, start: start, case: caseC, elapsed: 0)
      selected = control == .warmer || control == .cooler ? .target : .time
    case .tab: if accept() { switchField() }
    case .enter:
      let wasTyping = typed != nil
      guard accept() else { return nil }
      if wasTyping { switchField() } else if options.minutes > 0 { return .start }
    case .backspace: typed = String((typed ?? (value.isFinite ? short(value) : "")).dropLast())
    case .character(let character):
      typed = String(((typed ?? "") + String(character)).prefix(longestInput))
    }
    return nil
  }

  private var value: Double { selected == .target ? options.target : options.minutes }

  private mutating func switchField() { selected = selected == .target ? .time : .target }

  /// Take over what was typed. Nothing typed keeps the value.
  private mutating func accept() -> Bool {
    guard let text = typed, !text.isEmpty else {
      typed = nil
      return true
    }
    do {
      let value = try number(text)
      if selected == .target { options.target = value } else { options.minutes = value }
      typed = nil
      return true
    } catch {
      mistake = error.message
      return false
    }
  }

  /// What the user should know about the choices, in parts.
  func note(case caseC: Double) -> [String] {
    if let mistake { return [mistake, "type a number or inf"] }
    if options.minutes <= 0 { return ["Nothing to do", "set more than 0 minutes"] }
    if options.target <= caseC {
      return ["Already that warm", "heats only below \(short(options.target)) C"]
    }
    return []
  }
}
