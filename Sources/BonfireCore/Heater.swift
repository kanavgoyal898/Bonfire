// Heat: threads that keep the CPU and the GPU busy with random numbers.

import Foundation
import Metal
import MetalPerformanceShaders
import Synchronization

private let cycleSeconds = 0.1
private let stopSeconds = 2.0
/// Three of the longest waits between two checks of the control loop.
private let effortSeconds = 15.0
private let randomSteps = 20_000
/// Enough independent work to keep all of a core's arithmetic units busy: with a quarter of it,
/// an M3 Pro drew about 3 W less.
private let randomLanes = 8
/// One product takes a few milliseconds, short enough for the screen to keep drawing.
private let matrixSize = 2048

/// How long a worker computes in each cycle. It sleeps for the rest.
func busySeconds(_ effort: Double) -> Double { effort * cycleSeconds }

/// Does a small piece of work and returns false when it fails.
package typealias Work = () -> Bool

/// Runs each worker on its own thread, at zero effort until told otherwise.
final class Heater: Sendable {
  private let effort = Atomic(0.0)
  /// Uptime in nanoseconds.
  private let effortEnds = Atomic<UInt64>(0)
  private let running = Atomic(true)
  private let healthy = Atomic(true)
  private let threads = DispatchGroup()

  /// Each worker is made on its own thread, so its state is never shared.
  init(workers: [@Sendable () -> Work]) {
    for makeWork in workers {
      threads.enter()
      let thread = Thread { [self] in
        heat(makeWork())
        threads.leave()
      }
      thread.qualityOfService = .userInitiated
      thread.start()
    }
  }

  var isHeating: Bool { healthy.load(ordering: .relaxed) }

  /// The effort ends by itself unless it is set again, so a control loop that is stuck, for
  /// example on output that nobody reads, cannot leave the heat on without its checks.
  func setEffort(_ value: Double, lifetime: Double = effortSeconds) {
    let ends = DispatchTime.now() + lifetime
    effortEnds.store(ends.uptimeNanoseconds, ordering: .relaxed)
    effort.store(value, ordering: .relaxed)
  }

  private var currentEffort: Double {
    let isFresh = DispatchTime.now().uptimeNanoseconds < effortEnds.load(ordering: .relaxed)
    return isFresh ? effort.load(ordering: .relaxed) : 0
  }

  /// Returns when every worker has ended, or when its patience does: a stalled GPU may never
  /// answer, and a worker that is still stuck ends with the program.
  func stop(patience: Double = stopSeconds) {
    running.store(false, ordering: .relaxed)
    _ = threads.wait(timeout: .now() + patience)
  }

  private func heat(_ work: Work) {
    while running.load(ordering: .relaxed) {
      let start = ContinuousClock.now
      let busy = Duration.seconds(busySeconds(currentEffort))
      while ContinuousClock.now - start < busy {
        guard autoreleasepool(invoking: work) else {
          healthy.store(false, ordering: .relaxed)
          return
        }
      }
      Thread.sleep(
        until: Date(timeIntervalSinceNow: (.seconds(cycleSeconds) - (.now - start)) / .seconds(1)))
    }
  }
}

/// Four random number generators side by side, and four values that they keep changing.
private struct RandomLane {
  private var random: SIMD4<UInt32>
  private(set) var values: SIMD4<Float>

  init(using seed: inout some RandomNumberGenerator) {
    random = .random(in: 1...UInt32.max, using: &seed)
    values = .random(in: 0...1, using: &seed)
  }

  @inline(__always)
  mutating func step() {
    // Xorshift, a random number generator made of three shifts.
    random ^= random &<< 13
    random ^= random &>> 17
    random ^= random &<< 5
    // Any 23 random bits under this exponent are a number from 1 to 2.
    let fresh = unsafeBitCast(random &>> 9 | 0x3F80_0000, to: SIMD4<Float>.self)
    // A factor below one half keeps the values from growing without end.
    values = fresh.addingProduct(values, fresh * 0.25)
  }
}

/// CPU work: every step makes new random numbers and multiplies and adds with them.
struct RandomArithmetic {
  private var lanes: [RandomLane]

  init(using seed: inout some RandomNumberGenerator) {
    lanes = []
    for _ in 0..<randomLanes { lanes.append(RandomLane(using: &seed)) }
  }

  mutating func run() -> Float {
    for _ in 0..<randomSteps {
      for lane in 0..<randomLanes { lanes[lane].step() }
    }
    return lanes.reduce(0) { $0 + $1.values.sum() }
  }

  static func worker() -> Work {
    var seed = SystemRandomNumberGenerator()
    var arithmetic = RandomArithmetic(using: &seed)
    return { arithmetic.run().isFinite }
  }
}

/// GPU work: fill a matrix with new random numbers, then multiply it by itself.
func randomMatrixWorker() -> Work {
  let bytes = matrixSize * MemoryLayout<Float>.stride
  guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
    let input = device.makeBuffer(length: matrixSize * bytes, options: .storageModePrivate),
    let output = device.makeBuffer(length: matrixSize * bytes, options: .storageModePrivate)
  else { return { false } }
  let shape = MPSMatrixDescriptor(
    rows: matrixSize, columns: matrixSize, rowBytes: bytes, dataType: .float32)
  let factor = MPSMatrix(buffer: input, descriptor: shape)
  let product = MPSMatrix(buffer: output, descriptor: shape)
  let fill = MPSMatrixRandomPhilox(
    device: device, destinationDataType: .float32, seed: Int.random(in: 0...Int(Int32.max)),
    distributionDescriptor: .uniformDistributionDescriptor(withMinimum: -1, maximum: 1))
  let multiply = MPSMatrixMultiplication(
    device: device, resultRows: matrixSize, resultColumns: matrixSize,
    interiorColumns: matrixSize)
  return {
    guard let commands = queue.makeCommandBuffer() else { return false }
    fill.encode(commandBuffer: commands, destinationMatrix: factor)
    multiply.encode(
      commandBuffer: commands, leftMatrix: factor, rightMatrix: factor, resultMatrix: product)
    commands.commit()
    commands.waitUntilCompleted()
    return commands.status == .completed
  }
}
