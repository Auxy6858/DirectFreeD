#+build windows
package backend

import "base:runtime"
import "core:strings"
import "core:sync"
import win "core:sys/windows"

// ============================================================================
// Live Windows RawInput / HID backend for drop-in `dinput8.dll`
//
// Uses raw Win32 APIs (zero SDL):
//   - Device discovery: GetRawInputDeviceList + GetRawInputDeviceInfoW
//   - DualShock 4 / DualSense HID I/O: CreateFileW + HidD_GetFeature +
//     overlapped background ReadFile thread + overlapped WriteFile rumble/LED
//   - Keyboard: GetAsyncKeyState / GetKeyboardState mapped via VK_* -> DIK_*
//   - Mouse: GetCursorPos deltas + GetAsyncKeyState button states
// ============================================================================

@(private)
win_tick_ms :: proc "contextless" () -> u32 {
    ft: win.FILETIME
    win.GetSystemTimeAsFileTime(&ft)
    t100ns := u64(ft.dwLowDateTime) | (u64(ft.dwHighDateTime) << 32)
    return u32(t100ns / 10000)
}

// ----------------------------------------------------------------------------
// Complete standard VK_* -> DirectInput DIK_* scancode lookup
// ----------------------------------------------------------------------------
@(private)
VK_DIK_Entry :: struct {
    vk:  i32,
    dik: u8,
}

@(private)
g_vk_to_dik := [?]VK_DIK_Entry{
    {0x1B, 0x01}, // ESC
    {'1',  0x02}, {'2', 0x03}, {'3', 0x04}, {'4', 0x05}, {'5', 0x06},
    {'6',  0x07}, {'7', 0x08}, {'8', 0x09}, {'9', 0x0A}, {'0', 0x0B},
    {0xBD, 0x0C}, // -
    {0xBB, 0x0D}, // =
    {0x08, 0x0E}, // BACKSPACE
    {0x09, 0x0F}, // TAB
    {'Q',  0x10}, {'W', 0x11}, {'E', 0x12}, {'R', 0x13}, {'T', 0x14},
    {'Y',  0x15}, {'U', 0x16}, {'I', 0x17}, {'O', 0x18}, {'P', 0x19},
    {0xDB, 0x1A}, // [
    {0xDD, 0x1B}, // ]
    {0x0D, 0x1C}, // RETURN
    {0xA2, 0x1D}, // LCONTROL
    {'A',  0x1E}, {'S', 0x1F}, {'D', 0x20}, {'F', 0x21}, {'G', 0x22},
    {'H',  0x23}, {'J', 0x24}, {'K', 0x25}, {'L', 0x26},
    {0xBA, 0x27}, // ;
    {0xDE, 0x28}, // '
    {0xC0, 0x29}, // `
    {0xA0, 0x2A}, // LSHIFT
    {0xDC, 0x2B}, // \
    {'Z',  0x2C}, {'X', 0x2D}, {'C', 0x2E}, {'V', 0x2F}, {'B', 0x30},
    {'N',  0x31}, {'M', 0x32},
    {0xBC, 0x33}, // ,
    {0xBE, 0x34}, // .
    {0xBF, 0x35}, // /
    {0xA1, 0x36}, // RSHIFT
    {0x6A, 0x37}, // MULTIPLY
    {0xA4, 0x38}, // LMENU (LALT)
    {0x20, 0x39}, // SPACE
    {0x14, 0x3A}, // CAPITAL
    {0x70, 0x3B}, {0x71, 0x3C}, {0x72, 0x3D}, {0x73, 0x3E}, {0x74, 0x3F},
    {0x75, 0x40}, {0x76, 0x41}, {0x77, 0x42}, {0x78, 0x43}, {0x79, 0x44},
    {0x90, 0x45}, // NUMLOCK
    {0x91, 0x46}, // SCROLL
    {0x7A, 0x57}, // F11
    {0x7B, 0x58}, // F12
    {0xA3, 0x9D}, // RCONTROL
    {0xA5, 0xB8}, // RMENU (RALT)
    {0x24, 0xC7}, // HOME
    {0x26, 0xC8}, // UP
    {0x21, 0xC9}, // PRIOR (PGUP)
    {0x25, 0xCB}, // LEFT
    {0x27, 0xCD}, // RIGHT
    {0x23, 0xCF}, // END
    {0x28, 0xD0}, // DOWN
    {0x22, 0xD1}, // NEXT (PGDN)
    {0x2D, 0xD2}, // INSERT
    {0x2E, 0xD3}, // DELETE
}

win_record_key_scancode :: proc "contextless" (state: ^Raw_Keyboard_State, scancode: u8, extended: bool, pressed: bool) {
    dik := scancode | (0x80 if extended else 0x00)
    state.keys[dik] = 0x80 if pressed else 0x00
}

win_feed_dualshock_hid :: proc "contextless" (state: ^DualShock_State, model: Controller_Model, report: []u8) -> bool {
    switch model {
    case .DualShock4:
        return parse_ds4_report(report, state)
    case .DualSense:
        return parse_dualsense_usb_report(report, state)
    case .Unknown:
        return false
    }
    return false
}

// ----------------------------------------------------------------------------
// Device handle state (per open DirectInputDevice8)
// ----------------------------------------------------------------------------
Win_Device_Handle :: struct {
    kind:      Device_Kind,
    model:     Controller_Model,
    transport: DS4_Transport,

    // Keyboard & Mouse snapshot tracking
    prev_keys:     [256]u8,
    prev_cursor:   win.POINT,
    has_cursor:    bool,
    prev_mbuttons: [8]u8,

    // HID Gamepad (DualShock 4 / DualSense)
    hid_file:       win.HANDLE,
    can_write:      bool,
    disconnected:   bool,
    stop_requested: bool,
    stop_event:     win.HANDLE,
    read_event:     win.HANDLE,
    notify_event:   rawptr,
    thread:         win.HANDLE,
    lock:           win.CRITICAL_SECTION,
    ds_state:       DualShock_State,
    ds_calib:       DS4_Calibration,
}

@(private)
utf16_slice_to_utf8 :: proc(src: []win.WCHAR, allocator := context.allocator) -> string {
    n := 0
    for n < len(src) && src[n] != 0 {
        n += 1
    }
    buf := make([]u8, n, allocator)
    for i in 0 ..< n {
        c := src[i]
        buf[i] = u8(c) if c < 0x80 else '?'
    }
    return string(buf)
}

@(private)
utf8_to_utf16_z :: proc(src: string, allocator := context.temp_allocator) -> []win.WCHAR {
    out := make([]win.WCHAR, len(src)+1, allocator)
    for i in 0 ..< len(src) {
        out[i] = win.WCHAR(src[i])
    }
    out[len(src)] = 0
    return out
}

// ----------------------------------------------------------------------------
// Lightweight Win32 diagnostic logger -> ds4_input_debug.log
// ----------------------------------------------------------------------------
@(private)
g_log_mutex: sync.Mutex

@(private)
buf_append_str :: proc "contextless" (dst: []u8, pos: ^int, s: string) {
    for i in 0 ..< len(s) {
        if pos^ >= len(dst) { return }
        dst[pos^] = s[i]
        pos^ += 1
    }
}

@(private)
buf_append_hex :: proc "contextless" (dst: []u8, pos: ^int, v: u32, digits: int) {
    hex := "0123456789ABCDEF"
    for i := digits - 1; i >= 0; i -= 1 {
        if pos^ >= len(dst) { return }
        nib := (v >> u32(i * 4)) & 0xF
        dst[pos^] = hex[nib]
        pos^ += 1
    }
}

@(private)
buf_append_u32 :: proc "contextless" (dst: []u8, pos: ^int, v: u32) {
    if v == 0 {
        buf_append_str(dst, pos, "0")
        return
    }
    tmp: [12]u8
    n := 0
    x := v
    for x > 0 {
        tmp[n] = u8('0' + (x % 10))
        x /= 10
        n += 1
    }
    for i := n - 1; i >= 0; i -= 1 {
        if pos^ >= len(dst) { return }
        dst[pos^] = tmp[i]
        pos^ += 1
    }
}

platform_debug_log :: proc(msg: string) {
    sync.mutex_lock(&g_log_mutex)
    defer sync.mutex_unlock(&g_log_mutex)

    wname := [?]win.WCHAR{'d','s','4','_','i','n','p','u','t','_','d','e','b','u','g','.','l','o','g', 0}
    file := win.CreateFileW(
        cstring16(&wname[0]),
        win.FILE_APPEND_DATA,
        win.FILE_SHARE_READ | win.FILE_SHARE_WRITE,
        nil,
        win.OPEN_ALWAYS,
        0,
        nil,
    )
    if file == win.INVALID_HANDLE_VALUE {
        return
    }
    defer win.CloseHandle(file)

    zero: win.LARGE_INTEGER = 0
    _ = win.SetFilePointerEx(file, zero, nil, win.FILE_END)

    written: win.DWORD
    if len(msg) > 0 {
        _ = win.WriteFile(file, raw_data(msg), u32(len(msg)), &written, nil)
    }
    crlf := [2]u8{'\r', '\n'}
    _ = win.WriteFile(file, &crlf[0], 2, &written, nil)
}

@(private)
g_last_logged_hid_count: i32 = -1

// Enumerate live DualShock 4 & DualSense HID gamepads via Win32 RawInput.
platform_enumerate_gamepads :: proc(allocator := context.allocator) -> []Platform_Device_Desc {
    num_devices: win.UINT
    rc := win.GetRawInputDeviceList(nil, &num_devices, size_of(win.RAWINPUTDEVICELIST))
    should_log := i32(num_devices) != g_last_logged_hid_count
    if should_log {
        g_last_logged_hid_count = i32(num_devices)
        buf: [128]u8
        pos := 0
        buf_append_str(buf[:], &pos, "GetRawInputDeviceList rc=")
        buf_append_u32(buf[:], &pos, u32(rc))
        buf_append_str(buf[:], &pos, " count=")
        buf_append_u32(buf[:], &pos, u32(num_devices))
        platform_debug_log(string(buf[:pos]))
    }
    if rc != 0 || num_devices == 0 {
        return nil
    }

    list := make([]win.RAWINPUTDEVICELIST, num_devices, context.temp_allocator)
    got := win.GetRawInputDeviceList(raw_data(list), &num_devices, size_of(win.RAWINPUTDEVICELIST))
    if got == ~win.UINT(0) || got == 0 {
        return nil
    }

    out := make([dynamic]Platform_Device_Desc, 0, 4, allocator)
    for i in 0 ..< int(got) {
        item := list[i]
        if item.dwType != win.RIM_TYPEHID {
            continue
        }

        info: win.RID_DEVICE_INFO
        info.cbSize = size_of(win.RID_DEVICE_INFO)
        info_sz := win.UINT(size_of(win.RID_DEVICE_INFO))
        if win.GetRawInputDeviceInfoW(item.hDevice, win.RIDI_DEVICEINFO, &info, &info_sz) == ~win.UINT(0) {
            continue
        }

        vid := u16(info.hid.dwVendorId)
        pid := u16(info.hid.dwProductId)
        if should_log {
            buf: [160]u8
            pos := 0
            buf_append_str(buf[:], &pos, "HID VID=0x")
            buf_append_hex(buf[:], &pos, u32(vid), 4)
            buf_append_str(buf[:], &pos, " PID=0x")
            buf_append_hex(buf[:], &pos, u32(pid), 4)
            buf_append_str(buf[:], &pos, " Ver=0x")
            buf_append_hex(buf[:], &pos, u32(info.hid.dwVersionNumber), 4)
            buf_append_str(buf[:], &pos, " UsagePage=0x")
            buf_append_hex(buf[:], &pos, u32(info.hid.usUsagePage), 4)
            buf_append_str(buf[:], &pos, " Usage=0x")
            buf_append_hex(buf[:], &pos, u32(info.hid.usUsage), 4)
            platform_debug_log(string(buf[:pos]))
        }

        model, ok := is_dualshock_device(vid, pid)
        if !ok {
            continue
        }
        // Filter strictly to Generic Desktop Joystick (0x04) / Gamepad (0x05) collections
        // so DS4 v2 audio/vendor HID interfaces are skipped.
        if info.hid.usUsagePage != 0x01 || (info.hid.usUsage != 0x04 && info.hid.usUsage != 0x05) {
            if should_log {
                platform_debug_log("  -> skipped non-gamepad HID collection")
            }
            continue
        }

        name_len: win.UINT
        if win.GetRawInputDeviceInfoW(item.hDevice, win.RIDI_DEVICENAME, nil, &name_len) == ~win.UINT(0) || name_len == 0 {
            continue
        }
        wname := make([]win.WCHAR, name_len, context.temp_allocator)
        if win.GetRawInputDeviceInfoW(item.hDevice, win.RIDI_DEVICENAME, raw_data(wname), &name_len) == ~win.UINT(0) {
            continue
        }

        path := utf16_slice_to_utf8(wname, allocator)
        transport := DS4_Transport.Bluetooth if info.hid.dwVersionNumber == 0 else DS4_Transport.USB
        disp_name := "Sony DualShock 4 Wireless Controller" if model == .DualShock4 else "Sony DualSense Wireless Controller"
        if should_log {
            platform_debug_log("  -> matched DualShock/DualSense gamepad!")
        }

        append(&out, Platform_Device_Desc{
            kind      = .Gamepad,
            model     = model,
            vid       = vid,
            pid       = pid,
            transport = transport,
            name      = strings.clone(disp_name, allocator),
            path      = path,
        })
    }

    return out[:]
}

// Background Win32 reader thread for live overlapped HID input reports.
@(private)
hid_reader_thread :: proc "system" (param: rawptr) -> win.DWORD {
    h := cast(^Win_Device_Handle)param
    if h == nil || h.hid_file == win.INVALID_HANDLE_VALUE {
        return 0
    }

    report_buf: [128]u8
    handles := [2]win.HANDLE{h.stop_event, h.read_event}

    for {
        if sync.atomic_load(&h.stop_requested) || win.WaitForSingleObject(h.stop_event, 0) == win.WAIT_OBJECT_0 {
            break
        }
        win.ResetEvent(h.read_event)
        ov := win.OVERLAPPED{hEvent = h.read_event}
        bytes_read: win.DWORD

        ok := win.ReadFile(h.hid_file, &report_buf[0], u32(len(report_buf)), &bytes_read, &ov)
        if !ok {
            err := win.GetLastError()
            if err == win.ERROR_IO_PENDING {
                wait_res := win.WaitForMultipleObjects(2, &handles[0], false, win.INFINITE)
                if wait_res == win.WAIT_OBJECT_0 {
                    _ = win.CancelIoEx(h.hid_file, &ov)
                    _ = win.GetOverlappedResult(h.hid_file, &ov, &bytes_read, true)
                    break
                }
                if wait_res != win.WAIT_OBJECT_0 + 1 {
                    sync.atomic_store(&h.disconnected, true)
                    break
                }
                if !win.GetOverlappedResult(h.hid_file, &ov, &bytes_read, false) {
                    if sync.atomic_load(&h.stop_requested) || win.WaitForSingleObject(h.stop_event, 0) == win.WAIT_OBJECT_0 {
                        break
                    }
                    gerr := win.GetLastError()
                    if gerr == 1167 || gerr == 31 || gerr == 6 || gerr == 995 {
                        sync.atomic_store(&h.disconnected, true)
                        break
                    }
                    continue
                }
            } else {
                // Device error or disconnected
                sync.atomic_store(&h.disconnected, true)
                break
            }
        }

        if bytes_read > 0 {
            parsed: DualShock_State
            if win_feed_dualshock_hid(&parsed, h.model, report_buf[:bytes_read]) {
                changed := false
                win.EnterCriticalSection(&h.lock)
                if parsed != h.ds_state {
                    h.ds_state = parsed
                    changed = true
                }
                win.LeaveCriticalSection(&h.lock)
                if changed {
                    if ev := sync.atomic_load(&h.notify_event); ev != nil {
                        _ = win.SetEvent(win.HANDLE(ev))
                    }
                }
            }
        }
    }

    return 0
}

platform_open_device :: proc(kind: Device_Kind, model: Controller_Model, path: string) -> Platform_Device_Handle {
    h := new(Win_Device_Handle)
    h.kind = kind
    h.model = model
    h.hid_file = win.INVALID_HANDLE_VALUE
    h.ds_state.model = model
    h.ds_state.left_x = 128
    h.ds_state.left_y = 128
    h.ds_state.right_x = 128
    h.ds_state.right_y = 128
    h.ds_state.dpad_hat = 8

    if kind == .Mouse {
        pt: win.POINT
        if win.GetCursorPos(&pt) {
            h.prev_cursor = pt
            h.has_cursor = true
        }
    }

    if kind == .Gamepad && len(path) > 0 {
        wpath := utf8_to_utf16_z(path, context.temp_allocator)
        // Try read+write first (needed for rumble & LED output reports).
        file := win.CreateFileW(
            cstring16(raw_data(wpath)),
            win.GENERIC_READ | win.GENERIC_WRITE,
            win.FILE_SHARE_READ | win.FILE_SHARE_WRITE,
            nil,
            win.OPEN_EXISTING,
            win.FILE_FLAG_OVERLAPPED,
            nil,
        )
        if file != win.INVALID_HANDLE_VALUE {
            h.can_write = true
            platform_debug_log("platform_open_device: CreateFileW RW succeeded")
        } else {
            rw_err := win.GetLastError()
            {
                buf: [128]u8
                pos := 0
                buf_append_str(buf[:], &pos, "platform_open_device: CreateFileW RW failed err=")
                buf_append_u32(buf[:], &pos, u32(rw_err))
                platform_debug_log(string(buf[:pos]))
            }
            file = win.CreateFileW(
                cstring16(raw_data(wpath)),
                win.GENERIC_READ,
                win.FILE_SHARE_READ | win.FILE_SHARE_WRITE,
                nil,
                win.OPEN_EXISTING,
                win.FILE_FLAG_OVERLAPPED,
                nil,
            )
            if file != win.INVALID_HANDLE_VALUE {
                platform_debug_log("platform_open_device: CreateFileW RO fallback succeeded")
            } else {
                ro_err := win.GetLastError()
                buf: [128]u8
                pos := 0
                buf_append_str(buf[:], &pos, "platform_open_device: CreateFileW RO failed err=")
                buf_append_u32(buf[:], &pos, u32(ro_err))
                platform_debug_log(string(buf[:pos]))
            }
        }

        if file != win.INVALID_HANDLE_VALUE {
            h.hid_file = file
            if model == .DualShock4 {
                // Requesting BT calibration feature report (0x05, 41 bytes) switches
                // DualShock 4 Bluetooth mode from minimal 0x01 into full 0x11 reports.
                bt_cal: [41]u8
                bt_cal[0] = DS4_REPORT_ID_BT_CALIB
                if win.HidD_GetFeature(file, &bt_cal[0], len(bt_cal)) {
                    h.transport = .Bluetooth
                    h.ds_state.transport = .Bluetooth
                    h.ds_state.usb_connected = false
                    _ = parse_ds4_calibration_bt(bt_cal[:], &h.ds_calib, true)
                    platform_debug_log("platform_open_device: HidD_GetFeature(0x05) detected Bluetooth")
                } else {
                    bt_err := win.GetLastError()
                    usb_cal: [37]u8
                    usb_cal[0] = DS4_REPORT_ID_USB_CALIB
                    if win.HidD_GetFeature(file, &usb_cal[0], len(usb_cal)) {
                        h.transport = .USB
                        h.ds_state.transport = .USB
                        h.ds_state.usb_connected = true
                        _ = parse_ds4_calibration_usb(usb_cal[:], &h.ds_calib)
                        platform_debug_log("platform_open_device: HidD_GetFeature(0x02) detected USB")
                    } else {
                        usb_err := win.GetLastError()
                        buf: [160]u8
                        pos := 0
                        buf_append_str(buf[:], &pos, "platform_open_device: HidD_GetFeature failed bt_err=")
                        buf_append_u32(buf[:], &pos, u32(bt_err))
                        buf_append_str(buf[:], &pos, " usb_err=")
                        buf_append_u32(buf[:], &pos, u32(usb_err))
                        platform_debug_log(string(buf[:pos]))
                    }
                }
            }

            win.InitializeCriticalSection(&h.lock)
            h.stop_event = win.CreateEventW(nil, true, false, nil)
            h.read_event = win.CreateEventW(nil, true, false, nil)
            if h.stop_event != nil && h.read_event != nil {
                h.thread = win.CreateThread(nil, 0, hid_reader_thread, h, 0, nil)
            }
        }
    }

    return Platform_Device_Handle(h)
}

platform_close_device :: proc(handle: Platform_Device_Handle) {
    if handle == nil {
        return
    }
    h := cast(^Win_Device_Handle)handle

    if h.thread != nil {
        STILL_ACTIVE :: win.DWORD(259)
        sync.atomic_store(&h.stop_requested, true)
        if h.stop_event != nil {
            _ = win.SetEvent(h.stop_event)
        }
        if h.hid_file != win.INVALID_HANDLE_VALUE {
            _ = win.CancelIoEx(h.hid_file, nil)
        }
        for {
            wait_res := win.WaitForSingleObject(h.thread, 1000)
            if wait_res == win.WAIT_OBJECT_0 {
                break
            }
            if h.stop_event != nil {
                _ = win.SetEvent(h.stop_event)
            }
            if h.hid_file != win.INVALID_HANDLE_VALUE {
                _ = win.CancelIoEx(h.hid_file, nil)
            }
            if wait_res == win.WAIT_TIMEOUT {
                continue
            }
            exit_code: win.DWORD
            if !win.GetExitCodeThread(h.thread, &exit_code) || exit_code != STILL_ACTIVE {
                platform_debug_log("platform_close_device: reader thread wait returned non-object status; proceeding with teardown")
                break
            }
            win.Sleep(1)
        }
        win.CloseHandle(h.thread)
        h.thread = nil
    }
    if h.stop_event != nil {
        win.CloseHandle(h.stop_event)
        h.stop_event = nil
    }
    if h.read_event != nil {
        win.CloseHandle(h.read_event)
        h.read_event = nil
    }
    if h.hid_file != win.INVALID_HANDLE_VALUE {
        win.DeleteCriticalSection(&h.lock)
        win.CloseHandle(h.hid_file)
        h.hid_file = win.INVALID_HANDLE_VALUE
    }
    free(h)
}

platform_is_device_connected :: proc(handle: Platform_Device_Handle) -> bool {
    if handle == nil {
        return false
    }
    return !sync.atomic_load(&(cast(^Win_Device_Handle)handle).disconnected)
}

platform_poll_keyboard :: proc(handle: Platform_Device_Handle, state: ^Raw_Keyboard_State, events: ^[dynamic]Raw_Event) {
    if handle == nil || state == nil {
        return
    }
    h := cast(^Win_Device_Handle)handle
    ts := win_tick_ms()

    for entry in g_vk_to_dik {
        down := (u16(win.GetAsyncKeyState(entry.vk)) & 0x8000) != 0
        val := u8(0x80) if down else u8(0x00)
        state.keys[entry.dik] = val
        if val != h.prev_keys[entry.dik] {
            h.prev_keys[entry.dik] = val
            if events != nil {
                append(events, Raw_Event{
                    offset    = u32(entry.dik),
                    data      = u32(val),
                    timestamp = ts,
                })
            }
        }
    }
}

platform_poll_mouse :: proc(handle: Platform_Device_Handle, state: ^Raw_Mouse_State, events: ^[dynamic]Raw_Event) {
    if handle == nil || state == nil {
        return
    }
    state.dx = 0
    state.dy = 0
    state.dz = 0

    h := cast(^Win_Device_Handle)handle
    ts := win_tick_ms()

    pt: win.POINT
    if win.GetCursorPos(&pt) {
        if h.has_cursor {
            dx := pt.x - h.prev_cursor.x
            dy := pt.y - h.prev_cursor.y
            state.dx = dx
            state.dy = dy
            if events != nil {
                if dx != 0 { append(events, Raw_Event{offset = 0, data = u32(dx), timestamp = ts}) }
                if dy != 0 { append(events, Raw_Event{offset = 4, data = u32(dy), timestamp = ts}) }
            }
        }
        h.prev_cursor = pt
        h.has_cursor = true
    }

    vks := [5]i32{win.VK_LBUTTON, win.VK_RBUTTON, win.VK_MBUTTON, win.VK_XBUTTON1, win.VK_XBUTTON2}
    for vk, i in vks {
        down := (u16(win.GetAsyncKeyState(vk)) & 0x8000) != 0
        val := u8(0x80) if down else u8(0x00)
        state.buttons[i] = val
        if val != h.prev_mbuttons[i] {
            h.prev_mbuttons[i] = val
            if events != nil {
                append(events, Raw_Event{
                    offset    = u32(12 + i),
                    data      = u32(val),
                    timestamp = ts,
                })
            }
        }
    }
}

platform_poll_gamepad :: proc(handle: Platform_Device_Handle, state: ^DualShock_State) {
    if handle == nil || state == nil {
        return
    }
    h := cast(^Win_Device_Handle)handle
    if h.hid_file == win.INVALID_HANDLE_VALUE {
        return
    }
    win.EnterCriticalSection(&h.lock)
    state^ = h.ds_state
    win.LeaveCriticalSection(&h.lock)
}

platform_write_hid_output :: proc(handle: Platform_Device_Handle, data: []u8) -> bool {
    if handle == nil || len(data) == 0 {
        return false
    }
    h := cast(^Win_Device_Handle)handle
    if h.hid_file == win.INVALID_HANDLE_VALUE || !h.can_write {
        return false
    }

    // Try asynchronous overlapped WriteFile first (fast path on USB & BT).
    ev := win.CreateEventW(nil, true, false, nil)
    if ev != nil {
        defer win.CloseHandle(ev)
        ov := win.OVERLAPPED{hEvent = ev}
        written: win.DWORD
        if win.WriteFile(h.hid_file, raw_data(data), u32(len(data)), &written, &ov) {
            return true
        }
        if win.GetLastError() == win.ERROR_IO_PENDING {
            if win.WaitForSingleObject(ev, 50) == win.WAIT_OBJECT_0 {
                return bool(win.GetOverlappedResult(h.hid_file, &ov, &written, false))
            }
            win.CancelIoEx(h.hid_file, &ov)
        }
    }

    // Fallback: synchronous HidD_SetOutputReport.
    return bool(win.HidD_SetOutputReport(h.hid_file, raw_data(data), u32(len(data))))
}

platform_is_window_foreground :: proc(hwnd: rawptr) -> bool {
    if hwnd == nil {
        return true
    }
    return win.GetForegroundWindow() == win.HWND(hwnd)
}

platform_set_event_notification :: proc(handle: Platform_Device_Handle, event_handle: rawptr) {
    if handle == nil {
        return
    }
    sync.atomic_store(&(cast(^Win_Device_Handle)handle).notify_event, event_handle)
}

platform_signal_event :: proc(event_handle: rawptr) {
    if event_handle != nil {
        _ = win.SetEvent(win.HANDLE(event_handle))
    }
}
