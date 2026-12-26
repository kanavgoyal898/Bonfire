import Foundation
import Testing

@testable import BonfireCore

@Test func caseIsTheBatteryMedianAndChipIsTheHottestDie() throws {
  let samples = [
    ("gas gauge battery", 34.0), ("gas gauge battery", 35), ("gas gauge battery", 36.5),
    ("PMU tdie1", 60), ("PMU tdie2", 71.5), ("NAND CH0 temp", 90),
  ]
  #expect(try summarize(samples) == Reading(case: 35, chip: 71.5))
}

@Test func anEvenNumberOfBatterySensorsUsesTheMiddleOfTheTwo() throws {
  let samples = [("gas gauge battery", 34.0), ("gas gauge battery", 35), ("PMU tdie1", 60)]
  #expect(try summarize(samples) == Reading(case: 34.5, chip: 60))
}

@Test(
  arguments: [
    [],
    [("gas gauge battery", 34.0)],
    [("gas gauge battery", 0), ("PMU tdie1", 60)],
    [("gas gauge battery", .nan), ("PMU tdie1", 60)],
    [("gas gauge battery", -200), ("PMU tdie1", 60)],
  ] as [[(String, Double)]])
func missingOrImpossibleReadingsAreErrors(samples: [(String, Double)]) {
  #expect(throws: SensorError.self) { try summarize(samples) }
}

@Test func temperaturesBelowFreezingAreReal() throws {
  let samples = [("gas gauge battery", -5.0), ("PMU tdie1", -2), ("PMU tdie2", 0)]
  #expect(try summarize(samples) == Reading(case: -5, chip: -2))
}

@Test func oneCoarseBatterySensorDoesNotMoveTheCaseTemperature() throws {
  func reading(_ coarse: Double) throws -> Reading {
    let battery = [34.1, 34.2, 34.2, 34.2, 34.3, coarse].map { ("gas gauge battery", $0) }
    return try summarize(battery + [("PMU tdie1", 60)])
  }
  #expect(try reading(34) == reading(35))
}

/// Whether macOS lists an idle sleep assertion of this process.
private func holdsSleepOff() throws -> Bool {
  let pmset = Process()
  pmset.executableURL = URL(filePath: "/usr/bin/pmset")
  pmset.arguments = ["-g", "assertions"]
  let output = Pipe()
  pmset.standardOutput = output
  try pmset.run()
  let listed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  let own = "pid \(ProcessInfo.processInfo.processIdentifier)("
  return listed.split(separator: "\n").contains {
    $0.contains(own) && $0.contains("PreventUserIdleSystemSleep") && $0.contains(awakeReason)
  }
}

@Test func theMacStaysAwakeOnlyDuringTheSession() throws {
  #expect(try !holdsSleepOff())
  let during = try keepingAwake { try holdsSleepOff() }
  #expect(during)
  #expect(try !holdsSleepOff())
}
