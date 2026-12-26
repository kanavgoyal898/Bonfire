"""Read temperatures and thermal pressure from macOS, without sudo."""

import ctypes
from ctypes import (
    byref,
    c_char_p,
    c_double,
    c_int,
    c_int32,
    c_int64,
    c_long,
    c_uint32,
    c_void_p,
)
from dataclasses import dataclass
from statistics import median

IOKIT = "/System/Library/Frameworks/IOKit.framework/IOKit"
CORE_FOUNDATION = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
FOUNDATION = "/System/Library/Frameworks/Foundation.framework/Foundation"
OBJC = "/usr/lib/libobjc.A.dylib"

# Private IOHID constants for temperature sensors, the ones menu bar monitors use.
APPLE_VENDOR_PAGE = 0xFF00
TEMPERATURE_SENSOR_USAGE = 5
TEMPERATURE_EVENT = 15
TEMPERATURE_FIELD = TEMPERATURE_EVENT << 16

UTF8 = 0x08000100
CF_NUMBER_INT32 = 3

# The battery lies under the palm rests, so it stands in for the case.
CASE_SENSOR = "gas gauge battery"
CHIP_SENSOR = "PMU tdie"

# A sensor that is asleep or missing reports exactly zero or nonsense.
NO_READING = 0.0
LOWEST_REAL_C = -40
HIGHEST_REAL_C = 150


class SensorError(Exception):
    """A temperature or thermal pressure reading failed."""


@dataclass(frozen=True)
class Reading:
    case: float
    chip: float


def summarize(samples: list[tuple[str, float]]) -> Reading:
    """Reduce raw (sensor name, Celsius) samples to one case and one chip temperature."""
    real = [
        (name, value)
        for name, value in samples
        if LOWEST_REAL_C < value < HIGHEST_REAL_C and value != NO_READING
    ]
    case = [value for name, value in real if name == CASE_SENSOR]
    chip = [value for name, value in real if name.startswith(CHIP_SENSOR)]
    if not case:
        raise SensorError("no battery temperature")
    if not chip:
        raise SensorError("no chip temperature")
    return Reading(case=median(case), chip=max(chip))


def _bind(library, name, result, *arguments):
    try:
        function = getattr(library, name)
    except AttributeError:
        raise SensorError(f"this macOS has no {name}") from None
    function.restype = result
    function.argtypes = arguments
    return function


class MacSensors:
    def __init__(self):
        try:
            iokit = ctypes.CDLL(IOKIT)
            cf = ctypes.CDLL(CORE_FOUNDATION)
            ctypes.CDLL(FOUNDATION)  # Loads NSProcessInfo.
            self._objc = ctypes.CDLL(OBJC)
        except OSError:
            raise SensorError("Bonfire runs on macOS only") from None
        self._release = _bind(cf, "CFRelease", None, c_void_p)
        self._copy_event = _bind(
            iokit, "IOHIDServiceClientCopyEvent", c_void_p, c_void_p, c_int64, c_int32, c_int64
        )
        self._event_value = _bind(iokit, "IOHIDEventGetFloatValue", c_double, c_void_p, c_int32)
        self._services = self._find_services(iokit, cf)
        self._thermal_state = self._find_thermal_state()

    def _find_services(self, iokit, cf):
        """List (name, service) pairs. They stay valid, and are kept, until the program exits."""
        string = _bind(cf, "CFStringCreateWithCString", c_void_p, c_void_p, c_char_p, c_uint32)
        number = _bind(cf, "CFNumberCreate", c_void_p, c_void_p, c_long, c_void_p)
        dictionary = _bind(
            cf,
            "CFDictionaryCreate",
            c_void_p,
            *(c_void_p, c_void_p, c_void_p, c_long, c_void_p, c_void_p),
        )
        count = _bind(cf, "CFArrayGetCount", c_long, c_void_p)
        item = _bind(cf, "CFArrayGetValueAtIndex", c_void_p, c_void_p, c_long)
        to_c = _bind(cf, "CFStringGetCString", c_int, c_void_p, c_char_p, c_long, c_uint32)
        create = _bind(iokit, "IOHIDEventSystemClientCreate", c_void_p, c_void_p)
        match = _bind(iokit, "IOHIDEventSystemClientSetMatching", c_int, c_void_p, c_void_p)
        copy = _bind(iokit, "IOHIDEventSystemClientCopyServices", c_void_p, c_void_p)
        get = _bind(iokit, "IOHIDServiceClientCopyProperty", c_void_p, c_void_p, c_void_p)

        def cf_string(text):
            return string(None, text, UTF8)

        def cf_number(value):
            return number(None, CF_NUMBER_INT32, byref(c_int32(value)))

        keys = (c_void_p * 2)(cf_string(b"PrimaryUsagePage"), cf_string(b"PrimaryUsage"))
        values = (c_void_p * 2)(cf_number(APPLE_VENDOR_PAGE), cf_number(TEMPERATURE_SENSOR_USAGE))
        matching = dictionary(
            None,
            keys,
            values,
            len(keys),
            byref(c_void_p.in_dll(cf, "kCFTypeDictionaryKeyCallBacks")),
            byref(c_void_p.in_dll(cf, "kCFTypeDictionaryValueCallBacks")),
        )
        client = create(None)
        if not client:
            raise SensorError("macOS refused access to the temperature sensors")
        match(client, matching)
        services = copy(client)
        if not services:
            raise SensorError("macOS lists no temperature sensors")

        product = cf_string(b"Product")
        named = []
        for index in range(count(services)):
            service = item(services, index)
            name = get(service, product)
            if not name:
                continue
            buffer = ctypes.create_string_buffer(128)
            if to_c(name, buffer, len(buffer), UTF8):
                named.append((buffer.value.decode(), service))
            self._release(name)
        return named

    def _find_thermal_state(self):
        """Return a function that asks NSProcessInfo for its thermalState."""
        # The "thermal pressure level" notification looks simpler, but its levels do not line up
        # with thermalState: it said "heavy" while thermalState was only "fair".
        get_class = _bind(self._objc, "objc_getClass", c_void_p, c_char_p)
        selector = _bind(self._objc, "sel_registerName", c_void_p, c_char_p)
        send = ctypes.cast(self._objc.objc_msgSend, c_void_p).value
        send_for_object = ctypes.CFUNCTYPE(c_void_p, c_void_p, c_void_p)(send)
        send_for_integer = ctypes.CFUNCTYPE(c_long, c_void_p, c_void_p)(send)
        info = send_for_object(get_class(b"NSProcessInfo"), selector(b"processInfo"))
        if not info:
            raise SensorError("macOS does not report thermal pressure")
        thermal_state = selector(b"thermalState")
        return lambda: send_for_integer(info, thermal_state)

    def read(self) -> Reading:
        samples = []
        for name, service in self._services:
            event = self._copy_event(service, TEMPERATURE_EVENT, 0, 0)
            if event:
                samples.append((name, self._event_value(event, TEMPERATURE_FIELD)))
                self._release(event)
        return summarize(samples)

    def pressure(self) -> int:
        """Thermal pressure as macOS reports it: 0 nominal, 1 fair, 2 serious, 3 critical."""
        return self._thermal_state()
