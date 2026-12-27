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

/// The size a machine ends at, when a 1 x 1 product takes it this long.
private func settledSize(secondsForOne: Double, hiccupAt slowSize: Int? = nil) -> Int {
  var growth = MatrixGrowth()
  var hiccups = 0
  for _ in 0..<200 {
    var seconds = secondsForOne * pow(Double(growth.size), 3)
    if growth.size == slowSize && hiccups == 0 {
      seconds = 1
      hiccups += 1
    }
    growth.finished(in: seconds)
  }
  return growth.size
}

@Test(arguments: [(1.0, 1), (0.05, 1), (0.01, 2), (1e-9, 256), (1e-12, 4096), (1e-18, 262_144)])
func matricesGrowAsFarAsTheMachineAllows(secondsForOne: Double, size: Int) {
  #expect(settledSize(secondsForOne: secondsForOne) == size)
}

@Test func oneSlowProductDoesNotEndTheGrowth() {
  #expect(settledSize(secondsForOne: 1e-9, hiccupAt: 1) == 256)
  #expect(settledSize(secondsForOne: 1e-9, hiccupAt: 256) == 256)
}

@Test func matricesFollowTheMachineWhenItGetsBusyAndFreeAgain() {
  var growth = MatrixGrowth()
  func run(secondsForOne: Double) -> Int {
    for _ in 0..<200 { growth.finished(in: secondsForOne * pow(Double(growth.size), 3)) }
    return growth.size
  }
  #expect(run(secondsForOne: 1e-9) == 256)
  #expect(run(secondsForOne: 1e-7) == 64)
  // The next size must be sure to fit now: twice the size takes 8 times as long.
  #expect(run(secondsForOne: 1e-9) == 256)
  #expect(run(secondsForOne: 0.8e-9) == 256)
}

@Test(arguments: [(8, 8, 2048), (18, 11, 2048), (128, 16, 8192)])
func processorMatricesTakeAShareOfTheMemory(gigabytes: UInt64, workers: Int, largest: Int) {
  let memory = gigabytes << 30
  #expect(processorMatricesFit(size: largest, workers: workers, memory: memory))
  #expect(!processorMatricesFit(size: largest * 2, workers: workers, memory: memory))
}

@Test func matricesStayAtTheLastSizeThatTheMachineCanHold() {
  var (tried, done) = ([Int](), [Int]())
  let work = growingWorker { size in
    tried.append(size)
    guard size < 8 else { return nil }
    return {
      done.append(size)
      return true
    }
  }
  for _ in 0..<20 { #expect(work()) }
  #expect(tried == [1, 2, 4, 8, 4])
  #expect(done.last == 4)
}

@Test func aSizeThatFailsWhileGrowingIsNotAFailure() {
  var done = [Int]()
  let work = growingWorker { size in
    {
      done.append(size)
      return size < 8
    }
  }
  for _ in 0..<20 { #expect(work()) }
  #expect(done.last == 4)
}

@Test func aSizeThatWorkedBeforeMayFailLaterButABrokenMachineIsNoticed() {
  var (largestWorking, last) = (8, 0)
  let work = growingWorker { size in
    guard size <= 8 else { return nil }
    return {
      last = size
      return size <= largestWorking
    }
  }
  for _ in 0..<20 { #expect(work()) }
  #expect(last == 8)
  largestWorking = 4
  for _ in 0..<20 { #expect(work()) }
  #expect(last == 4)
  largestWorking = 0
  #expect((0..<20).contains { _ in !work() })
}

@Test func steppingBackGoesOnUntilASizeFits() {
  var (tried, done) = ([Int](), [Int]())
  let work = growingWorker { size in
    // Memory runs short after the largest size was tried.
    if tried.contains(8) && size == 4 { return nil }
    tried.append(size)
    return {
      done.append(size)
      if size == 8 { Thread.sleep(forTimeInterval: 0.15) }
      return true
    }
  }
  for _ in 0..<20 { #expect(work()) }
  #expect(tried == [1, 2, 4, 8, 2])
  #expect(done.last == 2)
}

@Test func aWorkerThatCannotStartOrFailsSaysSo() {
  #expect(!growingWorker { _ in nil }())
  #expect(!growingWorker { _ in { false } }())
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

@Test func theProcessorWorkFollowsItsRandomSeedAndStaysFinite() throws {
  func numbers(seed: UInt64) throws -> [[Float]] {
    var random = Seeded(state: seed)
    var arithmetic = try #require(RandomArithmetic(size: 16, using: &random))
    return (0..<5).map { _ in
      #expect(arithmetic.run().isFinite)
      return [arithmetic.a, arithmetic.b, arithmetic.c].flatMap { Array($0.numbers) }
    }
  }
  let first = try numbers(seed: 1)
  #expect(Set(first).count == first.count)
  #expect(try first == numbers(seed: 1))
  #expect(try first != numbers(seed: 2))
}

@Test(arguments: [1, 2, 4, 16])
func theProcessorWorkIsASquareMatrixProductPlusAMatrix(size: Int) throws {
  var random = Seeded(state: 1)
  var arithmetic = try #require(RandomArithmetic(size: size, using: &random))
  _ = arithmetic.run()
  let (a, b, c) = (arithmetic.a.numbers, arithmetic.b.numbers, arithmetic.c.numbers)
  #expect(arithmetic.result.numbers.count == size * size)
  #expect(!a.contains(0) && !b.contains(0) && !c.contains(0))
  for row in 0..<size {
    for column in 0..<size {
      var expected = c[row * size + column]
      for k in 0..<size { expected += a[row * size + k] * b[k * size + column] }
      #expect(abs(arithmetic.result.numbers[row * size + column] - expected) < 1e-5)
    }
  }
}

@Test func aMatrixTooLargeForTheMemoryIsRefused() {
  #expect(Matrix(size: 1 << 28) == nil)
}
