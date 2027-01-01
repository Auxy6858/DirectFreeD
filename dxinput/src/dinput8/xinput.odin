package dinput8

import "base:runtime"
import "core:strings"
import "core:sync"
import b "../backend"

// ============================================================================
// ABI-compatible XInput 1.3 / 1.4 / 9.1.0 implementation backed by the
// DualShock 4 (USB + Bluetooth) and DualSense HID engine.
//
// Drop the compiled DLL next to a game executable renamed as:
//   - xinput1_3.dll  (DirectX June 2010 — e.g. Sonic Adventure 2)
//   - xinput1_4.dll  (Windows 8/10/11)
//   - xinput9_1_0.dll (legacy compatibility)
//   - dinput8.dll    (DirectInput 8)
// ============================================================================

XUSER_MAX_COUNT :: 4

// Win32 error codes returned by XInput functions
ERROR_SUCCESS              :: DWORD(0)
ERROR_BAD_ARGUMENTS        :: DWORD(160)
ERROR_DEVICE_NOT_CONNECTED :: DWORD(1167)
ERROR_EMPTY                :: DWORD(4306)

// XInput button bitmasks (exact values from XInput.h)
XINPUT_GAMEPAD_DPAD_UP        :: WORD(0x0001)
XINPUT_GAMEPAD_DPAD_DOWN      :: WORD(0x0002)
XINPUT_GAMEPAD_DPAD_LEFT      :: WORD(0x0004)
XINPUT_GAMEPAD_DPAD_RIGHT     :: WORD(0x0008)
XINPUT_GAMEPAD_START          :: WORD(0x0010)
XINPUT_GAMEPAD_BACK           :: WORD(0x0020)
XINPUT_GAMEPAD_LEFT_THUMB     :: WORD(0x0040)
XINPUT_GAMEPAD_RIGHT_THUMB    :: WORD(0x0080)
XINPUT_GAMEPAD_LEFT_SHOULDER  :: WORD(0x0100)
XINPUT_GAMEPAD_RIGHT_SHOULDER :: WORD(0x0200)
XINPUT_GAMEPAD_GUIDE          :: WORD(0x0400) // Undocumented, returned by XInputGetStateEx (@100)
XINPUT_GAMEPAD_A              :: WORD(0x1000)
XINPUT_GAMEPAD_B              :: WORD(0x2000)
XINPUT_GAMEPAD_X              :: WORD(0x4000)
XINPUT_GAMEPAD_Y              :: WORD(0x8000)

// Device type & capabilities flags
XINPUT_DEVTYPE_GAMEPAD     :: BYTE(0x01)
XINPUT_DEVSUBTYPE_GAMEPAD  :: BYTE(0x01)
XINPUT_CAPS_FFB_SUPPORTED  :: WORD(0x0001)
XINPUT_CAPS_WIRELESS       :: WORD(0x0002)

// Battery type & level constants
BATTERY_TYPE_DISCONNECTED  :: BYTE(0x00)
BATTERY_TYPE_WIRED         :: BYTE(0x01)
BATTERY_TYPE_NIMH          :: BYTE(0x03)

BATTERY_LEVEL_EMPTY        :: BYTE(0x00)
BATTERY_LEVEL_LOW          :: BYTE(0x01)
BATTERY_LEVEL_MEDIUM       :: BYTE(0x02)
BATTERY_LEVEL_FULL         :: BYTE(0x03)

// ============================================================================
// Exact C-layout XInput structs
// ============================================================================

XINPUT_GAMEPAD :: struct {
    wButtons:      WORD,
    bLeftTrigger:  BYTE,
    bRightTrigger: BYTE,
    sThumbLX:      i16,
    sThumbLY:      i16,
    sThumbRX:      i16,
    sThumbRY:      i16,
}

XINPUT_STATE :: struct {
    dwPacketNumber: DWORD,
    Gamepad:        XINPUT_GAMEPAD,
}

XINPUT_VIBRATION :: struct {
    wLeftMotorSpeed:  WORD,
    wRightMotorSpeed: WORD,
}

XINPUT_CAPABILITIES :: struct {
    Type:      BYTE,
    SubType:   BYTE,
    Flags:     WORD,
    Gamepad:   XINPUT_GAMEPAD,
    Vibration: XINPUT_VIBRATION,
}

XINPUT_BATTERY_INFORMATION :: struct {
    BatteryType:  BYTE,
    BatteryLevel: BYTE,
}

XINPUT_KEYSTROKE :: struct {
    VirtualKey: WORD,
    Unicode:    WCHAR,
    Flags:      WORD,
    UserIndex:  BYTE,
    HidCode:    BYTE,
}

// ============================================================================
// DS4 / DualSense -> XInput translation helpers
// ============================================================================

// Scale 8-bit HID stick axis (0..255, 128 center) to signed 16-bit XInput axis (-32768..32767).
@(private)
ds_axis_u8_to_i16 :: proc "contextless" (raw: u8, invert: bool) -> i16 {
    // Center 128 -> ~0, 0 -> -32768, 255 -> +32767
    centered := i32(raw) - 128
    val := centered * 256
    if raw == 255 {
        val = 32767
    } else if raw == 0 {
        val = -32768
    }
    if invert {
        if val == -32768 {
            return 32767
        }
        val = -val
    }
    if val > 32767  { return 32767 }
    if val < -32768 { return -32768 }
    return i16(val)
}

ds_state_to_xinput_gamepad :: proc "contextless" (st: ^b.DualShock_State, include_guide: bool) -> XINPUT_GAMEPAD {
    gp: XINPUT_GAMEPAD
    if st == nil {
        return gp
    }

    buttons := WORD(0)

    // D-pad hat (0..7, 8=neutral) supporting all 4 diagonals
    switch st.dpad_hat & 0x0F {
    case 0: buttons |= XINPUT_GAMEPAD_DPAD_UP
    case 1: buttons |= XINPUT_GAMEPAD_DPAD_UP | XINPUT_GAMEPAD_DPAD_RIGHT
    case 2: buttons |= XINPUT_GAMEPAD_DPAD_RIGHT
    case 3: buttons |= XINPUT_GAMEPAD_DPAD_DOWN | XINPUT_GAMEPAD_DPAD_RIGHT
    case 4: buttons |= XINPUT_GAMEPAD_DPAD_DOWN
    case 5: buttons |= XINPUT_GAMEPAD_DPAD_DOWN | XINPUT_GAMEPAD_DPAD_LEFT
    case 6: buttons |= XINPUT_GAMEPAD_DPAD_LEFT
    case 7: buttons |= XINPUT_GAMEPAD_DPAD_UP | XINPUT_GAMEPAD_DPAD_LEFT
    }

    // Sony -> Xbox button mapping
    if (st.buttons[b.DS_BTN_CROSS]    & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_A }
    if (st.buttons[b.DS_BTN_CIRCLE]   & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_B }
    if (st.buttons[b.DS_BTN_SQUARE]   & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_X }
    if (st.buttons[b.DS_BTN_TRIANGLE] & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_Y }
    if (st.buttons[b.DS_BTN_L1]       & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_LEFT_SHOULDER }
    if (st.buttons[b.DS_BTN_R1]       & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_RIGHT_SHOULDER }
    if (st.buttons[b.DS_BTN_SHARE]    & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_BACK }
    if (st.buttons[b.DS_BTN_OPTIONS]  & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_START }
    if (st.buttons[b.DS_BTN_L3]       & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_LEFT_THUMB }
    if (st.buttons[b.DS_BTN_R3]       & 0x80) != 0 { buttons |= XINPUT_GAMEPAD_RIGHT_THUMB }
    if include_guide && (st.buttons[b.DS_BTN_PS] & 0x80) != 0 {
        buttons |= XINPUT_GAMEPAD_GUIDE
    }

    gp.wButtons      = buttons
    gp.bLeftTrigger  = st.l2_trigger
    gp.bRightTrigger = st.r2_trigger
    gp.sThumbLX      = ds_axis_u8_to_i16(st.left_x, false)
    gp.sThumbLY      = ds_axis_u8_to_i16(st.left_y, true)
    gp.sThumbRX      = ds_axis_u8_to_i16(st.right_x, false)
    gp.sThumbRY      = ds_axis_u8_to_i16(st.right_y, true)
    return gp
}

// ============================================================================
// XInput slot management (up to 4 simultaneous DualShock / DualSense pads)
// ============================================================================

@(private)
XInput_Slot :: struct {
    connected:       bool,
    synthetic:       bool,
    model:           b.Controller_Model,
    transport:       b.DS4_Transport,
    path:            string,
    plat_handle:     b.Platform_Device_Handle,
    state:           b.DualShock_State,
    packet_num:      DWORD,
    last_usb_out:    [32]u8,
    last_bt_out:     [78]u8,
    last_ds5_out:    [48]u8,
    out_len:         int,
}

@(private)
g_xinput_mutex: sync.Mutex
@(private)
g_xinput_slots: [XUSER_MAX_COUNT]XInput_Slot
@(private)
g_xinput_enabled: bool = true
@(private)
g_xinput_probe_counter: u32 = 0
@(private)
g_xinput_probed_once: bool = false
@(private)
g_logged_get_state: bool = false
@(private)
g_logged_get_caps: bool = false

@(private)
PROBE_INTERVAL :: u32(120)

@(private)
xinput_clear_slot_locked :: proc(slot: ^XInput_Slot) {
    if slot.plat_handle != nil {
        b.platform_close_device(slot.plat_handle)
        slot.plat_handle = nil
    }
    if len(slot.path) > 0 {
        delete(slot.path)
        slot.path = ""
    }
    slot.connected = false
    slot.synthetic = false
    slot.model     = .Unknown
    slot.transport = .USB
    slot.state     = {}
    slot.out_len   = 0
}

@(private)
xinput_refresh_devices_locked :: proc() {
    pads := b.enumerate_gamepads(context.temp_allocator)

    // 1. Remove any non-synthetic slots whose HID path disappeared or disconnected.
    for i in 0 ..< XUSER_MAX_COUNT {
        slot := &g_xinput_slots[i]
        if !slot.connected || slot.synthetic {
            continue
        }
        still_present := false
        for &p in pads {
            if p.path == slot.path {
                still_present = true
                break
            }
        }
        handle_ok := slot.plat_handle == nil || b.platform_is_device_connected(slot.plat_handle)
        if !still_present || !handle_ok {
            xinput_clear_slot_locked(slot)
        }
    }

    // 2. Assign newly discovered pads using stable enumeration-index mapping first,
    //    falling back to the first empty slot if the preferred slot is already taken.
    for &p, pad_idx in pads {
        already_mapped := false
        for i in 0 ..< XUSER_MAX_COUNT {
            if g_xinput_slots[i].connected && g_xinput_slots[i].path == p.path {
                already_mapped = true
                break
            }
        }
        if already_mapped {
            continue
        }

        target := -1
        if pad_idx < XUSER_MAX_COUNT && !g_xinput_slots[pad_idx].connected {
            target = pad_idx
        } else {
            for i in 0 ..< XUSER_MAX_COUNT {
                if !g_xinput_slots[i].connected {
                    target = i
                    break
                }
            }
        }
        if target < 0 {
            continue
        }

        handle := b.platform_open_device(.Gamepad, p.model, p.path)
        slot := &g_xinput_slots[target]
        slot.connected   = true
        slot.synthetic   = false
        slot.model       = p.model
        slot.transport   = p.transport
        slot.path        = strings.clone(p.path)
        slot.plat_handle = handle
        slot.state       = b.DualShock_State{
            model         = p.model,
            transport     = p.transport,
            usb_connected = p.transport == .USB,
            left_x        = 128,
            left_y        = 128,
            right_x       = 128,
            right_y       = 128,
            dpad_hat      = 8,
        }
        slot.packet_num += 1
    }
    g_xinput_probed_once = true
}

@(private)
xinput_maybe_probe_locked :: proc(slot_idx: DWORD) {
    if slot_idx < XUSER_MAX_COUNT {
        slot := &g_xinput_slots[slot_idx]
        if slot.connected && !slot.synthetic && slot.plat_handle != nil && !b.platform_is_device_connected(slot.plat_handle) {
            xinput_refresh_devices_locked()
            return
        }
    }
    g_xinput_probe_counter += 1
    if !g_xinput_probed_once || (g_xinput_probe_counter % PROBE_INTERVAL) == 0 {
        xinput_refresh_devices_locked()
    }
}

xinput_shutdown :: proc() {
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)
    for i in 0 ..< XUSER_MAX_COUNT {
        xinput_clear_slot_locked(&g_xinput_slots[i])
    }
    g_xinput_probed_once = false
    g_xinput_probe_counter = 0
    g_xinput_enabled = true
    g_logged_get_state = false
    g_logged_get_caps = false
}

// ============================================================================
// Internal shared state/rumble helpers
// ============================================================================

@(private)
xinput_get_state_impl :: proc(dwUserIndex: DWORD, pState: ^XINPUT_STATE, include_guide: bool) -> DWORD {
    if pState == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    xinput_maybe_probe_locked(dwUserIndex)
    if !g_logged_get_state {
        g_logged_get_state = true
        if g_xinput_slots[0].connected {
            b.platform_debug_log("XInputGetState first call: slot0 connected=true")
        } else {
            b.platform_debug_log("XInputGetState first call: slot0 connected=false")
        }
    }
    slot := &g_xinput_slots[dwUserIndex]
    if !slot.connected {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    if slot.plat_handle != nil {
        prev := slot.state
        b.platform_poll_gamepad(slot.plat_handle, &slot.state)
        slot.transport = slot.state.transport
        if slot.state != prev {
            slot.packet_num += 1
        }
    }

    pState.dwPacketNumber = slot.packet_num
    if !g_xinput_enabled {
        pState.Gamepad = {}
    } else {
        pState.Gamepad = ds_state_to_xinput_gamepad(&slot.state, include_guide)
    }
    return ERROR_SUCCESS
}

@(private)
xinput_write_rumble_locked :: proc(slot: ^XInput_Slot, weak_u8, strong_u8: u8) {
    switch slot.model {
    case .DualShock4:
        switch slot.state.transport {
        case .USB:
            slot.last_usb_out = b.build_ds4_usb_output_report(weak_u8, strong_u8, 0, 0, 0, 0, 0, b.DS4_OUTPUT_FLAG_RUMBLE)
            slot.out_len = len(slot.last_usb_out)
            if slot.plat_handle != nil {
                _ = b.platform_write_hid_output(slot.plat_handle, slot.last_usb_out[:])
            }
        case .Bluetooth:
            slot.last_bt_out = b.build_ds4_bt_output_report(weak_u8, strong_u8, 0, 0, 0, 0, 0, b.DS4_OUTPUT_FLAG_RUMBLE)
            slot.out_len = len(slot.last_bt_out)
            if slot.plat_handle != nil {
                _ = b.platform_write_hid_output(slot.plat_handle, slot.last_bt_out[:])
            }
        }
    case .DualSense:
        slot.last_ds5_out = b.build_dualsense_usb_output_report(weak_u8, strong_u8, 0, 0, 0)
        slot.out_len = len(slot.last_ds5_out)
        if slot.plat_handle != nil {
            _ = b.platform_write_hid_output(slot.plat_handle, slot.last_ds5_out[:])
        }
    case .Unknown:
    }
}

// ============================================================================
// Exported XInput 1.3 / 1.4 / 9.1.0 API
// ============================================================================

@(export)
XInputGetState :: proc "stdcall" (dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD {
    context = runtime.default_context()
    return xinput_get_state_impl(dwUserIndex, pState, false)
}

// Undocumented ordinal #100: same as XInputGetState, but includes XINPUT_GAMEPAD_GUIDE (PS button).
@(export)
XInputGetStateEx :: proc "stdcall" (dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD {
    context = runtime.default_context()
    return xinput_get_state_impl(dwUserIndex, pState, true)
}

@(export)
XInputSetState :: proc "stdcall" (dwUserIndex: DWORD, pVibration: ^XINPUT_VIBRATION) -> DWORD {
    context = runtime.default_context()
    if pVibration == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    xinput_maybe_probe_locked(dwUserIndex)
    slot := &g_xinput_slots[dwUserIndex]
    if !slot.connected {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    strong := u8(pVibration.wLeftMotorSpeed >> 8)  if g_xinput_enabled else u8(0)
    weak   := u8(pVibration.wRightMotorSpeed >> 8) if g_xinput_enabled else u8(0)
    xinput_write_rumble_locked(slot, weak, strong)
    return ERROR_SUCCESS
}

@(export)
XInputGetCapabilities :: proc "stdcall" (dwUserIndex: DWORD, dwFlags: DWORD, pCapabilities: ^XINPUT_CAPABILITIES) -> DWORD {
    context = runtime.default_context()
    if pCapabilities == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    xinput_maybe_probe_locked(dwUserIndex)
    if !g_logged_get_caps {
        g_logged_get_caps = true
        if g_xinput_slots[0].connected {
            b.platform_debug_log("XInputGetCapabilities first call: slot0 connected=true")
        } else {
            b.platform_debug_log("XInputGetCapabilities first call: slot0 connected=false")
        }
    }
    slot := &g_xinput_slots[dwUserIndex]
    if !slot.connected {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    if slot.plat_handle != nil {
        prev := slot.state
        b.platform_poll_gamepad(slot.plat_handle, &slot.state)
        slot.transport = slot.state.transport
        if slot.state != prev {
            slot.packet_num += 1
        }
    }

    flags := XINPUT_CAPS_FFB_SUPPORTED
    if slot.state.transport == .Bluetooth {
        flags |= XINPUT_CAPS_WIRELESS
    }

    pCapabilities^ = XINPUT_CAPABILITIES{
        Type    = XINPUT_DEVTYPE_GAMEPAD,
        SubType = XINPUT_DEVSUBTYPE_GAMEPAD,
        Flags   = flags,
        Gamepad = XINPUT_GAMEPAD{
            wButtons      = 0xF3FF,
            bLeftTrigger  = 0xFF,
            bRightTrigger = 0xFF,
            sThumbLX      = -64,
            sThumbLY      = -64,
            sThumbRX      = -64,
            sThumbRY      = -64,
        },
        Vibration = XINPUT_VIBRATION{
            wLeftMotorSpeed  = 0xFF,
            wRightMotorSpeed = 0xFF,
        },
    }
    return ERROR_SUCCESS
}

@(export)
XInputEnable :: proc "stdcall" (enable: BOOL) {
    context = runtime.default_context()
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    g_xinput_enabled = enable != 0
    if !g_xinput_enabled {
        for i in 0 ..< XUSER_MAX_COUNT {
            if g_xinput_slots[i].connected {
                xinput_write_rumble_locked(&g_xinput_slots[i], 0, 0)
            }
        }
    }
}

@(export)
XInputGetBatteryInformation :: proc "stdcall" (dwUserIndex: DWORD, devType: BYTE, pBatteryInformation: ^XINPUT_BATTERY_INFORMATION) -> DWORD {
    context = runtime.default_context()
    if pBatteryInformation == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    xinput_maybe_probe_locked(dwUserIndex)
    slot := &g_xinput_slots[dwUserIndex]
    if !slot.connected {
        pBatteryInformation^ = {BatteryType = BATTERY_TYPE_DISCONNECTED, BatteryLevel = BATTERY_LEVEL_EMPTY}
        return ERROR_DEVICE_NOT_CONNECTED
    }

    if slot.plat_handle != nil {
        prev := slot.state
        b.platform_poll_gamepad(slot.plat_handle, &slot.state)
        slot.transport = slot.state.transport
        if slot.state != prev {
            slot.packet_num += 1
        }
    }

    is_wired := slot.state.usb_connected || slot.transport == .USB
    btype := BATTERY_TYPE_WIRED if is_wired else BATTERY_TYPE_NIMH
    blevel := BATTERY_LEVEL_EMPTY
    switch slot.state.battery {
    case 0..=1: blevel = BATTERY_LEVEL_EMPTY
    case 2..=3: blevel = BATTERY_LEVEL_LOW
    case 4..=7: blevel = BATTERY_LEVEL_MEDIUM
    case:       blevel = BATTERY_LEVEL_FULL
    }
    pBatteryInformation^ = {BatteryType = btype, BatteryLevel = blevel}
    return ERROR_SUCCESS
}

@(export)
XInputGetKeystroke :: proc "stdcall" (dwUserIndex: DWORD, dwReserved: DWORD, pKeystroke: ^XINPUT_KEYSTROKE) -> DWORD {
    if pKeystroke == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return ERROR_EMPTY
}

@(export)
XInputGetDSoundAudioDeviceGuids :: proc "stdcall" (dwUserIndex: DWORD, pDSoundRenderGuid: ^GUID, pDSoundCaptureGuid: ^GUID) -> DWORD {
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    if pDSoundRenderGuid != nil  { pDSoundRenderGuid^  = {} }
    if pDSoundCaptureGuid != nil { pDSoundCaptureGuid^ = {} }
    return ERROR_SUCCESS
}

@(export)
XInputGetAudioDeviceIds :: proc "stdcall" (
    dwUserIndex:  DWORD,
    pRenderId:    [^]WCHAR,
    pRenderCount: ^UINT,
    pCaptureId:   [^]WCHAR,
    pCaptureCount: ^UINT,
) -> DWORD {
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    if pRenderCount != nil  { pRenderCount^  = 0 }
    if pCaptureCount != nil { pCaptureCount^ = 0 }
    return ERROR_SUCCESS
}

// ============================================================================
// Synthetic test helpers
// ============================================================================

xinput_inject_ds4_report :: proc(user_index: DWORD, report: []u8) -> bool {
    if user_index >= XUSER_MAX_COUNT {
        return false
    }
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    slot := &g_xinput_slots[user_index]
    parsed: b.DualShock_State
    if !b.parse_ds4_report(report, &parsed) {
        return false
    }
    slot.connected  = true
    slot.synthetic  = true
    slot.model      = .DualShock4
    slot.transport  = parsed.transport
    slot.state      = parsed
    slot.packet_num += 1
    return true
}

xinput_get_last_output_report :: proc(user_index: DWORD) -> []u8 {
    if user_index >= XUSER_MAX_COUNT {
        return nil
    }
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    slot := &g_xinput_slots[user_index]
    if slot.out_len == len(slot.last_usb_out) {
        return slot.last_usb_out[:]
    }
    if slot.out_len == len(slot.last_bt_out) {
        return slot.last_bt_out[:]
    }
    if slot.out_len == len(slot.last_ds5_out) {
        return slot.last_ds5_out[:]
    }
    return nil
}

xinput_force_refresh_for_tests :: proc() {
    context = runtime.default_context()
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)
    xinput_refresh_devices_locked()
}

xinput_reset_for_tests :: proc() {
    context = runtime.default_context()
    xinput_shutdown()
}
