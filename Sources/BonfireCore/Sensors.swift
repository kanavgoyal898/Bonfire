// Read temperatures from macOS, without sudo.

import Foundation
import IOKit.ps

// Private IOHID constants for temperature sensors, the ones menu bar monitors use.
private let appleVendorPage = 0xFF00
private let temperatureSensorUsage = 5
private let temperatureEvent: Int64 = 15
private let temperatureField = Int32(temperatureEvent << 16)

/// The battery lies under the palm rests, so it stands in for the case.
private let caseSensor = "gas gauge battery"
private let chipSensor = "PMU tdie"

/// A sensor that is asleep or missing reports exactly zero or nonsense.
private let noReading = 0.0
private let lowestRealC = -40.0
private let highestRealC = 150.0

/// Reduce raw (sensor name, Celsius) samples to one case and one chip temperature.
func summarize(_ samples: [(String, Double)]) throws(SensorError) -> Reading {
  let real = samples.filter { lowestRealC < $0.1 && $0.1 < highestRealC && $0.1 != noReading }
  let cases = real.filter { $0.0 == caseSensor }.map(\.1).sorted()
  guard !cases.isEmpty else { throw SensorError("no battery temperature") }
  guard let chip = real.filter({ $0.0.hasPrefix(chipSensor) }).map(\.1).max() else {
    throw SensorError("no chip temperature")
  }
  let median = (cases[(cases.count - 1) / 2] + cases[cases.count / 2]) / 2
  return Reading(case: median, chip: chip)
}

/// The temperature sensors, through private IOKit functions. They are looked up by name, so that
/// a macOS without them gives an error instead of a crash.
final class MacSensors {
  private typealias CreateClient = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
  private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
  private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
  private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
  private typealias CopyEvent =
    @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
  private typealias FloatValue = @convention(c) (CFTypeRef, Int32) -> Double

  private let copyEvent: CopyEvent
  private let floatValue: FloatValue
  /// The services stop answering when their client is released.
  private let client: CFTypeRef
  private let sensors: [(name: String, service: CFTypeRef)]

  init() throws(SensorError) {
    guard let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
      throw SensorError("this macOS has no IOKit")
    }
    func find<Function>(_ name: String, as type: Function.Type) throws(SensorError) -> Function {
      guard let symbol = dlsym(iokit, name) else { throw SensorError("this macOS has no \(name)") }
      return unsafeBitCast(symbol, to: type)
    }
    let createClient = try find("IOHIDEventSystemClientCreate", as: CreateClient.self)
    let setMatching = try find("IOHIDEventSystemClientSetMatching", as: SetMatching.self)
    let copyServices = try find("IOHIDEventSystemClientCopyServices", as: CopyServices.self)
    let copyProperty = try find("IOHIDServiceClientCopyProperty", as: CopyProperty.self)
    copyEvent = try find("IOHIDServiceClientCopyEvent", as: CopyEvent.self)
    floatValue = try find("IOHIDEventGetFloatValue", as: FloatValue.self)

    guard let client = createClient(nil)?.takeRetainedValue() else {
      throw SensorError("macOS refused access to the temperature sensors")
    }
    self.client = client
    let matching = ["PrimaryUsagePage": appleVendorPage, "PrimaryUsage": temperatureSensorUsage]
    _ = setMatching(client, matching as CFDictionary)
    guard let services = copyServices(client)?.takeRetainedValue() as? [CFTypeRef] else {
      throw SensorError("macOS lists no temperature sensors")
    }
    sensors = services.compactMap { service in
      let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String
      return name.map { ($0, service) }
    }
  }

  func read() throws(SensorError) -> Reading {
    try summarize(
      sensors.compactMap { name, service in
        guard let event = copyEvent(service, temperatureEvent, 0, 0)?.takeRetainedValue() else {
          return nil
        }
        return (name, floatValue(event, temperatureField))
      })
  }
}

/// The charge in percent while the Mac runs on its battery, or nil on a charger.
func batteryInUse() -> Int? {
  guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
      == kIOPSBatteryPowerValue,
    let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
    let battery = sources.first,
    let facts = IOPSGetPowerSourceDescription(info, battery)?.takeUnretainedValue()
      as? [String: Any]
  else { return nil }
  // macOS gives this value in percent.
  return facts[kIOPSCurrentCapacityKey] as? Int
}

/// Thermal pressure as macOS reports it: 0 nominal, 1 fair, 2 serious, 3 critical.
func thermalPressure() -> Int { ProcessInfo.processInfo.thermalState.rawValue }
