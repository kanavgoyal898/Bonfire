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

/// Finds the largest matrix for this machine: the size starts at 1 and doubles while the products
/// fit in a cycle. Two of three products decide, so that one hiccup does not.
struct MatrixGrowth {
  private(set) var size = 1
  private var isSettled = false
  private var (fitting, overlong) = (0, 0)

  mutating func finished(in seconds: Double) {
    guard !isSettled else { return }
    if seconds <= cycleSeconds { fitting += 1 } else { overlong += 1 }
    if fitting == 2 {
      size *= 2
      (fitting, overlong) = (0, 0)
    } else if overlong == 2 {
      stepBack()
    }
  }

  /// Returns to the last size that worked, for good.
  mutating func stepBack() {
    size = max(1, size / 2)
    isSettled = true
  }
}

/// Work on matrices that grow to the largest size for this machine. `makeWork` returns nil for a
/// size that the machine cannot hold.
func growingWorker(_ makeWork: @escaping (Int) -> Work?) -> Work {
  var growth = MatrixGrowth()
  guard var work = makeWork(growth.size) else { return { false } }
  return {
    let (size, start) = (growth.size, ContinuousClock.now)
    guard work() else { return false }
    growth.finished(in: (ContinuousClock.now - start) / .seconds(1))
    guard growth.size != size else { return true }
    if let next = makeWork(growth.size) {
      work = next
    } else {
      growth.stepBack()
    }
    return true
  }
}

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

  /// New random numbers from -0.5 to 0.5.
  private mutating func next() -> SIMD16<Float> {
    // Xorshift, a random number generator made of three shifts.
    random ^= random &<< 13
    random ^= random &>> 17
    random ^= random &<< 5
    // Any 23 random bits under this exponent are a number from 1 to 2.
    return unsafeBitCast(random &>> 9 | 0x3F80_0000, to: SIMD16<Float>.self) - 1.5
  }

  mutating func fill(_ matrix: Matrix) {
    let bytes = UnsafeMutableRawBufferPointer(matrix.numbers)
    for offset in stride(from: 0, to: bytes.count, by: MemoryLayout<SIMD16<Float>>.size) {
      // Matrices smaller than 4 x 4 take only a part of the numbers.
      withUnsafeBytes(of: next()) { fresh in
        UnsafeMutableRawBufferPointer(rebasing: bytes[offset...])
          .copyMemory(from: UnsafeRawBufferPointer(rebasing: fresh.prefix(bytes.count - offset)))
      }
    }
  }
}

/// A square matrix in memory straight from the system. Swift's arrays do not give the memory of
/// a size that turned out too large back: that kept about 900 MB on an M3 Pro.
final class Matrix {
  let numbers: UnsafeMutableBufferPointer<Float>

  /// Returns nil when there is no memory for it.
  init?(size: Int) {
    let bytes = size * size * MemoryLayout<Float>.stride
    guard let memory = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0),
      memory != MAP_FAILED
    else { return nil }
    numbers = UnsafeMutableRawBufferPointer(start: memory, count: bytes)
      .bindMemory(to: Float.self)
  }

  deinit { munmap(numbers.baseAddress, numbers.count * MemoryLayout<Float>.stride) }
}

/// CPU work: A x B + C with square matrices of new random numbers.
struct RandomArithmetic {
  let a, b, c, result: Matrix
  private let size: Int
  private var random: RandomNumbers

  /// Returns nil when there is no memory for matrices of this size.
  init?(size: Int, using seed: inout some RandomNumberGenerator) {
    guard let a = Matrix(size: size), let b = Matrix(size: size), let c = Matrix(size: size),
      let result = Matrix(size: size)
    else { return nil }
    (self.a, self.b, self.c, self.result, self.size) = (a, b, c, result, size)
    random = RandomNumbers(using: &seed)
  }

  /// Returns the sum of the result, which is finite only when all of it is.
  mutating func run() -> Float {
    for matrix in [a, b, c] { random.fill(matrix) }
    let length = vDSP_Length(size)
    let sum = result.numbers.baseAddress!
    vDSP_mmul(
      a.numbers.baseAddress!, 1, b.numbers.baseAddress!, 1, sum, 1, length, length, length)
    vDSP_vadd(sum, 1, c.numbers.baseAddress!, 1, sum, 1, length * length)
    return vDSP.sum(result.numbers)
  }

  static func worker() -> Work {
    growingWorker { size in
      var seed = SystemRandomNumberGenerator()
      guard var arithmetic = RandomArithmetic(size: size, using: &seed) else { return nil }
      return { arithmetic.run().isFinite }
    }
  }
}

/// GPU work: A x B + C with square matrices of new random numbers.
func randomMatrixWorker() -> Work {
  guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
  else { return { false } }
  return growingWorker { randomMatrixWork(size: $0, device: device, queue: queue) }
}

/// Returns nil when the GPU has no room for matrices of this size.
private func randomMatrixWork(size: Int, device: MTLDevice, queue: MTLCommandQueue) -> Work? {
  let rowBytes = MPSMatrixDescriptor.rowBytes(forColumns: size, dataType: .float32)
  let shape = MPSMatrixDescriptor(
    rows: size, columns: size, rowBytes: rowBytes, dataType: .float32)
  // Metal makes random numbers in fours, more than a 1 x 1 matrix has.
  let count = max(4, size * rowBytes / MemoryLayout<Float>.stride)
  let numbers = MPSVectorDescriptor(length: count, dataType: .float32)
  func buffer() -> MTLBuffer? {
    device.makeBuffer(length: count * MemoryLayout<Float>.stride, options: .storageModePrivate)
  }
  // C holds the result once it is calculated.
  guard let a = buffer(), let b = buffer(), let c = buffer() else { return nil }
  let fill = MPSMatrixRandomPhilox(
    device: device, destinationDataType: .float32, seed: Int.random(in: 0...Int(Int32.max)),
    distributionDescriptor: .uniformDistributionDescriptor(withMinimum: -1, maximum: 1))
  // The result is alpha x A x B + beta x C.
  let multiplyAdd = MPSMatrixMultiplication(
    device: device, transposeLeft: false, transposeRight: false, resultRows: size,
    resultColumns: size, interiorColumns: size, alpha: 1, beta: 1)
  return {
    guard let commands = queue.makeCommandBuffer() else { return false }
    for buffer in [a, b, c] {
      fill.encode(
        commandBuffer: commands, destinationVector: MPSVector(buffer: buffer, descriptor: numbers))
    }
    multiplyAdd.encode(
      commandBuffer: commands, leftMatrix: MPSMatrix(buffer: a, descriptor: shape),
      rightMatrix: MPSMatrix(buffer: b, descriptor: shape),
      resultMatrix: MPSMatrix(buffer: c, descriptor: shape))
    commands.commit()
    commands.waitUntilCompleted()
    return commands.status == .completed
  }
}
