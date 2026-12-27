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

/// Random number generators side by side, one for each number of a vector.
struct RandomVector<Bits: SIMD, Values: SIMD>
where Bits.Scalar == UInt32, Values.Scalar == Float {
  private var random: Bits

  init(using seed: inout some RandomNumberGenerator) {
    random = .random(in: 1...UInt32.max, using: &seed)
  }

  /// New random numbers from -0.5 to 0.5.
  @inline(__always)
  mutating func next() -> Values {
    // Xorshift, a random number generator made of three shifts.
    random ^= random &<< 13
    random ^= random &>> 17
    random ^= random &<< 5
    // Any 23 random bits under this exponent are a number from 1 to 2.
    return unsafeBitCast(random &>> 9 | 0x3F80_0000, to: Values.self) - 1.5
  }
}

/// A matrix with 4 rows and 16 columns.
struct SmallMatrix {
  var row0, row1, row2, row3: SIMD16<Float>

  func sum() -> Float { (row0 + row1 + row2 + row3).sum() }
}

/// CPU work: A x B + C with random matrices. A has 4 rows, B has 16 columns, and their numbers are
/// made as they are needed: reading them from memory instead drew less power.
struct RandomArithmetic {
  /// Makes one column of A at a time.
  var left: RandomVector<SIMD4<UInt32>, SIMD4<Float>>
  /// Makes one row of B or C at a time.
  var right: RandomVector<SIMD16<UInt32>, SIMD16<Float>>

  init(using seed: inout some RandomNumberGenerator) {
    left = RandomVector(using: &seed)
    right = RandomVector(using: &seed)
  }

  /// The depth is the number of columns of A and of rows of B.
  mutating func run(depth: Int = randomSteps) -> SmallMatrix {
    var result = SmallMatrix(
      row0: right.next(), row1: right.next(), row2: right.next(), row3: right.next())
    for _ in 0..<depth {
      let (column, row) = (left.next(), right.next())
      result.row0.addProduct(row, column[0])
      result.row1.addProduct(row, column[1])
      result.row2.addProduct(row, column[2])
      result.row3.addProduct(row, column[3])
    }
    return result
  }

  static func worker() -> Work {
    var seed = SystemRandomNumberGenerator()
    var arithmetic = RandomArithmetic(using: &seed)
    return { arithmetic.run().sum().isFinite }
  }
}

/// GPU work: A x B + C with matrices of new random numbers.
func randomMatrixWorker() -> Work {
  let bytes = matrixSize * MemoryLayout<Float>.stride
  guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
    let left = device.makeBuffer(length: matrixSize * bytes, options: .storageModePrivate),
    let right = device.makeBuffer(length: matrixSize * bytes, options: .storageModePrivate),
    let sum = device.makeBuffer(length: matrixSize * bytes, options: .storageModePrivate)
  else { return { false } }
  let shape = MPSMatrixDescriptor(
    rows: matrixSize, columns: matrixSize, rowBytes: bytes, dataType: .float32)
  let a = MPSMatrix(buffer: left, descriptor: shape)
  let b = MPSMatrix(buffer: right, descriptor: shape)
  // Holds C until the result replaces it.
  let c = MPSMatrix(buffer: sum, descriptor: shape)
  let fill = MPSMatrixRandomPhilox(
    device: device, destinationDataType: .float32, seed: Int.random(in: 0...Int(Int32.max)),
    distributionDescriptor: .uniformDistributionDescriptor(withMinimum: -1, maximum: 1))
  // The result is alpha x A x B + beta x C.
  let multiplyAdd = MPSMatrixMultiplication(
    device: device, transposeLeft: false, transposeRight: false, resultRows: matrixSize,
    resultColumns: matrixSize, interiorColumns: matrixSize, alpha: 1, beta: 1)
  return {
    guard let commands = queue.makeCommandBuffer() else { return false }
    for matrix in [a, b, c] { fill.encode(commandBuffer: commands, destinationMatrix: matrix) }
    multiplyAdd.encode(commandBuffer: commands, leftMatrix: a, rightMatrix: b, resultMatrix: c)
    commands.commit()
    commands.waitUntilCompleted()
    return commands.status == .completed
  }
}
