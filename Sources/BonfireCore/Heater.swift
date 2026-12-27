// Heat: threads that keep the CPU and the GPU busy with random numbers.

import Accelerate
import Foundation
import Metal
import MetalPerformanceShaders
import Synchronization

private let cycleSeconds = 0.1
private let stopSeconds = 2.0
/// Three of the longest waits between two checks of the control loop.
private let effortSeconds = 15.0
/// The largest powers of two whose products fit in one cycle, so that the workers soon follow a
/// change of effort: on an M3 Pro they take up to about 55 ms. Twice the size took up to 272 ms
/// on the CPU and 371 ms on the GPU.
let processorMatrixSize = 512
private let graphicsMatrixSize = 4096

/// How long a worker computes in each cycle. It sleeps for the rest.
func busySeconds(_ effort: Double) -> Double { effort * cycleSeconds }

/// How far a worker is over its share of the time. Work is not cut short, so a long piece can
/// overrun a cycle's share, and the next cycles rest until it is made up for.
func overrunSeconds(after before: Double, effort: Double, worked: Double, length: Double) -> Double
{
  max(0, before + worked - effort * length)
}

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
    var overrun = 0.0
    while running.load(ordering: .relaxed) {
      let start = ContinuousClock.now
      let effort = currentEffort
      let busy = Duration.seconds(busySeconds(effort) - overrun)
      while ContinuousClock.now - start < busy {
        guard autoreleasepool(invoking: work) else {
          healthy.store(false, ordering: .relaxed)
          return
        }
      }
      let worked = (ContinuousClock.now - start) / .seconds(1)
      Thread.sleep(until: Date(timeIntervalSinceNow: cycleSeconds - worked))
      let length = (ContinuousClock.now - start) / .seconds(1)
      overrun = overrunSeconds(after: overrun, effort: effort, worked: worked, length: length)
    }
  }
}

/// Sixteen random number generators side by side.
private struct RandomNumbers {
  private var random: SIMD16<UInt32>

  init(using seed: inout some RandomNumberGenerator) {
    random = .random(in: 1...UInt32.max, using: &seed)
  }

  /// Fills a matrix, whose count is a multiple of 16, with numbers from -0.5 to 0.5.
  mutating func fill(_ matrix: inout [Float]) {
    matrix.withUnsafeMutableBytes { bytes in
      for offset in stride(from: 0, to: bytes.count, by: MemoryLayout<SIMD16<Float>>.size) {
        // Xorshift, a random number generator made of three shifts.
        random ^= random &<< 13
        random ^= random &>> 17
        random ^= random &<< 5
        // Any 23 random bits under this exponent are a number from 1 to 2.
        let fresh = unsafeBitCast(random &>> 9 | 0x3F80_0000, to: SIMD16<Float>.self)
        bytes.storeBytes(of: fresh - 1.5, toByteOffset: offset, as: SIMD16<Float>.self)
      }
    }
  }
}

/// CPU work: A x B + C with square matrices of new random numbers.
struct RandomArithmetic {
  private let size: Int
  private var numbers: RandomNumbers
  private(set) var a, b, c, product, result: [Float]

  /// The size must be a multiple of 4, so that the random numbers fill each matrix exactly.
  init(size: Int = processorMatrixSize, using seed: inout some RandomNumberGenerator) {
    self.size = size
    numbers = RandomNumbers(using: &seed)
    let empty = [Float](repeating: 0, count: size * size)
    (a, b, c, product, result) = (empty, empty, empty, empty, empty)
  }

  /// Returns the sum of the result, which is finite only when all of it is.
  mutating func run() -> Float {
    numbers.fill(&a)
    numbers.fill(&b)
    numbers.fill(&c)
    let length = vDSP_Length(size)
    vDSP_mmul(a, 1, b, 1, &product, 1, length, length, length)
    vDSP.add(product, c, result: &result)
    return vDSP.sum(result)
  }

  static func worker() -> Work {
    var seed = SystemRandomNumberGenerator()
    var arithmetic = RandomArithmetic(using: &seed)
    return { arithmetic.run().isFinite }
  }
}

/// GPU work: A x B + C with square matrices of new random numbers.
func randomMatrixWorker() -> Work {
  let bytes = graphicsMatrixSize * MemoryLayout<Float>.stride
  guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
    let left = device.makeBuffer(length: graphicsMatrixSize * bytes, options: .storageModePrivate),
    let right = device.makeBuffer(length: graphicsMatrixSize * bytes, options: .storageModePrivate),
    let sum = device.makeBuffer(length: graphicsMatrixSize * bytes, options: .storageModePrivate)
  else { return { false } }
  let shape = MPSMatrixDescriptor(
    rows: graphicsMatrixSize, columns: graphicsMatrixSize, rowBytes: bytes, dataType: .float32)
  let a = MPSMatrix(buffer: left, descriptor: shape)
  let b = MPSMatrix(buffer: right, descriptor: shape)
  // Holds C until the result replaces it.
  let c = MPSMatrix(buffer: sum, descriptor: shape)
  let fill = MPSMatrixRandomPhilox(
    device: device, destinationDataType: .float32, seed: Int.random(in: 0...Int(Int32.max)),
    distributionDescriptor: .uniformDistributionDescriptor(withMinimum: -1, maximum: 1))
  // The result is alpha x A x B + beta x C.
  let multiplyAdd = MPSMatrixMultiplication(
    device: device, transposeLeft: false, transposeRight: false, resultRows: graphicsMatrixSize,
    resultColumns: graphicsMatrixSize, interiorColumns: graphicsMatrixSize, alpha: 1, beta: 1)
  return {
    guard let commands = queue.makeCommandBuffer() else { return false }
    for matrix in [a, b, c] { fill.encode(commandBuffer: commands, destinationMatrix: matrix) }
    multiplyAdd.encode(commandBuffer: commands, leftMatrix: a, rightMatrix: b, resultMatrix: c)
    commands.commit()
    commands.waitUntilCompleted()
    return commands.status == .completed
  }
}
