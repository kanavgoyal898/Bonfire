import Foundation

let awakeReason = "Bonfire is heating the Mac"

/// Prevent idle sleep while `body` runs. The display may still turn off, and closing the lid
/// still puts the Mac to sleep. macOS ends this by itself if Bonfire is killed.
func keepingAwake<Result>(_ body: () throws -> Result) rethrows -> Result {
  let activity = ProcessInfo.processInfo.beginActivity(
    options: .idleSystemSleepDisabled, reason: awakeReason)
  defer { ProcessInfo.processInfo.endActivity(activity) }
  return try body()
}
