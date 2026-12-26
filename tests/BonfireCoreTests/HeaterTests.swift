import Foundation
import Synchronization
import Testing

@testable import BonfireCore

private func waitUntil(_ condition: () -> Bool) -> Bool {
  let deadline = Date(timeIntervalSinceNow: 10)
  while !condition() && Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
  return condition()
}

@Test(arguments: [(0.0, 0.0), (0.5, 0.05), (1, 0.1)])
func busyShareOfEachCycle(effort: Double, busy: Double) {
  #expect(abs(busySeconds(effort) - busy) < 1e-9)
}

/// Counts what a worker does without heating anything.
private final class Counter: Sendable {
  let runs = Atomic(0)
  let works: Bool
  init(works: Bool = true) { self.works = works }

  func worker() -> () -> Bool {
    {
      self.runs.add(1, ordering: .relaxed)
      Thread.sleep(forTimeInterval: 0.001)
      return self.works
    }
  }
}

@Test func workersWaitForEffortAndEndOnStop() {
  let counter = Counter()
  let heater = Heater(workers: [counter.worker, counter.worker])
  Thread.sleep(forTimeInterval: 0.3)
  #expect(counter.runs.load(ordering: .relaxed) == 0)
  heater.setEffort(1)
  let started = waitUntil { counter.runs.load(ordering: .relaxed) > 2 }
  #expect(started)
  #expect(heater.isHeating)
  heater.stop()
  let after = counter.runs.load(ordering: .relaxed)
  Thread.sleep(forTimeInterval: 0.3)
  #expect(counter.runs.load(ordering: .relaxed) == after)
}

@Test func aFailedWorkerIsNoticed() {
  let heater = Heater(workers: [Counter(works: false).worker])
  defer { heater.stop() }
  #expect(heater.isHeating)
  heater.setEffort(1)
  let noticed = waitUntil { !heater.isHeating }
  #expect(noticed)
}

@Test func theProcessorWorkIsRandomAndStaysFinite() {
  var (first, second) = (RandomArithmetic(), RandomArithmetic())
  let results = (0..<50).flatMap { _ in [first.run(), second.run()] }
  #expect(results.allSatisfy { $0.isFinite })
  #expect(Set(results).count == results.count)
}
