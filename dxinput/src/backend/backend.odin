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
    kind:        Device_Kind,
    model:       Controller_Model,
    vid:         u16,
    pid:         u16,
    transport:   DS4_Transport,
    name:        string,
    path:        string,
    usage_page:  u16,
    usage:       u16,
    num_axes:    u32,
    num_buttons: u32,
    num_povs:    u32,
    has_ff:      bool,
}

HID_Axis_Slot :: enum u8 {
    X       = 0,
    Y       = 1,
    Z       = 2,
    Rx      = 3,
    Ry      = 4,
    Rz      = 5,
    Slider0 = 6,
    Slider1 = 7,
}

HID_Axis_Binding :: struct {
    slot:        HID_Axis_Slot,
    report_id:   u8,
    bit_offset:  u32,
    bit_size:    u32,
    logical_min: i32,
    logical_max: i32,
    usage_page:  u16,
    usage:       u16,
}

HID_Button_Binding :: struct {
    button_index: u8,
    report_id:    u8,
    bit_offset:   u32,
    bit_size:     u32,
}

HID_Hat_Binding :: struct {
    pov_index:   u8,
    report_id:   u8,
    bit_offset:  u32,
    bit_size:    u32,
    logical_min: i32,
    logical_max: i32,
}

Generic_HID_Layout :: struct {
    has_report_id: bool,
    axes:          [8]HID_Axis_Binding,
    axis_present:  [8]bool,
    axis_count:    u8,
    buttons:       [128]HID_Button_Binding,
    button_count:  u8,
    hats:          [4]HID_Hat_Binding,
    hat_count:     u8,
}

Platform_Device_Handle :: rawptr

Test_Gamepad_Enumerator :: proc(allocator: runtime.Allocator) -> []Platform_Device_Desc

@(private)
g_test_gamepad_enumerator: Test_Gamepad_Enumerator = nil

set_test_gamepad_enumerator :: proc(fn: Test_Gamepad_Enumerator) {
    g_test_gamepad_enumerator = fn
}

has_test_gamepad_enumerator :: proc() -> bool {
    return g_test_gamepad_enumerator != nil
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

Test_Foreground_Check :: proc(hwnd: rawptr) -> bool

@(private)
g_test_foreground_check: Test_Foreground_Check = nil

set_test_foreground_check :: proc(fn: Test_Foreground_Check) {
    g_test_foreground_check = fn
}

is_window_foreground :: proc(hwnd: rawptr) -> bool {
    if g_test_foreground_check != nil {
        return g_test_foreground_check(hwnd)
    }
    return platform_is_window_foreground(hwnd)
}

Test_HID_Writer :: proc(handle: Platform_Device_Handle, data: []u8) -> bool

@(private)
g_test_hid_writer: Test_HID_Writer = nil

set_test_hid_writer :: proc(fn: Test_HID_Writer) {
    g_test_hid_writer = fn
}

write_hid_output :: proc(handle: Platform_Device_Handle, data: []u8) -> bool {
    if g_test_hid_writer != nil {
        return g_test_hid_writer(handle, data)
    }
    return platform_write_hid_output(handle, data)
}
