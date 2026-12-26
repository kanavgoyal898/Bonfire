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
    c_uint64,
    c_void_p,
)
from dataclasses import dataclass

IOKIT = "/System/Library/Frameworks/IOKit.framework/IOKit"
CORE_FOUNDATION = "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"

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

# A sensor that is asleep or missing reports zero or nonsense.
LOWEST_REAL_C = 0
HIGHEST_REAL_C = 150


class SensorError(Exception):
    """A temperature or thermal pressure reading failed."""


@dataclass(frozen=True)
class Reading:
    case: float
    chip: float


def summarize(samples: list[tuple[str, float]]) -> Reading:
    """Reduce raw (sensor name, Celsius) samples to one case and one chip temperature."""
    real = [(name, value) for name, value in samples if LOWEST_REAL_C < value < HIGHEST_REAL_C]
    case = [value for name, value in real if name == CASE_SENSOR]
    chip = [value for name, value in real if name.startswith(CHIP_SENSOR)]
    if not case:
        raise SensorError("no battery temperature")
    if not chip:
        raise SensorError("no chip temperature")
    return Reading(case=sum(case) / len(case), chip=max(chip))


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
        except OSError:
            raise SensorError("Bonfire runs on macOS only") from None
        self._system = ctypes.CDLL(None)
        self._release = _bind(cf, "CFRelease", None, c_void_p)
        self._copy_event = _bind(
            iokit, "IOHIDServiceClientCopyEvent", c_void_p, c_void_p, c_int64, c_int32, c_int64
        )
        self._event_value = _bind(iokit, "IOHIDEventGetFloatValue", c_double, c_void_p, c_int32)
        self._services = self._find_services(iokit, cf)
        self._pressure_token = self._register_pressure()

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

    def _register_pressure(self):
        register = _bind(self._system, "notify_register_check", c_uint32, c_char_p, c_void_p)
        self._get_state = _bind(self._system, "notify_get_state", c_uint32, c_int, c_void_p)
        name = c_char_p.in_dll(self._system, "kOSThermalNotificationPressureLevelName")
        token = c_int()
        if register(name, byref(token)) != 0:
            raise SensorError("macOS does not report thermal pressure")
        return token

    def read(self) -> Reading:
        samples = []
        for name, service in self._services:
            event = self._copy_event(service, TEMPERATURE_EVENT, 0, 0)
            if event:
                samples.append((name, self._event_value(event, TEMPERATURE_FIELD)))
                self._release(event)
        return summarize(samples)

    def pressure(self) -> int:
        """Thermal pressure: 0 nominal, 1 moderate, 2 heavy, 3 trapping, 4 sleeping."""
        level = c_uint64()
        if self._get_state(self._pressure_token, byref(level)) != 0:
            raise SensorError("macOS stopped reporting thermal pressure")
        return level.value
