package backend

import "base:runtime"

// Platform-independent raw OS input event model and device handle abstraction.
// No SDL, no GLFW — implemented directly against Win32 RawInput/HID on Windows
// and Linux evdev/hidraw on Linux.

Device_Kind :: enum {
    Unknown,
    Keyboard,
    Mouse,
    Gamepad,
}

Raw_Device_Info :: struct {
    kind: Device_Kind,
    path: string,
    name: string,
}

Raw_Keyboard_State :: struct {
    keys: [256]u8, // High bit (0x80) set when pressed, matching DirectInput GetDeviceState.
}

Raw_Mouse_State :: struct {
    dx:      i32,
    dy:      i32,
    dz:      i32,
    buttons: [8]u8, // High bit (0x80) set when pressed.
}

Raw_Event :: struct {
    offset:    u32,
    data:      u32,
    timestamp: u32,
}

Platform_Device_Desc :: struct {
    kind:      Device_Kind,
    model:     Controller_Model,
    vid:       u16,
    pid:       u16,
    transport: DS4_Transport,
    name:      string,
    path:      string,
}

Platform_Device_Handle :: rawptr

Test_Gamepad_Enumerator :: proc(allocator: runtime.Allocator) -> []Platform_Device_Desc

@(private)
g_test_gamepad_enumerator: Test_Gamepad_Enumerator = nil

set_test_gamepad_enumerator :: proc(fn: Test_Gamepad_Enumerator) {
    g_test_gamepad_enumerator = fn
}

enumerate_gamepads :: proc(allocator := context.allocator) -> []Platform_Device_Desc {
    if g_test_gamepad_enumerator != nil {
        return g_test_gamepad_enumerator(allocator)
    }
    return platform_enumerate_gamepads(allocator)
}

Test_Event_Signaler :: proc(event_handle: rawptr)

@(private)
g_test_event_signaler: Test_Event_Signaler = nil

set_test_event_signaler :: proc(fn: Test_Event_Signaler) {
    g_test_event_signaler = fn
}

signal_event :: proc(event_handle: rawptr) {
    if event_handle == nil {
        return
    }
    if g_test_event_signaler != nil {
        g_test_event_signaler(event_handle)
        return
    }
    platform_signal_event(event_handle)
}
