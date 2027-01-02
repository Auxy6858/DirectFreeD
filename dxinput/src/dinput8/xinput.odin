package dinput8

import "base:runtime"
import "core:strings"
import "core:sync"
import "core:time"
import b "../backend"

// ============================================================================
// ABI-compatible XInput 1.3 / 1.4 / 9.1.0 implementation backed by the
// DualShock 4 (USB + Bluetooth), DualSense (USB + Bluetooth), and Generic HID
// engine, with lazy Windows system XInput passthrough for real Xbox devices.
//
// Drop the compiled DLL next to a game executable renamed as:
//   - xinput1_3.dll  (DirectX June 2010 — e.g. Sonic Adventure 2)
//   - xinput1_4.dll  (Windows 8/10/11)
//   - xinput9_1_0.dll (legacy compatibility)
//   - dinput8.dll    (DirectInput 8)
// ============================================================================

XUSER_MAX_COUNT :: 4
XUSER_INDEX_ANY :: DWORD(0xFF)

// Win32 error codes returned by XInput functions
ERROR_SUCCESS              :: DWORD(0)
ERROR_INSUFFICIENT_BUFFER  :: DWORD(122)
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

// XInput deadzone & trigger threshold constants (exact values from XInput.h)
XINPUT_GAMEPAD_LEFT_THUMB_DEADZONE  :: i16(7849)
XINPUT_GAMEPAD_RIGHT_THUMB_DEADZONE :: i16(8689)
XINPUT_GAMEPAD_TRIGGER_THRESHOLD    :: BYTE(30)

// Device type & capabilities flags
XINPUT_DEVTYPE_GAMEPAD     :: BYTE(0x01)
XINPUT_DEVSUBTYPE_GAMEPAD  :: BYTE(0x01)
XINPUT_CAPS_FFB_SUPPORTED  :: WORD(0x0001)
XINPUT_CAPS_WIRELESS       :: WORD(0x0002)

// Battery device type constants
BATTERY_DEVTYPE_GAMEPAD    :: BYTE(0x00)
BATTERY_DEVTYPE_HEADSET    :: BYTE(0x01)

// Battery type & level constants
BATTERY_TYPE_DISCONNECTED  :: BYTE(0x00)
BATTERY_TYPE_WIRED         :: BYTE(0x01)
BATTERY_TYPE_NIMH          :: BYTE(0x03)

BATTERY_LEVEL_EMPTY        :: BYTE(0x00)
BATTERY_LEVEL_LOW          :: BYTE(0x01)
BATTERY_LEVEL_MEDIUM       :: BYTE(0x02)
BATTERY_LEVEL_FULL         :: BYTE(0x03)

// XInput keystroke flags
XINPUT_KEYSTROKE_KEYDOWN   :: WORD(0x0001)
XINPUT_KEYSTROKE_KEYUP     :: WORD(0x0002)
XINPUT_KEYSTROKE_REPEAT    :: WORD(0x0004)

// XInput virtual key codes (exact values from XInput.h)
VK_PAD_A                :: WORD(0x5800)
VK_PAD_B                :: WORD(0x5801)
VK_PAD_X                :: WORD(0x5802)
VK_PAD_Y                :: WORD(0x5803)
VK_PAD_RSHOULDER        :: WORD(0x5804)
VK_PAD_LSHOULDER        :: WORD(0x5805)
VK_PAD_LTRIGGER         :: WORD(0x5806)
VK_PAD_RTRIGGER         :: WORD(0x5807)

VK_PAD_DPAD_UP          :: WORD(0x5810)
VK_PAD_DPAD_DOWN        :: WORD(0x5811)
VK_PAD_DPAD_LEFT        :: WORD(0x5812)
VK_PAD_DPAD_RIGHT       :: WORD(0x5813)
VK_PAD_START            :: WORD(0x5814)
VK_PAD_BACK             :: WORD(0x5815)
VK_PAD_LTHUMB_PRESS     :: WORD(0x5816)
VK_PAD_RTHUMB_PRESS     :: WORD(0x5817)

VK_PAD_LTHUMB_UP        :: WORD(0x5820)
VK_PAD_LTHUMB_DOWN      :: WORD(0x5821)
VK_PAD_LTHUMB_RIGHT     :: WORD(0x5822)
VK_PAD_LTHUMB_LEFT      :: WORD(0x5823)
VK_PAD_LTHUMB_UPLEFT    :: WORD(0x5824)
VK_PAD_LTHUMB_UPRIGHT   :: WORD(0x5825)
VK_PAD_LTHUMB_DOWNRIGHT :: WORD(0x5826)
VK_PAD_LTHUMB_DOWNLEFT  :: WORD(0x5827)

VK_PAD_RTHUMB_UP        :: WORD(0x5830)
VK_PAD_RTHUMB_DOWN      :: WORD(0x5831)
VK_PAD_RTHUMB_RIGHT     :: WORD(0x5832)
VK_PAD_RTHUMB_LEFT      :: WORD(0x5833)
VK_PAD_RTHUMB_UPLEFT    :: WORD(0x5834)
VK_PAD_RTHUMB_UPRIGHT   :: WORD(0x5835)
VK_PAD_RTHUMB_DOWNRIGHT :: WORD(0x5836)
VK_PAD_RTHUMB_DOWNLEFT  :: WORD(0x5837)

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

XINPUT_CAPABILITIES_EX :: struct {
    Capabilities: XINPUT_CAPABILITIES,
    VendorId:     WORD,
    ProductId:    WORD,
    RevisionId:   WORD,
    A4:           DWORD,
}

XINPUT_BUSINFO :: struct {
    VendorId:  WORD,
    ProductId: WORD,
    BusType:   BYTE,
    Flags:     BYTE,
    Reserved:  WORD,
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
// Deterministic headset audio GUIDs & device ID strings
// ============================================================================

@(private)
XINPUT_HEADSET_RENDER_GUID := GUID{0x44493858, 0x4155, 0x4449, {0x4F, 0x00, 0x52, 0x45, 0x4E, 0x44, 0x45, 0x52}}
@(private)
XINPUT_HEADSET_CAPTURE_GUID := GUID{0x44493858, 0x4155, 0x4449, {0x4F, 0x00, 0x43, 0x41, 0x50, 0x54, 0x55, 0x52}}

@(private)
XINPUT_HEADSET_RENDER_ID :: "DXINPUT_HEADSET_RENDER"
@(private)
XINPUT_HEADSET_CAPTURE_ID :: "DXINPUT_HEADSET_CAPTURE"

// ============================================================================
// DS4 / DualSense / GenericHID -> XInput translation helpers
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

// Scale normalized 16-bit generic HID axis (0..65535, 32768 center) to signed 16-bit XInput axis.
@(private)
ds_axis_u16_to_i16 :: proc "contextless" (raw: i32, invert: bool) -> i16 {
    clamped := raw
    if clamped < 0     { clamped = 0 }
    if clamped > 65535 { clamped = 65535 }
    val := clamped - 32768
    if invert {
        if val == -32768 {
            return 32767
        }
        val = -val
    }
    return i16(val)
}

// Scale normalized 16-bit generic HID axis (0..65535) to 8-bit trigger value (0..255).
@(private)
ds_axis_u16_to_u8 :: proc "contextless" (raw: i32) -> u8 {
    if raw <= 0     { return 0 }
    if raw >= 65535 { return 255 }
    return u8(raw >> 8)
}

@(private)
ds_btn_pressed :: proc "contextless" (st: ^b.DualShock_State, idx: int, use_extra: bool) -> bool {
    if use_extra {
        return ((st.buttons[idx] | st.extra_buttons[idx]) & 0x80) != 0
    }
    return (st.buttons[idx] & 0x80) != 0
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

    use_extra := st.model == .GenericHID

    // Sony / normalized DirectInput -> Xbox button mapping
    if ds_btn_pressed(st, b.DS_BTN_CROSS,    use_extra) { buttons |= XINPUT_GAMEPAD_A }
    if ds_btn_pressed(st, b.DS_BTN_CIRCLE,   use_extra) { buttons |= XINPUT_GAMEPAD_B }
    if ds_btn_pressed(st, b.DS_BTN_SQUARE,   use_extra) { buttons |= XINPUT_GAMEPAD_X }
    if ds_btn_pressed(st, b.DS_BTN_TRIANGLE, use_extra) { buttons |= XINPUT_GAMEPAD_Y }
    if ds_btn_pressed(st, b.DS_BTN_L1,       use_extra) { buttons |= XINPUT_GAMEPAD_LEFT_SHOULDER }
    if ds_btn_pressed(st, b.DS_BTN_R1,       use_extra) { buttons |= XINPUT_GAMEPAD_RIGHT_SHOULDER }
    if ds_btn_pressed(st, b.DS_BTN_SHARE,    use_extra) { buttons |= XINPUT_GAMEPAD_BACK }
    if ds_btn_pressed(st, b.DS_BTN_OPTIONS,  use_extra) { buttons |= XINPUT_GAMEPAD_START }
    if ds_btn_pressed(st, b.DS_BTN_L3,       use_extra) { buttons |= XINPUT_GAMEPAD_LEFT_THUMB }
    if ds_btn_pressed(st, b.DS_BTN_R3,       use_extra) { buttons |= XINPUT_GAMEPAD_RIGHT_THUMB }
    if include_guide && ds_btn_pressed(st, b.DS_BTN_PS, use_extra) {
        buttons |= XINPUT_GAMEPAD_GUIDE
    }

    gp.wButtons = buttons

    if st.model == .GenericHID && st.has_generic_layout {
        // Repo DirectInput axis convention (matches impl.odin):
        //   0=X (LX), 1=Y (LY), 2=Z (RX), 3=Rx (LT), 4=Ry (RT), 5=Rz (RY)
        gp.sThumbLX      = ds_axis_u16_to_i16(st.generic_axes[0], false) if st.generic_axis_present[0] else ds_axis_u8_to_i16(st.left_x, false)
        gp.sThumbLY      = ds_axis_u16_to_i16(st.generic_axes[1], true)  if st.generic_axis_present[1] else ds_axis_u8_to_i16(st.left_y, true)
        gp.sThumbRX      = ds_axis_u16_to_i16(st.generic_axes[2], false) if st.generic_axis_present[2] else ds_axis_u8_to_i16(st.right_x, false)
        gp.bLeftTrigger  = ds_axis_u16_to_u8(st.generic_axes[3])         if st.generic_axis_present[3] else st.l2_trigger
        gp.bRightTrigger = ds_axis_u16_to_u8(st.generic_axes[4])         if st.generic_axis_present[4] else st.r2_trigger
        gp.sThumbRY      = ds_axis_u16_to_i16(st.generic_axes[5], true)  if st.generic_axis_present[5] else ds_axis_u8_to_i16(st.right_y, true)
    } else {
        gp.bLeftTrigger  = st.l2_trigger
        gp.bRightTrigger = st.r2_trigger
        gp.sThumbLX      = ds_axis_u8_to_i16(st.left_x, false)
        gp.sThumbLY      = ds_axis_u8_to_i16(st.left_y, true)
        gp.sThumbRX      = ds_axis_u8_to_i16(st.right_x, false)
        gp.sThumbRY      = ds_axis_u8_to_i16(st.right_y, true)
    }
    return gp
}

// Local DualSense Bluetooth 0x31 output report builder (78 bytes, CRC-32 seed 0xA2).
@(private)
build_ds5_bt_output_report_local :: proc "contextless" (
    rumble_weak:   u8,
    rumble_strong: u8,
    led_r:         u8,
    led_g:         u8,
    led_b:         u8,
) -> [78]u8 {
    out: [78]u8
    out[0]  = 0x31 // BT Output Report ID
    out[1]  = 0x00 // Sequence nibble
    out[2]  = 0x10 // DS5 BT tag
    out[3]  = 0x03 // valid_flag0: compatible vibration + haptics select
    out[4]  = 0x04 // valid_flag1: enable LED color
    out[5]  = rumble_weak
    out[6]  = rumble_strong
    out[47] = led_r
    out[48] = led_g
    out[49] = led_b

    crc := b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, out[:74])
    out[74] = u8(crc & 0xFF)
    out[75] = u8((crc >> 8) & 0xFF)
    out[76] = u8((crc >> 16) & 0xFF)
    out[77] = u8((crc >> 24) & 0xFF)
    return out
}

// Parse a DualSense USB (0x01) or Bluetooth (0x31) input report locally.
@(private)
xinput_parse_ds5_report_local :: proc "contextless" (report: []u8, out: ^b.DualShock_State) -> bool {
    if len(report) == 0 || out == nil {
        return false
    }
    if report[0] == 0x01 {
        return b.parse_dualsense_usb_report(report, out)
    }
    if report[0] == 0x31 && len(report) >= 12 {
        out^ = {}
        out.model      = .DualSense
        out.transport  = .Bluetooth
        out.left_x     = report[2]
        out.left_y     = report[3]
        out.right_x    = report[4]
        out.right_y    = report[5]
        out.l2_trigger = report[6]
        out.r2_trigger = report[7]

        b9  := report[9]
        b10 := report[10]
        b11 := report[11]

        out.dpad_hat = b9 & 0x0F
        out.buttons[b.DS_BTN_SQUARE]   = 0x80 if (b9 & 0x10) != 0 else 0x00
        out.buttons[b.DS_BTN_CROSS]    = 0x80 if (b9 & 0x20) != 0 else 0x00
        out.buttons[b.DS_BTN_CIRCLE]   = 0x80 if (b9 & 0x40) != 0 else 0x00
        out.buttons[b.DS_BTN_TRIANGLE] = 0x80 if (b9 & 0x80) != 0 else 0x00

        out.buttons[b.DS_BTN_L1]      = 0x80 if (b10 & 0x01) != 0 else 0x00
        out.buttons[b.DS_BTN_R1]      = 0x80 if (b10 & 0x02) != 0 else 0x00
        out.buttons[b.DS_BTN_L2]      = 0x80 if (b10 & 0x04) != 0 else 0x00
        out.buttons[b.DS_BTN_R2]      = 0x80 if (b10 & 0x08) != 0 else 0x00
        out.buttons[b.DS_BTN_SHARE]   = 0x80 if (b10 & 0x10) != 0 else 0x00
        out.buttons[b.DS_BTN_OPTIONS] = 0x80 if (b10 & 0x20) != 0 else 0x00
        out.buttons[b.DS_BTN_L3]      = 0x80 if (b10 & 0x40) != 0 else 0x00
        out.buttons[b.DS_BTN_R3]      = 0x80 if (b10 & 0x80) != 0 else 0x00

        out.buttons[b.DS_BTN_PS]       = 0x80 if (b11 & 0x01) != 0 else 0x00
        out.buttons[b.DS_BTN_TOUCHPAD] = 0x80 if (b11 & 0x02) != 0 else 0x00
        return true
    }
    return false
}

// ============================================================================
// Keystroke generation helpers (32 tracked virtual keys per slot)
// ============================================================================

@(private)
KEYSTROKE_QUEUE_CAP :: 64
@(private)
KEYSTROKE_VK_COUNT  :: 32
@(private)
KEYSTROKE_REPEAT_DELAY :: 400 * time.Millisecond
@(private)
KEYSTROKE_REPEAT_RATE  :: 100 * time.Millisecond

@(private)
g_keystroke_vks := [KEYSTROKE_VK_COUNT]WORD{
    // 0..13: 14 standard XInput buttons
    VK_PAD_A,
    VK_PAD_B,
    VK_PAD_X,
    VK_PAD_Y,
    VK_PAD_RSHOULDER,
    VK_PAD_LSHOULDER,
    VK_PAD_DPAD_UP,
    VK_PAD_DPAD_DOWN,
    VK_PAD_DPAD_LEFT,
    VK_PAD_DPAD_RIGHT,
    VK_PAD_START,
    VK_PAD_BACK,
    VK_PAD_LTHUMB_PRESS,
    VK_PAD_RTHUMB_PRESS,
    // 14..15: triggers
    VK_PAD_LTRIGGER,
    VK_PAD_RTRIGGER,
    // 16..23: left thumb 8-way directions
    VK_PAD_LTHUMB_UP,
    VK_PAD_LTHUMB_DOWN,
    VK_PAD_LTHUMB_RIGHT,
    VK_PAD_LTHUMB_LEFT,
    VK_PAD_LTHUMB_UPLEFT,
    VK_PAD_LTHUMB_UPRIGHT,
    VK_PAD_LTHUMB_DOWNRIGHT,
    VK_PAD_LTHUMB_DOWNLEFT,
    // 24..31: right thumb 8-way directions
    VK_PAD_RTHUMB_UP,
    VK_PAD_RTHUMB_DOWN,
    VK_PAD_RTHUMB_RIGHT,
    VK_PAD_RTHUMB_LEFT,
    VK_PAD_RTHUMB_UPLEFT,
    VK_PAD_RTHUMB_UPRIGHT,
    VK_PAD_RTHUMB_DOWNRIGHT,
    VK_PAD_RTHUMB_DOWNLEFT,
}

@(private)
xinput_thumb_dir_offset :: proc "contextless" (x, y, deadzone: i16) -> int {
    up    := y > deadzone
    down  := y < -deadzone
    right := x > deadzone
    left  := x < -deadzone
    if up && left    { return 4 } // UPLEFT
    if up && right   { return 5 } // UPRIGHT
    if down && right { return 6 } // DOWNRIGHT
    if down && left  { return 7 } // DOWNLEFT
    if up            { return 0 } // UP
    if down          { return 1 } // DOWN
    if right         { return 2 } // RIGHT
    if left          { return 3 } // LEFT
    return -1
}

@(private)
xinput_gamepad_to_vk_mask :: proc "contextless" (gp: XINPUT_GAMEPAD) -> u32 {
    mask := u32(0)
    b := gp.wButtons
    if (b & XINPUT_GAMEPAD_A)              != 0 { mask |= u32(1) << 0 }
    if (b & XINPUT_GAMEPAD_B)              != 0 { mask |= u32(1) << 1 }
    if (b & XINPUT_GAMEPAD_X)              != 0 { mask |= u32(1) << 2 }
    if (b & XINPUT_GAMEPAD_Y)              != 0 { mask |= u32(1) << 3 }
    if (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0 { mask |= u32(1) << 4 }
    if (b & XINPUT_GAMEPAD_LEFT_SHOULDER)  != 0 { mask |= u32(1) << 5 }
    if (b & XINPUT_GAMEPAD_DPAD_UP)        != 0 { mask |= u32(1) << 6 }
    if (b & XINPUT_GAMEPAD_DPAD_DOWN)      != 0 { mask |= u32(1) << 7 }
    if (b & XINPUT_GAMEPAD_DPAD_LEFT)      != 0 { mask |= u32(1) << 8 }
    if (b & XINPUT_GAMEPAD_DPAD_RIGHT)     != 0 { mask |= u32(1) << 9 }
    if (b & XINPUT_GAMEPAD_START)          != 0 { mask |= u32(1) << 10 }
    if (b & XINPUT_GAMEPAD_BACK)           != 0 { mask |= u32(1) << 11 }
    if (b & XINPUT_GAMEPAD_LEFT_THUMB)     != 0 { mask |= u32(1) << 12 }
    if (b & XINPUT_GAMEPAD_RIGHT_THUMB)    != 0 { mask |= u32(1) << 13 }

    if gp.bLeftTrigger  > XINPUT_GAMEPAD_TRIGGER_THRESHOLD { mask |= u32(1) << 14 }
    if gp.bRightTrigger > XINPUT_GAMEPAD_TRIGGER_THRESHOLD { mask |= u32(1) << 15 }

    l_dir := xinput_thumb_dir_offset(gp.sThumbLX, gp.sThumbLY, XINPUT_GAMEPAD_LEFT_THUMB_DEADZONE)
    if l_dir >= 0 {
        mask |= u32(1) << u32(16 + l_dir)
    }
    r_dir := xinput_thumb_dir_offset(gp.sThumbRX, gp.sThumbRY, XINPUT_GAMEPAD_RIGHT_THUMB_DEADZONE)
    if r_dir >= 0 {
        mask |= u32(1) << u32(24 + r_dir)
    }
    return mask
}

// ============================================================================
// XInput slot management (up to 4 simultaneous DualShock / DualSense / HID pads)
// ============================================================================

@(private)
XInput_Slot :: struct {
    connected:           bool,
    synthetic:           bool,
    model:               b.Controller_Model,
    transport:           b.DS4_Transport,
    vid:                 u16,
    pid:                 u16,
    revision_id:         u16,
    path:                string,
    plat_handle:         b.Platform_Device_Handle,
    state:               b.DualShock_State,
    packet_num:          DWORD,
    prev_gamepad:        XINPUT_GAMEPAD,
    has_prev_gamepad:    bool,
    prev_guide_down:     bool,
    guide_pressed:       bool,
    guide_wait_canceled: bool,
    ks_queue:            [KEYSTROKE_QUEUE_CAP]XINPUT_KEYSTROKE,
    ks_head:             int,
    ks_count:            int,
    ks_held_bits:        u32,
    ks_repeat_next:      [KEYSTROKE_VK_COUNT]time.Tick,
    last_usb_out:        [32]u8,
    last_bt_out:         [78]u8,
    last_ds5_out:        [48]u8,
    out_len:             int,
}

@(private)
g_xinput_mutex: sync.Mutex
@(private)
g_guide_cond: sync.Cond
@(private)
g_guide_any_canceled: bool = false
@(private)
g_guide_shutdown_gen: u64 = 0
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
xinput_enqueue_keystroke_locked :: proc "contextless" (slot: ^XInput_Slot, ks: XINPUT_KEYSTROKE) {
    if slot.ks_count == KEYSTROKE_QUEUE_CAP {
        slot.ks_head = (slot.ks_head + 1) % KEYSTROKE_QUEUE_CAP
        slot.ks_count -= 1
    }
    tail := (slot.ks_head + slot.ks_count) % KEYSTROKE_QUEUE_CAP
    slot.ks_queue[tail] = ks
    slot.ks_count += 1
}

@(private)
xinput_dequeue_keystroke_locked :: proc "contextless" (slot: ^XInput_Slot) -> (ks: XINPUT_KEYSTROKE, ok: bool) {
    if slot.ks_count <= 0 {
        return {}, false
    }
    ks = slot.ks_queue[slot.ks_head]
    slot.ks_head = (slot.ks_head + 1) % KEYSTROKE_QUEUE_CAP
    slot.ks_count -= 1
    return ks, true
}

@(private)
xinput_process_state_transitions_locked :: proc(slot: ^XInput_Slot, user_index: DWORD, now: time.Tick) {
    // 1. Detect Guide / PS button rising edge and wake any waiting threads.
    cur_guide := ds_btn_pressed(&slot.state, b.DS_BTN_PS, slot.state.model == .GenericHID)
    if cur_guide && !slot.prev_guide_down {
        slot.guide_pressed = true
        sync.cond_broadcast(&g_guide_cond)
    }
    slot.prev_guide_down = cur_guide

    // 2. Update keystroke FIFO queue (KEYDOWN / KEYUP / REPEAT).
    gp: XINPUT_GAMEPAD
    if g_xinput_enabled {
        gp = ds_state_to_xinput_gamepad(&slot.state, false)
    }
    new_mask := xinput_gamepad_to_vk_mask(gp)
    old_mask := slot.ks_held_bits

    // Emit releases first, then presses, then repeats.
    released := old_mask & ~new_mask
    pressed  := new_mask & ~old_mask
    held     := new_mask & old_mask

    for i in 0 ..< KEYSTROKE_VK_COUNT {
        bit := u32(1) << u32(i)
        if (released & bit) != 0 {
            xinput_enqueue_keystroke_locked(slot, XINPUT_KEYSTROKE{
                VirtualKey = g_keystroke_vks[i],
                Unicode    = 0,
                Flags      = XINPUT_KEYSTROKE_KEYUP,
                UserIndex  = BYTE(user_index),
                HidCode    = 0,
            })
        }
    }
    for i in 0 ..< KEYSTROKE_VK_COUNT {
        bit := u32(1) << u32(i)
        if (pressed & bit) != 0 {
            xinput_enqueue_keystroke_locked(slot, XINPUT_KEYSTROKE{
                VirtualKey = g_keystroke_vks[i],
                Unicode    = 0,
                Flags      = XINPUT_KEYSTROKE_KEYDOWN,
                UserIndex  = BYTE(user_index),
                HidCode    = 0,
            })
            slot.ks_repeat_next[i] = time.tick_add(now, KEYSTROKE_REPEAT_DELAY)
        }
    }
    for i in 0 ..< KEYSTROKE_VK_COUNT {
        bit := u32(1) << u32(i)
        if (held & bit) != 0 && time.tick_diff(slot.ks_repeat_next[i], now) >= 0 {
            xinput_enqueue_keystroke_locked(slot, XINPUT_KEYSTROKE{
                VirtualKey = g_keystroke_vks[i],
                Unicode    = 0,
                Flags      = XINPUT_KEYSTROKE_KEYDOWN | XINPUT_KEYSTROKE_REPEAT,
                UserIndex  = BYTE(user_index),
                HidCode    = 0,
            })
            slot.ks_repeat_next[i] = time.tick_add(now, KEYSTROKE_REPEAT_RATE)
        }
    }

    slot.ks_held_bits     = new_mask
    slot.prev_gamepad     = gp
    slot.has_prev_gamepad = true
}

@(private)
xinput_default_vid_pid :: proc "contextless" (model: b.Controller_Model) -> (vid, pid: u16) {
    switch model {
    case .DualShock4:
        return b.SONY_VENDOR_ID, b.DS4_PID_V2
    case .DualSense:
        return b.SONY_VENDOR_ID, b.DUALSENSE_PID
    case .GenericHID, .XInputPassthrough, .Unknown:
        return 0x045E, 0x028E
    }
    return 0x045E, 0x028E
}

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
    slot.connected           = false
    slot.synthetic           = false
    slot.model               = .Unknown
    slot.transport           = .USB
    slot.vid                 = 0
    slot.pid                 = 0
    slot.revision_id         = 0
    slot.state               = {}
    slot.prev_gamepad        = {}
    slot.has_prev_gamepad    = false
    slot.prev_guide_down     = false
    slot.guide_pressed       = false
    slot.guide_wait_canceled = false
    slot.ks_head             = 0
    slot.ks_count            = 0
    slot.ks_held_bits        = 0
    slot.ks_repeat_next      = {}
    slot.out_len             = 0
}

@(private)
g_xinput_test_sys_slot_mask: u8 = 0

// Test hook: simulate real System32 XInput controllers occupying specific slots (bitmask 0..3).
xinput_set_test_sys_slot_mask :: proc(mask: u8) {
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)
    g_xinput_test_sys_slot_mask = mask
}

@(private)
xinput_sys_slot_occupied :: proc(slot_idx: DWORD) -> bool {
    if slot_idx >= XUSER_MAX_COUNT {
        return false
    }
    if g_xinput_test_sys_slot_mask != 0 {
        return (g_xinput_test_sys_slot_mask & (u8(1) << u8(slot_idx))) != 0
    }
    if b.has_test_gamepad_enumerator() {
        return false
    }
    tmp: XINPUT_STATE
    return xinput_sys_get_state(slot_idx, &tmp) == ERROR_SUCCESS
}

@(private)
xinput_refresh_devices_locked :: proc() {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    pads := b.enumerate_gamepads(context.temp_allocator)

    // 0. Detect which user slots (0..3) are occupied by real System32 XInput
    //    controllers (e.g. native Xbox 360 / Xbox One / Series pads).
    //    Those slots are reserved for System32 passthrough so DS4/DualSense
    //    controllers never shadow a real Xbox controller.
    sys_occupied: [XUSER_MAX_COUNT]bool
    for i in 0 ..< XUSER_MAX_COUNT {
        sys_occupied[i] = xinput_sys_slot_occupied(DWORD(i))
    }

    // 1. Remove any non-synthetic slots whose HID path disappeared, disconnected,
    //    or was claimed by a newly connected real System32 XInput controller.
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
        if !still_present || !handle_ok || sys_occupied[i] {
            xinput_clear_slot_locked(slot)
        }
    }

    // 2. Assign newly discovered pads only to slots NOT occupied by real
    //    System32 XInput controllers. Prefer stable enumeration-index mapping
    //    when free, otherwise pick the first free non-Xbox slot.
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
        if pad_idx < XUSER_MAX_COUNT && !g_xinput_slots[pad_idx].connected && !sys_occupied[pad_idx] {
            target = pad_idx
        } else {
            for i in 0 ..< XUSER_MAX_COUNT {
                if !g_xinput_slots[i].connected && !sys_occupied[i] {
                    target = i
                    break
                }
            }
        }
        if target < 0 {
            continue
        }

        vid := p.vid
        pid := p.pid
        if vid == 0 && pid == 0 {
            vid, pid = xinput_default_vid_pid(p.model)
        }

        handle := b.platform_open_device(.Gamepad, p.model, p.path)
        slot := &g_xinput_slots[target]
        slot.connected   = true
        slot.synthetic   = false
        slot.model       = p.model
        slot.transport   = p.transport
        slot.vid         = vid
        slot.pid         = pid
        slot.revision_id = 0x0100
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

@(private)
xinput_poll_slot_locked :: proc(slot: ^XInput_Slot, user_index: DWORD) {
    if slot.plat_handle != nil {
        prev := slot.state
        b.platform_poll_gamepad(slot.plat_handle, &slot.state)
        slot.transport = slot.state.transport
        if slot.state != prev {
            slot.packet_num += 1
        }
    }
    xinput_process_state_transitions_locked(slot, user_index, time.tick_now())
}

xinput_shutdown :: proc() {
    context = runtime.default_context()
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)
    for i in 0 ..< XUSER_MAX_COUNT {
        xinput_clear_slot_locked(&g_xinput_slots[i])
    }
    g_guide_any_canceled = false
    g_guide_shutdown_gen += 1
    sync.cond_broadcast(&g_guide_cond)
    g_xinput_probed_once        = false
    g_xinput_probe_counter      = 0
    g_xinput_enabled            = true
    g_xinput_test_sys_slot_mask = 0
    g_logged_get_state          = false
    g_logged_get_caps           = false
}

// ============================================================================
// Internal shared state / capabilities / rumble / audio helpers
// ============================================================================

@(private)
xinput_get_state_impl :: proc(dwUserIndex: DWORD, pState: ^XINPUT_STATE, include_guide: bool) -> DWORD {
    if pState == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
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
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)
            pState.dwPacketNumber = slot.packet_num
            if !g_xinput_enabled {
                pState.Gamepad = {}
            } else {
                pState.Gamepad = ds_state_to_xinput_gamepad(&slot.state, include_guide)
            }
        }
    }

    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        if include_guide {
            return xinput_sys_get_state_ex(dwUserIndex, pState)
        }
        return xinput_sys_get_state(dwUserIndex, pState)
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

@(private)
xinput_fill_capabilities_locked :: proc(slot: ^XInput_Slot) -> XINPUT_CAPABILITIES {
    flags := XINPUT_CAPS_FFB_SUPPORTED
    if slot.state.transport == .Bluetooth {
        flags |= XINPUT_CAPS_WIRELESS
    }

    return XINPUT_CAPABILITIES{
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
        switch slot.state.transport {
        case .USB:
            slot.last_ds5_out = b.build_dualsense_usb_output_report(weak_u8, strong_u8, 0, 0, 0)
            slot.out_len = len(slot.last_ds5_out)
            if slot.plat_handle != nil {
                _ = b.platform_write_hid_output(slot.plat_handle, slot.last_ds5_out[:])
            }
        case .Bluetooth:
            slot.last_bt_out = build_ds5_bt_output_report_local(weak_u8, strong_u8, 0, 0, 0)
            slot.out_len = len(slot.last_bt_out)
            if slot.plat_handle != nil {
                _ = b.platform_write_hid_output(slot.plat_handle, slot.last_bt_out[:])
            }
        }
    case .GenericHID, .XInputPassthrough, .Unknown:
    }
}

@(private)
xinput_write_utf16_ascii :: proc "contextless" (dst: [^]WCHAR, count_ptr: ^UINT, present: bool, id: string) -> bool {
    if count_ptr == nil {
        return true
    }
    if !present {
        count_ptr^ = 0
        return true
    }
    needed := UINT(len(id) + 1)
    if dst == nil {
        count_ptr^ = needed
        return true
    }
    if count_ptr^ < needed {
        count_ptr^ = needed
        return false
    }
    for i in 0 ..< len(id) {
        dst[i] = WCHAR(id[i])
    }
    dst[len(id)] = 0
    count_ptr^ = needed
    return true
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

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            strong := u8(pVibration.wLeftMotorSpeed >> 8)  if g_xinput_enabled else u8(0)
            weak   := u8(pVibration.wRightMotorSpeed >> 8) if g_xinput_enabled else u8(0)
            xinput_write_rumble_locked(slot, weak, strong)
        }
    }

    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_set_state(dwUserIndex, pVibration)
    }
    return ERROR_DEVICE_NOT_CONNECTED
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

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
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
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)
            pCapabilities^ = xinput_fill_capabilities_locked(slot)
        }
    }

    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_get_capabilities(dwUserIndex, dwFlags, pCapabilities)
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

// Undocumented ordinal #108: extended capabilities with VID/PID/RevisionId.
@(export)
XInputGetCapabilitiesEx :: proc "stdcall" (
    a1:            DWORD,
    dwUserIndex:   DWORD,
    dwFlags:       DWORD,
    pCapabilities: ^XINPUT_CAPABILITIES_EX,
) -> DWORD {
    context = runtime.default_context()
    if pCapabilities == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)
            pCapabilities^ = XINPUT_CAPABILITIES_EX{
                Capabilities = xinput_fill_capabilities_locked(slot),
                VendorId     = slot.vid,
                ProductId    = slot.pid,
                RevisionId   = slot.revision_id,
                A4           = 0,
            }
        }
    }

    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        ex_res := xinput_sys_get_capabilities_ex(a1, dwUserIndex, dwFlags, pCapabilities)
        if ex_res == ERROR_SUCCESS {
            return ERROR_SUCCESS
        }
        caps: XINPUT_CAPABILITIES
        res := xinput_sys_get_capabilities(dwUserIndex, dwFlags, &caps)
        if res == ERROR_SUCCESS {
            pCapabilities^ = XINPUT_CAPABILITIES_EX{Capabilities = caps}
        }
        return res
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

@(export)
XInputEnable :: proc "stdcall" (enable: BOOL) {
    context = runtime.default_context()
    {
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
    if !b.has_test_gamepad_enumerator() {
        xinput_sys_enable(enable)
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

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)

            if devType == BATTERY_DEVTYPE_HEADSET {
                if slot.state.headphones || slot.state.microphone {
                    pBatteryInformation^ = {BatteryType = BATTERY_TYPE_WIRED, BatteryLevel = BATTERY_LEVEL_FULL}
                } else {
                    pBatteryInformation^ = {BatteryType = BATTERY_TYPE_DISCONNECTED, BatteryLevel = BATTERY_LEVEL_EMPTY}
                }
            } else {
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
            }
        }
    }

    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_get_battery_info(dwUserIndex, devType, pBatteryInformation)
    }
    pBatteryInformation^ = {BatteryType = BATTERY_TYPE_DISCONNECTED, BatteryLevel = BATTERY_LEVEL_EMPTY}
    return ERROR_DEVICE_NOT_CONNECTED
}

@(export)
XInputGetKeystroke :: proc "stdcall" (dwUserIndex: DWORD, dwReserved: DWORD, pKeystroke: ^XINPUT_KEYSTROKE) -> DWORD {
    context = runtime.default_context()
    if pKeystroke == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT && dwUserIndex != XUSER_INDEX_ANY {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    any_local_connected := false
    got_ks := false
    ks_out: XINPUT_KEYSTROKE
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)

        if dwUserIndex == XUSER_INDEX_ANY {
            for i in 0 ..< XUSER_MAX_COUNT {
                slot := &g_xinput_slots[i]
                if !slot.connected {
                    continue
                }
                any_local_connected = true
                xinput_poll_slot_locked(slot, DWORD(i))
            }
            for i in 0 ..< XUSER_MAX_COUNT {
                slot := &g_xinput_slots[i]
                if !slot.connected {
                    continue
                }
                if ks, ok := xinput_dequeue_keystroke_locked(slot); ok {
                    ks_out = ks
                    got_ks = true
                    break
                }
            }
        } else {
            slot := &g_xinput_slots[dwUserIndex]
            if slot.connected {
                any_local_connected = true
                xinput_poll_slot_locked(slot, dwUserIndex)
                if ks, ok := xinput_dequeue_keystroke_locked(slot); ok {
                    ks_out = ks
                    got_ks = true
                }
            }
        }
    }

    if got_ks {
        pKeystroke^ = ks_out
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        res := xinput_sys_get_keystroke(dwUserIndex, dwReserved, pKeystroke)
        if res == ERROR_SUCCESS {
            return ERROR_SUCCESS
        }
        if any_local_connected {
            return ERROR_EMPTY
        }
        return res
    }
    if any_local_connected {
        return ERROR_EMPTY
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

@(export)
XInputGetDSoundAudioDeviceGuids :: proc "stdcall" (dwUserIndex: DWORD, pDSoundRenderGuid: ^GUID, pDSoundCaptureGuid: ^GUID) -> DWORD {
    context = runtime.default_context()
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    has_render := false
    has_capture := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)
            has_render  = slot.state.headphones
            has_capture = slot.state.microphone
        }
    }

    if connected {
        if pDSoundRenderGuid != nil {
            pDSoundRenderGuid^ = XINPUT_HEADSET_RENDER_GUID if has_render else {}
        }
        if pDSoundCaptureGuid != nil {
            pDSoundCaptureGuid^ = XINPUT_HEADSET_CAPTURE_GUID if has_capture else {}
        }
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_get_dsound_audio_guids(dwUserIndex, pDSoundRenderGuid, pDSoundCaptureGuid)
    }
    if pDSoundRenderGuid != nil  { pDSoundRenderGuid^  = {} }
    if pDSoundCaptureGuid != nil { pDSoundCaptureGuid^ = {} }
    return ERROR_DEVICE_NOT_CONNECTED
}

@(export)
XInputGetAudioDeviceIds :: proc "stdcall" (
    dwUserIndex:   DWORD,
    pRenderId:     [^]WCHAR,
    pRenderCount:  ^UINT,
    pCaptureId:    [^]WCHAR,
    pCaptureCount: ^UINT,
) -> DWORD {
    context = runtime.default_context()
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    has_render := false
    has_capture := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            xinput_poll_slot_locked(slot, dwUserIndex)
            has_render  = slot.state.headphones
            has_capture = slot.state.microphone
        }
    }

    if connected {
        ok_r := xinput_write_utf16_ascii(pRenderId, pRenderCount, has_render, XINPUT_HEADSET_RENDER_ID)
        ok_c := xinput_write_utf16_ascii(pCaptureId, pCaptureCount, has_capture, XINPUT_HEADSET_CAPTURE_ID)
        if !ok_r || !ok_c {
            return ERROR_INSUFFICIENT_BUFFER
        }
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_get_audio_device_ids(dwUserIndex, pRenderId, pRenderCount, pCaptureId, pCaptureCount)
    }
    if pRenderCount != nil  { pRenderCount^  = 0 }
    if pCaptureCount != nil { pCaptureCount^ = 0 }
    return ERROR_DEVICE_NOT_CONNECTED
}

// Non-blocking Guide button check helper (returns ERROR_SUCCESS if pressed, ERROR_EMPTY otherwise).
xinput_try_wait_guide_button :: proc(dwUserIndex: DWORD) -> DWORD {
    if dwUserIndex >= XUSER_MAX_COUNT && dwUserIndex != XUSER_INDEX_ANY {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    if dwUserIndex == XUSER_INDEX_ANY {
        for i in 0 ..< XUSER_MAX_COUNT {
            if g_xinput_slots[i].guide_pressed {
                g_xinput_slots[i].guide_pressed = false
                return ERROR_SUCCESS
            }
        }
        return ERROR_EMPTY
    }
    slot := &g_xinput_slots[dwUserIndex]
    if slot.guide_pressed {
        slot.guide_pressed = false
        return ERROR_SUCCESS
    }
    return ERROR_EMPTY
}

// Undocumented ordinal #101: waits until the PS/Guide button is pressed or canceled.
// When dwFlag == 1, performs a non-blocking check returning ERROR_EMPTY if not pressed.
@(export)
XInputWaitForGuideButton :: proc "stdcall" (dwUserIndex: DWORD, dwFlag: DWORD, pUnKnown: LPVOID) -> DWORD {
    context = runtime.default_context()
    if dwUserIndex >= XUSER_MAX_COUNT && dwUserIndex != XUSER_INDEX_ANY {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    if dwFlag == 1 {
        res := xinput_try_wait_guide_button(dwUserIndex)
        if res == ERROR_SUCCESS {
            return ERROR_SUCCESS
        }
        if !b.has_test_gamepad_enumerator() {
            sys_res := xinput_sys_wait_for_guide_button(dwUserIndex, dwFlag, pUnKnown)
            if sys_res == ERROR_SUCCESS {
                return ERROR_SUCCESS
            }
        }
        return res
    }

    if dwUserIndex < XUSER_MAX_COUNT && !b.has_test_gamepad_enumerator() {
        local_connected := false
        {
            sync.mutex_lock(&g_xinput_mutex)
            xinput_maybe_probe_locked(dwUserIndex)
            local_connected = g_xinput_slots[dwUserIndex].connected
            sync.mutex_unlock(&g_xinput_mutex)
        }
        if !local_connected {
            return xinput_sys_wait_for_guide_button(dwUserIndex, dwFlag, pUnKnown)
        }
    }

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    start_gen := g_guide_shutdown_gen

    if dwUserIndex == XUSER_INDEX_ANY {
        for {
            for i in 0 ..< XUSER_MAX_COUNT {
                if g_xinput_slots[i].guide_pressed {
                    g_xinput_slots[i].guide_pressed = false
                    return ERROR_SUCCESS
                }
            }
            if g_guide_any_canceled {
                g_guide_any_canceled = false
                return ERROR_SUCCESS
            }
            if g_guide_shutdown_gen != start_gen {
                return ERROR_SUCCESS
            }
            for i in 0 ..< XUSER_MAX_COUNT {
                if g_xinput_slots[i].guide_wait_canceled {
                    g_xinput_slots[i].guide_wait_canceled = false
                    return ERROR_SUCCESS
                }
            }
            sync.cond_wait(&g_guide_cond, &g_xinput_mutex)
        }
    }

    slot := &g_xinput_slots[dwUserIndex]
    for !slot.guide_pressed && !slot.guide_wait_canceled && g_guide_shutdown_gen == start_gen {
        sync.cond_wait(&g_guide_cond, &g_xinput_mutex)
    }
    if slot.guide_pressed {
        slot.guide_pressed = false
        return ERROR_SUCCESS
    }
    if g_guide_shutdown_gen == start_gen {
        slot.guide_wait_canceled = false
    }
    return ERROR_SUCCESS
}

// Undocumented ordinal #102: cancels any pending XInputWaitForGuideButton call.
@(export)
XInputCancelGuideButtonWait :: proc "stdcall" (dwUserIndex: DWORD) -> DWORD {
    context = runtime.default_context()
    if dwUserIndex >= XUSER_MAX_COUNT && dwUserIndex != XUSER_INDEX_ANY {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        if dwUserIndex == XUSER_INDEX_ANY {
            g_guide_any_canceled = true
            for i in 0 ..< XUSER_MAX_COUNT {
                g_xinput_slots[i].guide_wait_canceled = true
            }
        } else {
            g_xinput_slots[dwUserIndex].guide_wait_canceled = true
        }
        sync.cond_broadcast(&g_guide_cond)
    }
    if !b.has_test_gamepad_enumerator() {
        _ = xinput_sys_cancel_guide_button_wait(dwUserIndex)
    }
    return ERROR_SUCCESS
}

// Undocumented ordinal #103: zeroes rumble and disconnects the controller slot.
@(export)
XInputPowerOffController :: proc "stdcall" (dwUserIndex: DWORD) -> DWORD {
    context = runtime.default_context()
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    xinput_maybe_probe_locked(dwUserIndex)
    slot := &g_xinput_slots[dwUserIndex]
    if !slot.connected {
        if !b.has_test_gamepad_enumerator() {
            return xinput_sys_power_off_controller(dwUserIndex)
        }
        return ERROR_DEVICE_NOT_CONNECTED
    }
    xinput_write_rumble_locked(slot, 0, 0)
    xinput_clear_slot_locked(slot)
    return ERROR_SUCCESS
}

// Undocumented ordinal #104: returns VID/PID and bus type (1=USB, 2=Bluetooth).
@(export)
XInputGetBaseBusInformation :: proc "stdcall" (dwUserIndex: DWORD, pBusInfo: ^XINPUT_BUSINFO) -> DWORD {
    context = runtime.default_context()
    if pBusInfo == nil {
        return ERROR_BAD_ARGUMENTS
    }
    if dwUserIndex >= XUSER_MAX_COUNT {
        return ERROR_DEVICE_NOT_CONNECTED
    }

    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()

    connected := false
    {
        sync.mutex_lock(&g_xinput_mutex)
        defer sync.mutex_unlock(&g_xinput_mutex)

        xinput_maybe_probe_locked(dwUserIndex)
        slot := &g_xinput_slots[dwUserIndex]
        if slot.connected {
            connected = true
            pBusInfo^ = XINPUT_BUSINFO{
                VendorId  = slot.vid,
                ProductId = slot.pid,
                BusType   = 1 if slot.state.transport == .USB else 2,
                Flags     = 0,
                Reserved  = 0,
            }
        }
    }
    if connected {
        return ERROR_SUCCESS
    }
    if !b.has_test_gamepad_enumerator() {
        return xinput_sys_get_base_bus_information(dwUserIndex, pBusInfo)
    }
    return ERROR_DEVICE_NOT_CONNECTED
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
    slot.connected   = true
    slot.synthetic   = true
    slot.model       = .DualShock4
    slot.transport   = parsed.transport
    slot.vid         = b.SONY_VENDOR_ID
    slot.pid         = b.DS4_PID_V2
    slot.revision_id = 0x0100
    slot.state       = parsed
    slot.packet_num += 1
    xinput_process_state_transitions_locked(slot, user_index, time.tick_now())
    return true
}

xinput_inject_dualsense_report :: proc(user_index: DWORD, report: []u8) -> bool {
    if user_index >= XUSER_MAX_COUNT {
        return false
    }
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)

    slot := &g_xinput_slots[user_index]
    parsed: b.DualShock_State
    if !xinput_parse_ds5_report_local(report, &parsed) {
        return false
    }
    slot.connected   = true
    slot.synthetic   = true
    slot.model       = .DualSense
    slot.transport   = parsed.transport
    slot.vid         = b.SONY_VENDOR_ID
    slot.pid         = b.DUALSENSE_PID
    slot.revision_id = 0x0100
    slot.state       = parsed
    slot.packet_num += 1
    xinput_process_state_transitions_locked(slot, user_index, time.tick_now())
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
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    sync.mutex_lock(&g_xinput_mutex)
    defer sync.mutex_unlock(&g_xinput_mutex)
    xinput_refresh_devices_locked()
}

xinput_reset_for_tests :: proc() {
    context = runtime.default_context()
    xinput_shutdown()
}
