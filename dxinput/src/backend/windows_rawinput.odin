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
//   - DualShock 4 / DualSense / Generic HID I/O: CreateFileW + HidD_GetFeature
//     + HidD_GetPreparsedData / HidP_* + overlapped background ReadFile thread
//     + overlapped WriteFile rumble/LED
//   - Keyboard & Mouse: Singleton HWND_MESSAGE WM_INPUT Raw Input background
//     sink (RIDEV_INPUTSINK) with mutex-protected snapshots + ring buffers,
//     falling back to GetAsyncKeyState / GetCursorPos if sink init fails.
// ============================================================================

foreign import win_user32_extra "system:User32.lib"
foreign import win_advapi32_extra "system:Advapi32.lib"
foreign import win_kernel32_extra "system:Kernel32.lib"

@(default_calling_convention = "system")
foreign win_user32_extra {
    GetKeyNameTextW              :: proc(lParam: win.LONG, lpString: win.LPWSTR, cchSize: win.c_int) -> win.c_int ---
    GetRegisteredRawInputDevices :: proc(pRawInputDevices: [^]win.RAWINPUTDEVICE, puiNumDevices: ^win.UINT, cbSize: win.UINT) -> win.UINT ---
    ClipCursor                   :: proc(lpRect: ^win.RECT) -> win.BOOL ---
    ShowCursor                   :: proc(bShow: win.BOOL) -> win.c_int ---
    GetClientRect                :: proc(hWnd: win.HWND, lpRect: ^win.RECT) -> win.BOOL ---
    ClientToScreen               :: proc(hWnd: win.HWND, lpPoint: ^win.POINT) -> win.BOOL ---
}

@(default_calling_convention = "system")
foreign win_advapi32_extra {
    RegDeleteTreeW :: proc(hKey: win.HKEY, lpSubKey: win.LPCWSTR) -> win.LSTATUS ---
}

@(default_calling_convention = "system")
foreign win_kernel32_extra {
    GetModuleHandleExW :: proc(dwFlags: win.DWORD, lpModuleName: win.LPCWSTR, phModule: ^win.HMODULE) -> win.BOOL ---
}

@(private)
GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT :: win.DWORD(0x00000002)
@(private)
GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS       :: win.DWORD(0x00000004)

@(private)
WM_APP_UPDATE_COOP :: win.UINT(0x8001)
@(private)
WM_APP_STOP        :: win.UINT(0x8002)

@(private)
DISCL_EXCLUSIVE_FLAG :: u32(0x00000001)
@(private)
DISCL_NOWINKEY_FLAG  :: u32(0x00000010)

@(private)
HID_USAGE_GENERIC_HATSWITCH :: win.USAGE(0x39)

@(private)
win_tick_ms :: proc "contextless" () -> u32 {
    ft: win.FILETIME
    win.GetSystemTimeAsFileTime(&ft)
    t100ns := u64(ft.dwLowDateTime) | (u64(ft.dwHighDateTime) << 32)
    return u32(t100ns / 10000)
}

platform_tick_ms :: proc() -> u32 {
    return win_tick_ms()
}

// ----------------------------------------------------------------------------
// Complete standard VK_* -> DirectInput DIK_* scancode lookup
// (Note: Numpad Enter 0x9C shares VK_RETURN 0x0D with main Enter 0x1C and is
// distinguished via Raw Input E0 + MakeCode 0x1C.)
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
    {0x6A, 0x37}, // MULTIPLY (NUM *)
    {0xA4, 0x38}, // LMENU (LALT)
    {0x20, 0x39}, // SPACE
    {0x14, 0x3A}, // CAPITAL
    {0x70, 0x3B}, {0x71, 0x3C}, {0x72, 0x3D}, {0x73, 0x3E}, {0x74, 0x3F},
    {0x75, 0x40}, {0x76, 0x41}, {0x77, 0x42}, {0x78, 0x43}, {0x79, 0x44},
    {0x90, 0x45}, // NUMLOCK
    {0x91, 0x46}, // SCROLL
    {0x67, 0x47}, // NUMPAD7
    {0x68, 0x48}, // NUMPAD8
    {0x69, 0x49}, // NUMPAD9
    {0x6D, 0x4A}, // SUBTRACT (NUM -)
    {0x64, 0x4B}, // NUMPAD4
    {0x65, 0x4C}, // NUMPAD5
    {0x66, 0x4D}, // NUMPAD6
    {0x6B, 0x4E}, // ADD (NUM +)
    {0x61, 0x4F}, // NUMPAD1
    {0x62, 0x50}, // NUMPAD2
    {0x63, 0x51}, // NUMPAD3
    {0x60, 0x52}, // NUMPAD0
    {0x6E, 0x53}, // DECIMAL (NUM .)
    {0x7A, 0x57}, // F11
    {0x7B, 0x58}, // F12
    {0xB1, 0x90}, // MEDIA_PREV_TRACK
    {0xB0, 0x99}, // MEDIA_NEXT_TRACK
    {0xA3, 0x9D}, // RCONTROL
    {0xAD, 0xA0}, // VOLUME_MUTE
    {0xB3, 0xA2}, // MEDIA_PLAY_PAUSE
    {0xB2, 0xA4}, // MEDIA_STOP
    {0xAE, 0xAE}, // VOLUME_DOWN
    {0xAF, 0xB0}, // VOLUME_UP
    {0x6F, 0xB5}, // DIVIDE (NUM /)
    {0x2C, 0xB7}, // SYSRQ / PRINTSCREEN
    {0xA5, 0xB8}, // RMENU (RALT)
    {0x13, 0xC5}, // PAUSE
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
    {0x5B, 0xDB}, // LWIN
    {0x5C, 0xDC}, // RWIN
    {0x5D, 0xDD}, // APPS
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
        return parse_dualsense_report(report, state)
    case .GenericHID, .XInputPassthrough, .Unknown:
        return false
    }
    return false
}

// ----------------------------------------------------------------------------
// Singleton WM_INPUT Raw Input background sink (message-only HWND_MESSAGE)
// ----------------------------------------------------------------------------
@(private)
RAW_EVENT_RING_CAP :: 512 // power of 2

@(private)
Raw_Event_Ring :: struct {
    buf: [RAW_EVENT_RING_CAP]Raw_Event,
    seq: u32, // monotonically incremented on every push
}

@(private)
raw_ring_push :: #force_inline proc "contextless" (ring: ^Raw_Event_Ring, ev: Raw_Event) {
    ring.buf[ring.seq & (RAW_EVENT_RING_CAP - 1)] = ev
    ring.seq += 1
}

@(private)
g_raw_sink_init_lock: sync.Mutex
@(private)
g_raw_sink_attempted: bool
@(private)
g_raw_sink_active: bool
@(private)
g_raw_sink_cs_init: bool
@(private)
g_raw_sink_cs: win.CRITICAL_SECTION
@(private)
g_raw_sink_ready_event: win.HANDLE
@(private)
g_raw_sink_thread: win.HANDLE
@(private)
g_raw_sink_thread_id: win.DWORD
@(private)
g_raw_sink_hwnd: win.HWND

@(private)
g_raw_kbd_state: Raw_Keyboard_State
@(private)
g_raw_kbd_ring: Raw_Event_Ring
@(private)
g_raw_mouse_buttons: [8]u8
@(private)
g_raw_mouse_x: i32
@(private)
g_raw_mouse_y: i32
@(private)
g_raw_mouse_z: i32
@(private)
g_raw_mouse_ring: Raw_Event_Ring

@(private)
g_kbd_coop_flags: u32
@(private)
g_mouse_coop_flags: u32

@(private)
raw_sink_register_devices :: proc "contextless" (hwnd: win.HWND) -> bool {
    if hwnd == nil {
        return false
    }

    win.EnterCriticalSection(&g_raw_sink_cs)
    kbd_coop   := g_kbd_coop_flags
    mouse_coop := g_mouse_coop_flags
    win.LeaveCriticalSection(&g_raw_sink_cs)

    kbd_flags   := win.DWORD(win.RIDEV_INPUTSINK)
    mouse_flags := win.DWORD(win.RIDEV_INPUTSINK)

    if (kbd_coop & DISCL_NOWINKEY_FLAG) != 0 {
        kbd_flags |= win.RIDEV_NOHOTKEYS
    }
    if (kbd_coop & DISCL_EXCLUSIVE_FLAG) != 0 {
        kbd_flags |= win.RIDEV_NOLEGACY
    }
    if (mouse_coop & DISCL_EXCLUSIVE_FLAG) != 0 {
        mouse_flags |= win.RIDEV_NOLEGACY
    }

    // Check if the host game already registered Raw Input for mouse or keyboard.
    // Win32 only allows one target HWND per (UsagePage, Usage) per process, so
    // registering unconditionally would steal WM_INPUT from the game itself.
    mouse_owned_by_game := false
    kbd_owned_by_game   := false
    existing_count: win.UINT = 0
    _ = GetRegisteredRawInputDevices(nil, &existing_count, size_of(win.RAWINPUTDEVICE))
    if existing_count > 0 && existing_count <= 64 {
        existing: [64]win.RAWINPUTDEVICE
        n := GetRegisteredRawInputDevices(raw_data(existing[:]), &existing_count, size_of(win.RAWINPUTDEVICE))
        if n != max(win.UINT) {
            for i in 0 ..< int(n) {
                d := existing[i]
                if d.usUsagePage == win.HID_USAGE_PAGE_GENERIC && d.hwndTarget != nil && d.hwndTarget != hwnd {
                    if d.usUsage == win.HID_USAGE_GENERIC_MOUSE {
                        mouse_owned_by_game = true
                    } else if d.usUsage == win.HID_USAGE_GENERIC_KEYBOARD {
                        kbd_owned_by_game = true
                    }
                }
            }
        }
    }

    rids: [2]win.RAWINPUTDEVICE
    rid_count: win.UINT = 0
    if !mouse_owned_by_game {
        rids[rid_count] = win.RAWINPUTDEVICE{
            usUsagePage = win.HID_USAGE_PAGE_GENERIC,
            usUsage     = win.HID_USAGE_GENERIC_MOUSE,
            dwFlags     = mouse_flags,
            hwndTarget  = hwnd,
        }
        rid_count += 1
    }
    if !kbd_owned_by_game {
        rids[rid_count] = win.RAWINPUTDEVICE{
            usUsagePage = win.HID_USAGE_PAGE_GENERIC,
            usUsage     = win.HID_USAGE_GENERIC_KEYBOARD,
            dwFlags     = kbd_flags,
            hwndTarget  = hwnd,
        }
        rid_count += 1
    }
    if rid_count == 0 {
        return false
    }
    if win.RegisterRawInputDevices(&rids[0], rid_count, size_of(win.RAWINPUTDEVICE)) {
        return true
    }

    // Retry with plain RIDEV_INPUTSINK if optional exclusive/hotkey flags were rejected.
    for i in 0 ..< int(rid_count) {
        rids[i].dwFlags = win.RIDEV_INPUTSINK
    }
    return bool(win.RegisterRawInputDevices(&rids[0], rid_count, size_of(win.RAWINPUTDEVICE)))
}

@(private)
raw_sink_wndproc :: proc "system" (hwnd: win.HWND, msg: win.UINT, wParam: win.WPARAM, lParam: win.LPARAM) -> win.LRESULT {
    switch msg {
    case win.WM_INPUT:
        raw_buf: [16]u64 // 128 bytes, 8-byte aligned
        sz := win.UINT(size_of(raw_buf))
        got := win.GetRawInputData(
            win.HRAWINPUT(lParam),
            win.RID_INPUT,
            &raw_buf[0],
            &sz,
            size_of(win.RAWINPUTHEADER),
        )
        if got == ~win.UINT(0) || got < size_of(win.RAWINPUTHEADER) {
            return win.DefWindowProcW(hwnd, msg, wParam, lParam)
        }

        raw := cast(^win.RAWINPUT)&raw_buf[0]
        ts := win_tick_ms()

        win.EnterCriticalSection(&g_raw_sink_cs)
        switch raw.header.dwType {
        case win.RIM_TYPEMOUSE:
            m := raw.data.mouse
            if (m.usFlags & 0x01) == win.MOUSE_MOVE_RELATIVE {
                dx := i32(m.lLastX)
                dy := i32(m.lLastY)
                if dx != 0 {
                    g_raw_mouse_x += dx
                    raw_ring_push(&g_raw_mouse_ring, Raw_Event{offset = 0, data = u32(dx), timestamp = ts})
                }
                if dy != 0 {
                    g_raw_mouse_y += dy
                    raw_ring_push(&g_raw_mouse_ring, Raw_Event{offset = 4, data = u32(dy), timestamp = ts})
                }
            }

            bf := m.usButtonFlags
            if (bf & win.RI_MOUSE_WHEEL) != 0 {
                dz := i32(i16(m.usButtonData))
                if dz != 0 {
                    g_raw_mouse_z += dz
                    raw_ring_push(&g_raw_mouse_ring, Raw_Event{offset = 8, data = u32(dz), timestamp = ts})
                }
            }

            down_masks := [5]u16{
                win.RI_MOUSE_BUTTON_1_DOWN,
                win.RI_MOUSE_BUTTON_2_DOWN,
                win.RI_MOUSE_BUTTON_3_DOWN,
                win.RI_MOUSE_BUTTON_4_DOWN,
                win.RI_MOUSE_BUTTON_5_DOWN,
            }
            up_masks := [5]u16{
                win.RI_MOUSE_BUTTON_1_UP,
                win.RI_MOUSE_BUTTON_2_UP,
                win.RI_MOUSE_BUTTON_3_UP,
                win.RI_MOUSE_BUTTON_4_UP,
                win.RI_MOUSE_BUTTON_5_UP,
            }
            for i in 0 ..< 5 {
                if (bf & down_masks[i]) != 0 {
                    g_raw_mouse_buttons[i] = 0x80
                    raw_ring_push(&g_raw_mouse_ring, Raw_Event{offset = u32(12 + i), data = 0x80, timestamp = ts})
                } else if (bf & up_masks[i]) != 0 {
                    g_raw_mouse_buttons[i] = 0x00
                    raw_ring_push(&g_raw_mouse_ring, Raw_Event{offset = u32(12 + i), data = 0x00, timestamp = ts})
                }
            }

        case win.RIM_TYPEKEYBOARD:
            kb := raw.data.keyboard
            if kb.MakeCode != 0xFF && kb.VKey != 0xFF {
                pressed := (kb.Flags & win.RI_KEY_BREAK) == 0
                is_e0   := (kb.Flags & win.RI_KEY_E0) != 0
                is_e1   := (kb.Flags & win.RI_KEY_E1) != 0

                dik := u8(0)
                skip := false
                if is_e1 {
                    // Pause/Break emits E1 1D 45; treat 0x1D as DIK_PAUSE (0xC5), ignore trailing 0x45.
                    if kb.MakeCode == 0x1D {
                        dik = 0xC5
                    } else {
                        skip = true
                    }
                } else if is_e0 && (kb.MakeCode == 0x2A || kb.MakeCode == 0x36) {
                    // Ignore fake extended shift prefixes emitted with PrintScreen / arrows.
                    skip = true
                } else if kb.VKey == 0x13 {
                    dik = 0xC5
                } else {
                    dik = u8(kb.MakeCode & 0x7F) | (u8(0x80) if is_e0 else u8(0x00))
                }

                if !skip && dik != 0 {
                    val := u8(0x80) if pressed else u8(0x00)
                    if g_raw_kbd_state.keys[dik] != val {
                        g_raw_kbd_state.keys[dik] = val
                        raw_ring_push(&g_raw_kbd_ring, Raw_Event{offset = u32(dik), data = u32(val), timestamp = ts})
                    }
                }
            }
        }
        win.LeaveCriticalSection(&g_raw_sink_cs)
        return 0

    case WM_APP_UPDATE_COOP:
        _ = raw_sink_register_devices(hwnd)
        return 0

    case WM_APP_STOP:
        _ = win.DestroyWindow(hwnd)
        return 0

    case win.WM_DESTROY:
        win.PostQuitMessage(0)
        return 0
    }

    return win.DefWindowProcW(hwnd, msg, wParam, lParam)
}

@(private)
raw_sink_signal_ready :: proc "system" () {
    win.EnterCriticalSection(&g_raw_sink_cs)
    ev := g_raw_sink_ready_event
    if ev != nil {
        _ = win.SetEvent(ev)
    }
    win.LeaveCriticalSection(&g_raw_sink_cs)
}

@(private)
raw_sink_thread_proc :: proc "system" (param: rawptr) -> win.DWORD {
    g_raw_sink_thread_id = win.GetCurrentThreadId()

    hmod: win.HMODULE
    _ = GetModuleHandleExW(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        cast(win.LPCWSTR)rawptr(raw_sink_wndproc),
        &hmod,
    )
    hinst := win.HINSTANCE(hmod)

    cls_name := [?]win.WCHAR{
        'D','X','I','n','p','u','t','R','a','w','S','i','n','k','C','l','s', 0,
    }
    wc := win.WNDCLASSEXW{
        cbSize        = size_of(win.WNDCLASSEXW),
        lpfnWndProc   = raw_sink_wndproc,
        hInstance     = hinst,
        lpszClassName = win.LPCWSTR(&cls_name[0]),
    }
    _ = win.RegisterClassExW(&wc)

    hwnd := win.CreateWindowExW(
        0,
        win.LPCWSTR(&cls_name[0]),
        win.LPCWSTR(&cls_name[0]),
        0,
        0, 0, 0, 0,
        win.HWND_MESSAGE,
        nil,
        hinst,
        nil,
    )
    if hwnd == nil {
        raw_sink_signal_ready()
        return 1
    }

    if !raw_sink_register_devices(hwnd) {
        _ = win.DestroyWindow(hwnd)
        raw_sink_signal_ready()
        return 2
    }

    g_raw_sink_hwnd = hwnd
    sync.atomic_store(&g_raw_sink_active, true)
    raw_sink_signal_ready()

    msg: win.MSG
    for {
        ret := win.GetMessageW(&msg, nil, 0, 0)
        if ret <= 0 {
            break
        }
        _ = win.TranslateMessage(&msg)
        _ = win.DispatchMessageW(&msg)
    }

    sync.atomic_store(&g_raw_sink_active, false)
    g_raw_sink_hwnd = nil
    return 0
}

@(private)
ensure_raw_input_sink :: proc() -> bool {
    if sync.atomic_load(&g_raw_sink_active) {
        return true
    }

    sync.mutex_lock(&g_raw_sink_init_lock)
    defer sync.mutex_unlock(&g_raw_sink_init_lock)

    if sync.atomic_load(&g_raw_sink_active) {
        return true
    }
    if g_raw_sink_attempted {
        return false
    }
    g_raw_sink_attempted = true

    if !g_raw_sink_cs_init {
        win.InitializeCriticalSection(&g_raw_sink_cs)
        g_raw_sink_cs_init = true
    }

    g_raw_sink_ready_event = win.CreateEventW(nil, true, false, nil)
    if g_raw_sink_ready_event == nil {
        return false
    }

    g_raw_sink_thread = win.CreateThread(nil, 0, raw_sink_thread_proc, nil, 0, nil)
    if g_raw_sink_thread == nil {
        win.EnterCriticalSection(&g_raw_sink_cs)
        ev := g_raw_sink_ready_event
        g_raw_sink_ready_event = nil
        win.LeaveCriticalSection(&g_raw_sink_cs)
        if ev != nil {
            win.CloseHandle(ev)
        }
        return false
    }

    _ = win.WaitForSingleObject(g_raw_sink_ready_event, 2000)

    win.EnterCriticalSection(&g_raw_sink_cs)
    ev := g_raw_sink_ready_event
    g_raw_sink_ready_event = nil
    win.LeaveCriticalSection(&g_raw_sink_cs)
    if ev != nil {
        win.CloseHandle(ev)
    }

    active := sync.atomic_load(&g_raw_sink_active)
    if !active {
        platform_debug_log("ensure_raw_input_sink: failed to start WM_INPUT sink; using fallback polling")
    } else {
        platform_debug_log("ensure_raw_input_sink: WM_INPUT background sink active")
    }
    return active
}

@(private)
raw_ring_drain :: proc(ring: ^Raw_Event_Ring, cursor: ^u32, events: ^[dynamic]Raw_Event) {
    head := ring.seq
    tail := cursor^
    if head - tail > RAW_EVENT_RING_CAP {
        tail = head - RAW_EVENT_RING_CAP
    }
    if events != nil {
        for tail != head {
            append(events, ring.buf[tail & (RAW_EVENT_RING_CAP - 1)])
            tail += 1
        }
    }
    cursor^ = head
}

// ----------------------------------------------------------------------------
// Device handle state (per open DirectInputDevice8)
// ----------------------------------------------------------------------------
Win_Device_Handle :: struct {
    kind:      Device_Kind,
    model:     Controller_Model,
    transport: DS4_Transport,

    // Cooperative level
    coop_hwnd:  win.HWND,
    coop_flags: u32,

    // Keyboard & Mouse snapshot / Raw Input ring cursor tracking
    prev_keys:      [256]u8,
    prev_cursor:    win.POINT,
    has_cursor:     bool,
    prev_mbuttons:  [8]u8,
    kbd_read_seq:   u32,
    mouse_read_seq: u32,
    prev_raw_x:     i32,
    prev_raw_y:     i32,
    prev_raw_z:     i32,

    // HID Gamepad (DualShock 4 / DualSense / Generic HID)
    hid_file:         win.HANDLE,
    can_write:        bool,
    disconnected:     bool,
    stop_requested:   bool,
    stop_event:       win.HANDLE,
    read_event:       win.HANDLE,
    notify_event:     rawptr,
    thread:           win.HANDLE,
    lock:             win.CRITICAL_SECTION,
    ds_state:         DualShock_State,
    ds_calib:         DS4_Calibration,
    preparsed_data:   win.PHIDP_PREPARSED_DATA,
    hid_caps:         win.HIDP_CAPS,
    value_caps:       []win.HIDP_VALUE_CAPS,
    button_caps:      []win.HIDP_BUTTON_CAPS,
    input_report_len: u32,
    num_axes:         u8,
    num_buttons:      u8,
    num_povs:         u8,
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
    out := make([]win.WCHAR, len(src) + 1, allocator)
    for i in 0 ..< len(src) {
        out[i] = win.WCHAR(src[i])
    }
    out[len(src)] = 0
    return out
}

@(private)
ascii_contains_ci :: proc "contextless" (haystack, needle: string) -> bool {
    if len(needle) == 0 {
        return true
    }
    if len(needle) > len(haystack) {
        return false
    }
    for i := 0; i <= len(haystack) - len(needle); i += 1 {
        matched := true
        for j in 0 ..< len(needle) {
            a := haystack[i + j]
            b := needle[j]
            if a >= 'a' && a <= 'z' { a -= 32 }
            if b >= 'a' && b <= 'z' { b -= 32 }
            if a != b {
                matched = false
                break
            }
        }
        if matched {
            return true
        }
    }
    return false
}

// ----------------------------------------------------------------------------
// Opt-in Win32 diagnostic logger -> ds4_input_debug.log (enabled via DXINPUT_DEBUG=1/true)
// ----------------------------------------------------------------------------
@(private)
g_log_mutex: sync.Mutex
@(private)
g_debug_logging_checked: bool
@(private)
g_debug_logging_enabled: bool

platform_set_debug_logging :: proc(enabled: bool) {
    sync.mutex_lock(&g_log_mutex)
    g_debug_logging_checked = true
    g_debug_logging_enabled = enabled
    sync.mutex_unlock(&g_log_mutex)
}

@(private)
check_debug_logging_locked :: proc() -> bool {
    if g_debug_logging_checked {
        return g_debug_logging_enabled
    }
    g_debug_logging_checked = true
    env_name := [?]win.WCHAR{'D','X','I','N','P','U','T','_','D','E','B','U','G', 0}
    env_buf: [32]win.WCHAR
    n := win.GetEnvironmentVariableW(win.LPCWSTR(&env_name[0]), &env_buf[0], u32(len(env_buf)))
    if n == 1 && env_buf[0] == '1' {
        g_debug_logging_enabled = true
    } else if n == 4 {
        c0 := env_buf[0] | 0x20
        c1 := env_buf[1] | 0x20
        c2 := env_buf[2] | 0x20
        c3 := env_buf[3] | 0x20
        if c0 == 't' && c1 == 'r' && c2 == 'u' && c3 == 'e' {
            g_debug_logging_enabled = true
        }
    }
    return g_debug_logging_enabled
}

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

    if !check_debug_logging_locked() {
        return
    }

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

// ----------------------------------------------------------------------------
// Generic HID helpers using HidP_* preparsed data
// ----------------------------------------------------------------------------
@(private)
count_hid_caps :: proc(
    preparsed: win.PHIDP_PREPARSED_DATA,
    caps: ^win.HIDP_CAPS,
) -> (num_axes, num_buttons, num_povs: u32) {
    if preparsed == nil || caps == nil {
        return 0, 0, 0
    }

    if caps.NumberInputValueCaps > 0 {
        vc_len := caps.NumberInputValueCaps
        vbuf := make([]win.HIDP_VALUE_CAPS, vc_len, context.temp_allocator)
        if win.HidP_GetValueCaps(.Input, raw_data(vbuf), &vc_len, preparsed) == win.HIDP_STATUS_SUCCESS {
            axis_seen: [8]bool
            for i in 0 ..< int(vc_len) {
                vc := vbuf[i]
                if vc.UsagePage != win.HID_USAGE_PAGE_GENERIC {
                    continue
                }
                u_min := u16(vc.Range.UsageMin) if bool(vc.IsRange) else u16(vc.NotRange.Usage)
                u_max := u16(vc.Range.UsageMax) if bool(vc.IsRange) else u16(vc.NotRange.Usage)
                for u := u_min; u <= u_max; u += 1 {
                    if u >= 0x30 && u <= 0x37 {
                        axis_seen[u - 0x30] = true
                    } else if u == u16(HID_USAGE_GENERIC_HATSWITCH) {
                        num_povs += 1
                    }
                    if u == 0xFFFF {
                        break
                    }
                }
            }
            for s in axis_seen {
                if s {
                    num_axes += 1
                }
            }
        }
    }

    if caps.NumberInputButtonCaps > 0 {
        bc_len := caps.NumberInputButtonCaps
        bbuf := make([]win.HIDP_BUTTON_CAPS, bc_len, context.temp_allocator)
        if win.HidP_GetButtonCaps(.Input, raw_data(bbuf), &bc_len, preparsed) == win.HIDP_STATUS_SUCCESS {
            max_btn := u32(0)
            for i in 0 ..< int(bc_len) {
                bc := bbuf[i]
                if bc.UsagePage != win.HID_USAGE_PAGE_BUTTON {
                    continue
                }
                if bool(bc.IsRange) {
                    if u32(bc.Range.UsageMax) > max_btn {
                        max_btn = u32(bc.Range.UsageMax)
                    }
                } else {
                    if u32(bc.NotRange.Usage) > max_btn {
                        max_btn = u32(bc.NotRange.Usage)
                    }
                }
            }
            if max_btn > 128 {
                max_btn = 128
            }
            num_buttons = max_btn
        }
    }
    return num_axes, num_buttons, num_povs
}

@(private)
hid_normalize_value_0_65535 :: proc "contextless" (raw: u32, bit_size: u16, lmin, lmax: i32) -> i32 {
    val := i64(raw)
    if lmin < 0 && bit_size > 0 && bit_size < 32 {
        sign_bit := u32(1) << (bit_size - 1)
        mask := (u32(1) << bit_size) - 1
        r := raw & mask
        if (r & sign_bit) != 0 {
            val = i64(i32(r | (~mask)))
        } else {
            val = i64(r)
        }
    }

    eff_min := i64(lmin)
    eff_max := i64(lmax)
    if eff_max <= eff_min {
        if bit_size > 0 && bit_size <= 31 {
            eff_min = 0
            eff_max = (i64(1) << bit_size) - 1
        } else {
            eff_min = 0
            eff_max = 65535
        }
    }

    if val < eff_min { val = eff_min }
    if val > eff_max { val = eff_max }
    span := eff_max - eff_min
    if span <= 0 {
        return 32768
    }
    return i32(((val - eff_min) * 65535) / span)
}

@(private)
win_parse_generic_hid_report :: proc "contextless" (h: ^Win_Device_Handle, report: []u8, out: ^DualShock_State) -> bool {
    if h == nil || out == nil || h.preparsed_data == nil || len(report) == 0 {
        return false
    }

    out^ = {}
    out.model = .GenericHID
    out.transport = h.transport
    out.has_generic_layout = true
    out.left_x = 128
    out.left_y = 128
    out.right_x = 128
    out.right_y = 128
    out.sliders[0] = 128
    out.sliders[1] = 128
    out.dpad_hat = 8
    out.povs = {0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF}
    out.num_buttons = h.num_buttons

    rep_ptr := cast(win.PCHAR)raw_data(report)
    rep_len := win.ULONG(len(report))
    report_id := report[0]

    // Axes & hat switches from cached Input value caps.
    for i in 0 ..< len(h.value_caps) {
        vc := h.value_caps[i]
        if vc.UsagePage != win.HID_USAGE_PAGE_GENERIC {
            continue
        }
        if vc.ReportID != 0 && u8(vc.ReportID) != report_id {
            continue
        }
        u_min := u16(vc.Range.UsageMin) if bool(vc.IsRange) else u16(vc.NotRange.Usage)
        u_max := u16(vc.Range.UsageMax) if bool(vc.IsRange) else u16(vc.NotRange.Usage)
        for u := u_min; u <= u_max; u += 1 {
            if u >= 0x30 && u <= 0x37 {
                raw_val: win.ULONG
                status := win.HidP_GetUsageValue(
                    .Input,
                    vc.UsagePage,
                    vc.LinkCollection,
                    win.USAGE(u),
                    &raw_val,
                    h.preparsed_data,
                    rep_ptr,
                    rep_len,
                )
                if status == win.HIDP_STATUS_SUCCESS {
                    slot := u - 0x30
                    norm := hid_normalize_value_0_65535(raw_val, vc.BitSize, vc.LogicalMin, vc.LogicalMax)
                    out.generic_axes[slot] = norm
                    out.generic_axis_present[slot] = true
                    bval := u8(norm >> 8)
                    switch slot {
                    case 0: out.left_x     = bval
                    case 1: out.left_y     = bval
                    case 2: out.right_x    = bval
                    case 3: out.l2_trigger = bval
                    case 4: out.r2_trigger = bval
                    case 5: out.right_y    = bval
                    case 6: out.sliders[0] = bval
                    case 7: out.sliders[1] = bval
                    }
                }
            } else if u == u16(HID_USAGE_GENERIC_HATSWITCH) {
                raw_hat: win.ULONG
                status := win.HidP_GetUsageValue(
                    .Input,
                    vc.UsagePage,
                    vc.LinkCollection,
                    win.USAGE(u),
                    &raw_hat,
                    h.preparsed_data,
                    rep_ptr,
                    rep_len,
                )
                if status == win.HIDP_STATUS_SUCCESS {
                    hval := i32(raw_hat)
                    if hval >= vc.LogicalMin && hval <= vc.LogicalMax {
                        hat_idx := u8(hval - vc.LogicalMin)
                        if hat_idx <= 7 {
                            out.dpad_hat = hat_idx
                            out.povs[0] = dpad_hat_to_di_pov(hat_idx)
                        }
                    }
                }
            }
            if u == 0xFFFF {
                break
            }
        }
    }

    // Buttons on usage page 0x09 (Button).
    usages: [128]win.USAGE
    usage_len := win.ULONG(len(usages))
    bstatus := win.HidP_GetUsages(
        .Input,
        win.HID_USAGE_PAGE_BUTTON,
        0,
        &usages[0],
        &usage_len,
        h.preparsed_data,
        rep_ptr,
        rep_len,
    )
    if bstatus == win.HIDP_STATUS_SUCCESS {
        for i in 0 ..< int(usage_len) {
            u := u32(usages[i])
            if u >= 1 && u <= 128 {
                idx := u - 1
                out.extra_buttons[idx] = 0x80
                if idx < 14 {
                    out.buttons[idx] = 0x80
                }
            }
        }
    }

    return true
}

@(private)
g_last_logged_hid_count: i32 = -1

// Enumerate live HID gamepads (DualShock 4, DualSense, and generic HID gamepads/joysticks).
// Skips XInput devices (paths containing "&IG_" / "IG_") so system XInput passthrough handles them.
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

        // Accept Generic Desktop Joystick (0x04) / Gamepad (0x05) collections.
        if info.hid.usUsagePage != win.HID_USAGE_PAGE_GENERIC ||
            (info.hid.usUsage != win.HID_USAGE_GENERIC_JOYSTICK && info.hid.usUsage != win.HID_USAGE_GENERIC_GAMEPAD) {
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

        // Skip real Xbox XInput HID interfaces (handled by system XInput passthrough).
        if ascii_contains_ci(path, "&IG_") || ascii_contains_ci(path, "IG_") {
            if should_log {
                platform_debug_log("  -> skipped XInput IG_ interface")
            }
            delete(path, allocator)
            continue
        }

        model, is_ds := is_dualshock_device(vid, pid)
        if !is_ds {
            model = .GenericHID
        }

        transport := DS4_Transport.Bluetooth if info.hid.dwVersionNumber == 0 else DS4_Transport.USB
        disp_name := "Generic HID Gamepad"
        switch model {
        case .DualShock4: disp_name = "Sony DualShock 4 Wireless Controller"
        case .DualSense:  disp_name = "Sony DualSense Wireless Controller"
        case .GenericHID, .XInputPassthrough, .Unknown:
        }

        num_axes    := u32(6)
        num_buttons := u32(14)
        num_povs    := u32(1)
        if model == .GenericHID {
            pp_size: win.UINT
            if win.GetRawInputDeviceInfoW(item.hDevice, win.RIDI_PREPARSEDDATA, nil, &pp_size) != ~win.UINT(0) && pp_size > 0 {
                pp_buf := make([]u8, pp_size, context.temp_allocator)
                if win.GetRawInputDeviceInfoW(item.hDevice, win.RIDI_PREPARSEDDATA, raw_data(pp_buf), &pp_size) != ~win.UINT(0) {
                    preparsed := cast(win.PHIDP_PREPARSED_DATA)raw_data(pp_buf)
                    caps: win.HIDP_CAPS
                    if win.HidP_GetCaps(preparsed, &caps) == win.HIDP_STATUS_SUCCESS {
                        num_axes, num_buttons, num_povs = count_hid_caps(preparsed, &caps)
                    }
                }
            }

            // Try to fetch USB/BT product name string (best effort, non-fatal).
            pfile := win.CreateFileW(
                cstring16(raw_data(wname)),
                0,
                win.FILE_SHARE_READ | win.FILE_SHARE_WRITE,
                nil,
                win.OPEN_EXISTING,
                0,
                nil,
            )
            if pfile != win.INVALID_HANDLE_VALUE {
                prod_buf: [128]win.WCHAR
                if win.HidD_GetProductString(pfile, &prod_buf[0], size_of(prod_buf)) && prod_buf[0] != 0 {
                    disp_name = utf16_slice_to_utf8(prod_buf[:], context.temp_allocator)
                }
                win.CloseHandle(pfile)
            }
        }

        append(&out, Platform_Device_Desc{
            kind        = .Gamepad,
            model       = model,
            vid         = vid,
            pid         = pid,
            transport   = transport,
            name        = strings.clone(disp_name, allocator),
            path        = path,
            usage_page  = u16(info.hid.usUsagePage),
            usage       = u16(info.hid.usUsage),
            num_axes    = num_axes,
            num_buttons = num_buttons,
            num_povs    = num_povs,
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

    report_buf: [256]u8
    read_len := u32(len(report_buf))
    if h.input_report_len > 0 && h.input_report_len < read_len {
        read_len = h.input_report_len
    }
    handles := [2]win.HANDLE{h.stop_event, h.read_event}

    for {
        if sync.atomic_load(&h.stop_requested) || win.WaitForSingleObject(h.stop_event, 0) == win.WAIT_OBJECT_0 {
            break
        }
        win.ResetEvent(h.read_event)
        ov := win.OVERLAPPED{hEvent = h.read_event}
        bytes_read: win.DWORD

        ok := win.ReadFile(h.hid_file, &report_buf[0], read_len, &bytes_read, &ov)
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
                sync.atomic_store(&h.disconnected, true)
                break
            }
        }

        if bytes_read > 0 {
            parsed: DualShock_State
            parsed_ok := false
            switch h.model {
            case .DualShock4:
                parsed_ok = parse_ds4_report(report_buf[:bytes_read], &parsed)
            case .DualSense:
                parsed_ok = parse_dualsense_report(report_buf[:bytes_read], &parsed)
            case .GenericHID:
                parsed_ok = win_parse_generic_hid_report(h, report_buf[:bytes_read], &parsed)
            case .XInputPassthrough, .Unknown:
            }
            if parsed_ok {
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
    h.ds_state.povs = {0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF}

    if kind == .Keyboard || kind == .Mouse {
        if ensure_raw_input_sink() {
            win.EnterCriticalSection(&g_raw_sink_cs)
            h.kbd_read_seq   = g_raw_kbd_ring.seq
            h.mouse_read_seq = g_raw_mouse_ring.seq
            h.prev_raw_x     = g_raw_mouse_x
            h.prev_raw_y     = g_raw_mouse_y
            h.prev_raw_z     = g_raw_mouse_z
            h.prev_keys      = g_raw_kbd_state.keys
            h.prev_mbuttons  = g_raw_mouse_buttons
            win.LeaveCriticalSection(&g_raw_sink_cs)
        } else if kind == .Mouse {
            pt: win.POINT
            if win.GetCursorPos(&pt) {
                h.prev_cursor = pt
                h.has_cursor = true
            }
        }
    }

    if kind == .Gamepad && len(path) > 0 {
        wpath := utf8_to_utf16_z(path, context.temp_allocator)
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
            switch model {
            case .DualShock4:
                bt_cal: [41]u8
                bt_cal[0] = DS4_REPORT_ID_BT_CALIB
                if win.HidD_GetFeature(file, &bt_cal[0], len(bt_cal)) {
                    h.transport = .Bluetooth
                    h.ds_state.transport = .Bluetooth
                    h.ds_state.usb_connected = false
                    _ = parse_ds4_calibration_bt(bt_cal[:], &h.ds_calib, true)
                    platform_debug_log("platform_open_device: DS4 HidD_GetFeature(0x05) detected Bluetooth")
                } else {
                    bt_err := win.GetLastError()
                    usb_cal: [37]u8
                    usb_cal[0] = DS4_REPORT_ID_USB_CALIB
                    if win.HidD_GetFeature(file, &usb_cal[0], len(usb_cal)) {
                        h.transport = .USB
                        h.ds_state.transport = .USB
                        h.ds_state.usb_connected = true
                        _ = parse_ds4_calibration_usb(usb_cal[:], &h.ds_calib)
                        platform_debug_log("platform_open_device: DS4 HidD_GetFeature(0x02) detected USB")
                    } else {
                        usb_err := win.GetLastError()
                        buf: [160]u8
                        pos := 0
                        buf_append_str(buf[:], &pos, "platform_open_device: DS4 HidD_GetFeature failed bt_err=")
                        buf_append_u32(buf[:], &pos, u32(bt_err))
                        buf_append_str(buf[:], &pos, " usb_err=")
                        buf_append_u32(buf[:], &pos, u32(usb_err))
                        platform_debug_log(string(buf[:pos]))
                    }
                }

            case .DualSense:
                // Feature report 0x05 (41 bytes) succeeds on DualSense Bluetooth and switches
                // it into full 0x31 input reports.
                bt_cal: [41]u8
                bt_cal[0] = 0x05
                if win.HidD_GetFeature(file, &bt_cal[0], len(bt_cal)) {
                    h.transport = .Bluetooth
                    h.ds_state.transport = .Bluetooth
                    h.ds_state.usb_connected = false
                    platform_debug_log("platform_open_device: DualSense HidD_GetFeature(0x05) detected Bluetooth")
                } else {
                    h.transport = .USB
                    h.ds_state.transport = .USB
                    h.ds_state.usb_connected = true
                    platform_debug_log("platform_open_device: DualSense detected USB")
                }

            case .GenericHID:
                pp: win.PHIDP_PREPARSED_DATA
                if win.HidD_GetPreparsedData(file, &pp) && pp != nil {
                    h.preparsed_data = pp
                    if win.HidP_GetCaps(pp, &h.hid_caps) == win.HIDP_STATUS_SUCCESS {
                        h.input_report_len = u32(h.hid_caps.InputReportByteLength)
                        if h.hid_caps.NumberInputValueCaps > 0 {
                            vc_len := h.hid_caps.NumberInputValueCaps
                            h.value_caps = make([]win.HIDP_VALUE_CAPS, vc_len)
                            if win.HidP_GetValueCaps(.Input, raw_data(h.value_caps), &vc_len, pp) == win.HIDP_STATUS_SUCCESS {
                                h.value_caps = h.value_caps[:vc_len]
                            } else {
                                delete(h.value_caps)
                                h.value_caps = nil
                            }
                        }
                        if h.hid_caps.NumberInputButtonCaps > 0 {
                            bc_len := h.hid_caps.NumberInputButtonCaps
                            h.button_caps = make([]win.HIDP_BUTTON_CAPS, bc_len)
                            if win.HidP_GetButtonCaps(.Input, raw_data(h.button_caps), &bc_len, pp) == win.HIDP_STATUS_SUCCESS {
                                h.button_caps = h.button_caps[:bc_len]
                            } else {
                                delete(h.button_caps)
                                h.button_caps = nil
                            }
                        }
                        na, nb, np := count_hid_caps(pp, &h.hid_caps)
                        h.num_axes    = u8(min(na, 8))
                        h.num_buttons = u8(min(nb, 128))
                        h.num_povs    = u8(min(np, 4))
                    }
                }

            case .XInputPassthrough, .Unknown:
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
    if h.value_caps != nil {
        delete(h.value_caps)
        h.value_caps = nil
    }
    if h.button_caps != nil {
        delete(h.button_caps)
        h.button_caps = nil
    }
    if h.preparsed_data != nil {
        _ = win.HidD_FreePreparsedData(h.preparsed_data)
        h.preparsed_data = nil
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

    if ensure_raw_input_sink() {
        win.EnterCriticalSection(&g_raw_sink_cs)
        state^ = g_raw_kbd_state
        raw_ring_drain(&g_raw_kbd_ring, &h.kbd_read_seq, events)
        win.LeaveCriticalSection(&g_raw_sink_cs)
        return
    }

    // Fallback: GetAsyncKeyState polling if Raw Input sink failed to start.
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

    if ensure_raw_input_sink() {
        win.EnterCriticalSection(&g_raw_sink_cs)
        state.dx = g_raw_mouse_x - h.prev_raw_x
        state.dy = g_raw_mouse_y - h.prev_raw_y
        state.dz = g_raw_mouse_z - h.prev_raw_z
        h.prev_raw_x = g_raw_mouse_x
        h.prev_raw_y = g_raw_mouse_y
        h.prev_raw_z = g_raw_mouse_z
        state.buttons = g_raw_mouse_buttons
        raw_ring_drain(&g_raw_mouse_ring, &h.mouse_read_seq, events)
        win.LeaveCriticalSection(&g_raw_sink_cs)
        return
    }

    // Fallback: GetCursorPos + GetAsyncKeyState polling.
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

// ----------------------------------------------------------------------------
// Additional Win32 platform helpers
// ----------------------------------------------------------------------------
platform_open_control_panel :: proc(hwnd: rawptr) -> bool {
    op   := [?]win.WCHAR{'o','p','e','n', 0}
    file := [?]win.WCHAR{'c','o','n','t','r','o','l','.','e','x','e', 0}
    arg  := [?]win.WCHAR{'j','o','y','.','c','p','l', 0}
    res := win.ShellExecuteW(
        win.HWND(hwnd),
        win.LPCWSTR(&op[0]),
        win.LPCWSTR(&file[0]),
        win.LPCWSTR(&arg[0]),
        nil,
        win.SW_SHOWNORMAL,
    )
    return uintptr(res) > 32
}

platform_get_key_name :: proc(dik: u8, buf: []u16) -> int {
    if len(buf) == 0 {
        return 0
    }
    if dik == 0xC5 {
        // Pause has an E1 prefix; GetKeyNameTextW expects scan code 0x45 without extended bit.
        lparam := win.LONG(0x45 << 16)
        return int(GetKeyNameTextW(lparam, cast(win.LPWSTR)raw_data(buf), win.c_int(len(buf))))
    }
    sc := u32(dik & 0x7F)
    extended := (dik & 0x80) != 0
    lparam := win.LONG((sc << 16) | (u32(1 << 24) if extended else 0))
    return int(GetKeyNameTextW(lparam, cast(win.LPWSTR)raw_data(buf), win.c_int(len(buf))))
}

platform_get_key_scancode :: proc(dik: u8) -> u32 {
    return u32(dik)
}

platform_register_com_server :: proc() -> i32 {
    E_FAIL :: i32(-2147467259) // 0x80004005

    hmod: win.HMODULE
    if !GetModuleHandleExW(
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
        cast(win.LPCWSTR)rawptr(platform_register_com_server),
        &hmod,
    ) {
        return E_FAIL
    }

    path_buf: [520]win.WCHAR
    path_len := win.GetModuleFileNameW(hmod, &path_buf[0], u32(len(path_buf)))
    if path_len == 0 || path_len >= u32(len(path_buf)) {
        return E_FAIL
    }

    clsid_key := utf8_to_utf16_z(
        "Software\\Classes\\CLSID\\{25E609E4-B259-11CF-BFC7-444553540000}",
        context.temp_allocator,
    )
    inproc_key := utf8_to_utf16_z(
        "Software\\Classes\\CLSID\\{25E609E4-B259-11CF-BFC7-444553540000}\\InprocServer32",
        context.temp_allocator,
    )
    desc_val   := utf8_to_utf16_z("DirectInput8 Object", context.temp_allocator)
    thread_key := utf8_to_utf16_z("ThreadingModel", context.temp_allocator)
    thread_val := utf8_to_utf16_z("Both", context.temp_allocator)

    hkey: win.HKEY
    if win.RegCreateKeyExW(
        win.HKEY_CURRENT_USER,
        win.LPCWSTR(raw_data(clsid_key)),
        0, nil, 0, win.KEY_WRITE, nil, &hkey, nil,
    ) != win.LSTATUS(win.ERROR_SUCCESS) {
        return E_FAIL
    }
    _ = win.RegSetValueExW(
        hkey, nil, 0, win.REG_SZ,
        cast(^win.BYTE)raw_data(desc_val),
        u32(len(desc_val) * size_of(win.WCHAR)),
    )
    _ = win.RegCloseKey(hkey)

    hsub: win.HKEY
    if win.RegCreateKeyExW(
        win.HKEY_CURRENT_USER,
        win.LPCWSTR(raw_data(inproc_key)),
        0, nil, 0, win.KEY_WRITE, nil, &hsub, nil,
    ) != win.LSTATUS(win.ERROR_SUCCESS) {
        return E_FAIL
    }
    _ = win.RegSetValueExW(
        hsub, nil, 0, win.REG_SZ,
        cast(^win.BYTE)&path_buf[0],
        u32((path_len + 1) * size_of(win.WCHAR)),
    )
    _ = win.RegSetValueExW(
        hsub, win.LPCWSTR(raw_data(thread_key)), 0, win.REG_SZ,
        cast(^win.BYTE)raw_data(thread_val),
        u32(len(thread_val) * size_of(win.WCHAR)),
    )
    _ = win.RegCloseKey(hsub)
    return 0
}

platform_unregister_com_server :: proc() -> i32 {
    E_FAIL :: i32(-2147467259)
    clsid_key := utf8_to_utf16_z(
        "Software\\Classes\\CLSID\\{25E609E4-B259-11CF-BFC7-444553540000}",
        context.temp_allocator,
    )
    st := RegDeleteTreeW(win.HKEY_CURRENT_USER, win.LPCWSTR(raw_data(clsid_key)))
    if st == win.LSTATUS(win.ERROR_SUCCESS) || st == win.LSTATUS(win.ERROR_FILE_NOT_FOUND) {
        return 0
    }
    return E_FAIL
}

@(private)
g_mouse_cursor_confined: bool = false

platform_set_cooperative_level :: proc(handle: Platform_Device_Handle, hwnd: rawptr, flags: u32) -> bool {
    if handle == nil {
        return false
    }
    h := cast(^Win_Device_Handle)handle
    h.coop_hwnd = win.HWND(hwnd)
    h.coop_flags = flags

    if h.kind == .Mouse {
        if (flags & DISCL_EXCLUSIVE_FLAG) != 0 && h.coop_hwnd != nil {
            rc: win.RECT
            if GetClientRect(h.coop_hwnd, &rc) != false {
                tl := win.POINT{rc.left, rc.top}
                br := win.POINT{rc.right, rc.bottom}
                if ClientToScreen(h.coop_hwnd, &tl) != false && ClientToScreen(h.coop_hwnd, &br) != false {
                    clip := win.RECT{tl.x, tl.y, br.x, br.y}
                    _ = ClipCursor(&clip)
                }
            }
            if !g_mouse_cursor_confined {
                _ = ShowCursor(false)
                g_mouse_cursor_confined = true
            }
        } else if g_mouse_cursor_confined {
            _ = ClipCursor(nil)
            _ = ShowCursor(true)
            g_mouse_cursor_confined = false
        }
    }

    if h.kind == .Keyboard || h.kind == .Mouse {
        if ensure_raw_input_sink() {
            win.EnterCriticalSection(&g_raw_sink_cs)
            if h.kind == .Keyboard {
                g_kbd_coop_flags = flags
            } else {
                g_mouse_coop_flags = flags
            }
            sink_hwnd := g_raw_sink_hwnd
            win.LeaveCriticalSection(&g_raw_sink_cs)
            if sink_hwnd != nil {
                _ = win.PostMessageW(sink_hwnd, WM_APP_UPDATE_COOP, 0, 0)
            }
        }
    }
    return true
}
