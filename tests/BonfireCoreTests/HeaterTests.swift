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

@Test func theHeatEndsWhenTheControlLoopGoesQuiet() {
  let counter = Counter()
  let heater = Heater(workers: [counter.worker])
  defer { heater.stop() }
  heater.setEffort(1, lifetime: 0.2)
  let started = waitUntil { counter.runs.load(ordering: .relaxed) > 0 }
  #expect(started)
  Thread.sleep(forTimeInterval: 0.5)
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

@Test func stoppingDoesNotWaitForeverForAStuckWorker() {
  let (stuck, release) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
  let heater = Heater(workers: [
    {
      {
        stuck.signal()
        release.wait()
        return true
      }
    }
  ])
  heater.setEffort(1)
  stuck.wait()
  let start = ContinuousClock.now
  heater.stop(patience: 0.1)
  #expect(ContinuousClock.now - start < .seconds(5))
  release.signal()
}

@Test(arguments: [0.05, 0.3, 0.6, 0.95, 1], [0.005, 0.05, 0.15])
func restsMakeUpForLongWork(effort: Double, piece: Double) {
  var (overrun, worked, passed) = (0.0, 0.0, 0.0)
  for _ in 0..<1000 {
    var busy = 0.0
    while busy < busySeconds(effort) - overrun { busy += piece }
    let length = max(busy, 0.1)
    overrun = overrunSeconds(after: overrun, effort: effort, worked: busy, length: length)
    worked += busy
    passed += length
  }
  #expect(abs(worked / passed - effort) < 0.06)
}

@Test func longWorkStillKeepsToALowEffort() {
  let runs = Atomic(0)
  let heater = Heater(workers: [
    {
      {
        runs.add(1, ordering: .relaxed)
        Thread.sleep(forTimeInterval: 0.05)
        return true
      }
    }
  ])
  heater.setEffort(0.1)
  Thread.sleep(forTimeInterval: 1.5)
  heater.stop()
  // One run is due every 0.5 seconds. Without the longer rests there is one in every cycle.
  #expect((1...5).contains(runs.load(ordering: .relaxed)))
}

/// SplitMix64, so that the tests always see the same random numbers.
private struct Seeded: RandomNumberGenerator {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

@Test func theProcessorWorkFollowsItsRandomSeedAndStaysFinite() {
  func numbers(seed: UInt64) -> [[Float]] {
    var random = Seeded(state: seed)
    var arithmetic = RandomArithmetic(size: 16, using: &random)
    return (0..<5).map { _ in
      #expect(arithmetic.run().isFinite)
      return arithmetic.a + arithmetic.b + arithmetic.c
    }
  }
  let first = numbers(seed: 1)
  #expect(Set(first).count == first.count)
  #expect(first == numbers(seed: 1))
  #expect(first != numbers(seed: 2))
}

@Test func theProcessorWorkIsASquareMatrixProductPlusAMatrix() {
  let size = 16
  var random = Seeded(state: 1)
  var arithmetic = RandomArithmetic(size: size, using: &random)
  _ = arithmetic.run()
  #expect(arithmetic.result.count == size * size)
  for row in 0..<size {
    for column in 0..<size {
      var expected = arithmetic.c[row * size + column]
      for k in 0..<size {
        expected += arithmetic.a[row * size + k] * arithmetic.b[k * size + column]
      }
      #expect(abs(arithmetic.result[row * size + column] - expected) < 1e-5)
    }
  }
}
