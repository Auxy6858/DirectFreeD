package backend

// ============================================================================
// Sony DualShock 4 (DS4) & DualSense (DS5) raw HID protocol parser (USB + BT)
// and rumble / lightbar output report builders.
//
// Zero external dependencies (no SDL, no hidapi wrapper). Works on both
// Linux (hidraw/evdev) and Windows (HID / RawInput WM_INPUT reports).
//
// See docs/dualshock4_spec.md for byte-level layout references.
// ============================================================================

SONY_VENDOR_ID :: u16(0x054C)
DS3_PRODUCT_ID :: u16(0x0268)
DS4_PID_V1     :: u16(0x05C4)
DS4_PID_V2     :: u16(0x09CC)
DS4_PID_DONGLE :: u16(0x0BA0)
DUALSENSE_PID  :: u16(0x0CE6)
DUALSENSE_EDGE :: u16(0x0DF2)

// DualShock 4 touchpad dimensions
DS4_TOUCH_WIDTH  :: u16(1920)
DS4_TOUCH_HEIGHT :: u16(942)

// DualShock 4 HID report IDs
DS4_REPORT_ID_USB_INPUT  :: u8(0x01)
DS4_REPORT_ID_BT_INPUT   :: u8(0x11)
DS4_REPORT_ID_USB_OUTPUT :: u8(0x05)
DS4_REPORT_ID_BT_OUTPUT  :: u8(0x11)
DS4_REPORT_ID_USB_CALIB  :: u8(0x02)
DS4_REPORT_ID_BT_CALIB   :: u8(0x05)

// Bluetooth CRC-32 seed bytes (prepended virtually before hashing)
DS4_CRC_SEED_BT_INPUT   :: u8(0xA1)
DS4_CRC_SEED_BT_OUTPUT  :: u8(0xA2)
DS4_CRC_SEED_BT_FEATURE :: u8(0xA3)

// DS4 output report valid flags
DS4_OUTPUT_FLAG_RUMBLE :: u8(0x01)
DS4_OUTPUT_FLAG_LED    :: u8(0x02)
DS4_OUTPUT_FLAG_FLASH  :: u8(0x04)

// DS4 Bluetooth output hw_control flags
DS4_BT_HWCTL_CRC32 :: u8(0x40)
DS4_BT_HWCTL_HID   :: u8(0x80)

Controller_Model :: enum {
    Unknown,
    DualShock4,
    DualSense,
}

DS4_Transport :: enum {
    USB,
    Bluetooth,
}

is_dualshock_device :: proc "contextless" (vid, pid: u16) -> (model: Controller_Model, ok: bool) {
    if vid != SONY_VENDOR_ID {
        return .Unknown, false
    }
    switch pid {
    case DS4_PID_V1, DS4_PID_V2, DS4_PID_DONGLE:
        return .DualShock4, true
    case DUALSENSE_PID, DUALSENSE_EDGE:
        return .DualSense, true
    case:
        return .Unknown, false
    }
}

// Normalized DualShock button bit indices (matching standard DirectInput gamepad layout)
DS_BTN_SQUARE   :: 0
DS_BTN_CROSS    :: 1
DS_BTN_CIRCLE   :: 2
DS_BTN_TRIANGLE :: 3
DS_BTN_L1       :: 4
DS_BTN_R1       :: 5
DS_BTN_L2       :: 6
DS_BTN_R2       :: 7
DS_BTN_SHARE    :: 8  // Create on DualSense
DS_BTN_OPTIONS  :: 9
DS_BTN_L3       :: 10
DS_BTN_R3       :: 11
DS_BTN_PS       :: 12
DS_BTN_TOUCHPAD :: 13

Touch_Point :: struct {
    active: bool,
    id:     u8,
    x:      u16, // 0..1919 on DS4
    y:      u16, // 0..941 on DS4
}

// Parsed cross-generation DualShock state.
DualShock_State :: struct {
    model:           Controller_Model,
    transport:       DS4_Transport,
    left_x:          u8, // 0..255 (128 = center)
    left_y:          u8, // 0..255 (128 = center)
    right_x:         u8, // 0..255 (128 = center)
    right_y:         u8, // 0..255 (128 = center)
    l2_trigger:      u8, // 0..255
    r2_trigger:      u8, // 0..255
    dpad_hat:        u8, // 0=N, 1=NE, 2=E, 3=SE, 4=S, 5=SW, 6=W, 7=NW, 8=neutral
    buttons:         [14]u8, // 0x80 when pressed, 0x00 when released
    sequence:        u8,     // 6-bit report counter
    timestamp:       u16,    // IMU sensor timestamp
    temperature:     u8,     // IMU temperature
    battery:         u8,     // 0..10 (approx)
    charging:        bool,
    usb_connected:   bool,
    headphones:      bool,
    microphone:      bool,
    gyro:            [3]i16, // pitch, yaw, roll
    accel:           [3]i16, // x, y, z
    touch_timestamp: u8,
    touches:         [2]Touch_Point,
}

// IMU factory calibration values (from USB 0x02 / BT 0x05 feature report).
DS4_Calibration :: struct {
    gyro_bias:   [3]i16, // pitch, yaw, roll
    gyro_plus:   [3]i16, // pitch+, yaw+, roll+
    gyro_minus:  [3]i16, // pitch-, yaw-, roll-
    gyro_speed:  [2]i16, // speed+, speed-
    accel_plus:  [3]i16, // x+, y+, z+
    accel_minus: [3]i16, // x-, y-, z-
}

// Convert DualShock 4-bit hat value (0..8) to DirectInput POV angle in
// hundredths of a degree (0..35999), or 0xFFFFFFFF (-1) when centered.
dpad_hat_to_di_pov :: proc "contextless" (hat: u8) -> u32 {
    switch hat & 0x0F {
    case 0: return 0     // N
    case 1: return 4500  // NE
    case 2: return 9000  // E
    case 3: return 13500 // SE
    case 4: return 18000 // S
    case 5: return 22500 // SW
    case 6: return 27000 // W
    case 7: return 31500 // NW
    case:   return 0xFFFFFFFF // Centered
    }
}

@(private)
read_i16_le :: #force_inline proc "contextless" (b: []u8, ofs: int) -> i16 {
    return i16(u16(b[ofs]) | (u16(b[ofs+1]) << 8))
}

@(private)
read_u16_le :: #force_inline proc "contextless" (b: []u8, ofs: int) -> u16 {
    return u16(b[ofs]) | (u16(b[ofs+1]) << 8)
}

@(private)
read_u32_le :: #force_inline proc "contextless" (b: []u8, ofs: int) -> u32 {
    return u32(b[ofs]) | (u32(b[ofs+1]) << 8) | (u32(b[ofs+2]) << 16) | (u32(b[ofs+3]) << 24)
}

@(private)
write_u32_le :: #force_inline proc "contextless" (dst: []u8, ofs: int, v: u32) {
    dst[ofs]   = u8(v & 0xFF)
    dst[ofs+1] = u8((v >> 8) & 0xFF)
    dst[ofs+2] = u8((v >> 16) & 0xFF)
    dst[ofs+3] = u8((v >> 24) & 0xFF)
}

// Compute standard IEEE 802.3 CRC-32 seeded with a Bluetooth HID prefix byte.
ds4_crc32 :: proc "contextless" (seed: u8, data: []u8) -> u32 {
    crc := u32(0xFFFFFFFF)
    // Feed seed byte first
    crc ~= u32(seed)
    for _ in 0 ..< 8 {
        if (crc & 1) != 0 {
            crc = (crc >> 1) ~ 0xEDB88320
        } else {
            crc >>= 1
        }
    }
    // Feed report payload
    for byte in data {
        crc ~= u32(byte)
        for _ in 0 ..< 8 {
            if (crc & 1) != 0 {
                crc = (crc >> 1) ~ 0xEDB88320
            } else {
                crc >>= 1
            }
        }
    }
    return ~crc
}

// Parse the 30-byte common DualShock 4 controller block (or first 9 bytes for minimal BT 0x01).
parse_ds4_common :: proc "contextless" (common: []u8, out: ^DualShock_State) {
    out.left_x  = common[0]
    out.left_y  = common[1]
    out.right_x = common[2]
    out.right_y = common[3]

    b4 := common[4]
    b5 := common[5]
    b6 := common[6]

    out.dpad_hat = b4 & 0x0F
    out.buttons[DS_BTN_SQUARE]   = 0x80 if (b4 & 0x10) != 0 else 0x00
    out.buttons[DS_BTN_CROSS]    = 0x80 if (b4 & 0x20) != 0 else 0x00
    out.buttons[DS_BTN_CIRCLE]   = 0x80 if (b4 & 0x40) != 0 else 0x00
    out.buttons[DS_BTN_TRIANGLE] = 0x80 if (b4 & 0x80) != 0 else 0x00

    out.buttons[DS_BTN_L1]      = 0x80 if (b5 & 0x01) != 0 else 0x00
    out.buttons[DS_BTN_R1]      = 0x80 if (b5 & 0x02) != 0 else 0x00
    out.buttons[DS_BTN_L2]      = 0x80 if (b5 & 0x04) != 0 else 0x00
    out.buttons[DS_BTN_R2]      = 0x80 if (b5 & 0x08) != 0 else 0x00
    out.buttons[DS_BTN_SHARE]   = 0x80 if (b5 & 0x10) != 0 else 0x00
    out.buttons[DS_BTN_OPTIONS] = 0x80 if (b5 & 0x20) != 0 else 0x00
    out.buttons[DS_BTN_L3]      = 0x80 if (b5 & 0x40) != 0 else 0x00
    out.buttons[DS_BTN_R3]      = 0x80 if (b5 & 0x80) != 0 else 0x00

    out.buttons[DS_BTN_PS]       = 0x80 if (b6 & 0x01) != 0 else 0x00
    out.buttons[DS_BTN_TOUCHPAD] = 0x80 if (b6 & 0x02) != 0 else 0x00
    out.sequence                 = b6 >> 2

    out.l2_trigger = common[7]
    out.r2_trigger = common[8]

    if len(common) < 30 {
        return
    }

    out.timestamp   = read_u16_le(common, 9)
    out.temperature = common[11]

    out.gyro[0]  = read_i16_le(common, 12)
    out.gyro[1]  = read_i16_le(common, 14)
    out.gyro[2]  = read_i16_le(common, 16)
    out.accel[0] = read_i16_le(common, 18)
    out.accel[1] = read_i16_le(common, 20)
    out.accel[2] = read_i16_le(common, 22)

    status0 := common[29]
    out.battery       = status0 & 0x0F
    out.usb_connected = (status0 & 0x10) != 0
    out.charging      = out.usb_connected
    out.headphones    = (status0 & 0x20) != 0
    out.microphone    = (status0 & 0x40) != 0
}

// Parse a 9-byte DualShock 4 TouchPadData packet (1 timestamp byte + 2 x 4-byte contacts).
parse_ds4_touch_packet :: proc "contextless" (pkt: []u8, out: ^DualShock_State) {
    if len(pkt) < 9 || out == nil {
        return
    }
    out.touch_timestamp = pkt[0]
    for i in 0 ..< 2 {
        td := pkt[1 + i*4 : 5 + i*4]
        out.touches[i] = Touch_Point{
            id     = td[0] & 0x7F,
            active = (td[0] & 0x80) == 0,
            x      = u16(td[1]) | (u16(td[2] & 0x0F) << 8),
            y      = (u16(td[2]) >> 4) | (u16(td[3]) << 4),
        }
    }
}

// Parse a DualShock 4 USB HID Input Report (Report ID 0x01).
// Supports minimal 10-byte reports (also emitted by BT before calibration init)
// as well as full >= 31-byte / 64-byte USB reports with IMU, status, and touchpad.
parse_ds4_usb_report :: proc "contextless" (report: []u8, out: ^DualShock_State) -> bool {
    if len(report) < 10 || report[0] != DS4_REPORT_ID_USB_INPUT || out == nil {
        return false
    }

    out^ = {}
    out.model     = .DualShock4
    out.transport = .USB

    common_end := min(len(report), 31)
    parse_ds4_common(report[1:common_end], out)

    // Parse latest valid touchpad packet if full 64-byte USB report is present.
    if len(report) >= 34 {
        count := int(report[33])
        if count > 3 {
            count = 3
        }
        if count > 0 {
            last_idx := count - 1
            ofs := 34 + last_idx*9
            if ofs + 9 <= len(report) {
                parse_ds4_touch_packet(report[ofs : ofs+9], out)
            }
        }
    }

    return true
}

// Parse a DualShock 4 Bluetooth full HID Input Report (Report ID 0x11, 78 bytes).
parse_ds4_bt_report :: proc "contextless" (report: []u8, out: ^DualShock_State, verify_crc := true) -> bool {
    if len(report) < 78 || report[0] != DS4_REPORT_ID_BT_INPUT || out == nil {
        return false
    }
    if verify_crc {
        expected := read_u32_le(report, 74)
        actual   := ds4_crc32(DS4_CRC_SEED_BT_INPUT, report[:74])
        if actual != expected {
            return false
        }
    }

    out^ = {}
    out.model     = .DualShock4
    out.transport = .Bluetooth

    parse_ds4_common(report[3:33], out)

    count := int(report[35])
    if count > 4 {
        count = 4
    }
    if count > 0 {
        last_idx := count - 1
        ofs := 36 + last_idx*9
        if ofs + 9 <= 72 {
            parse_ds4_touch_packet(report[ofs : ofs+9], out)
        }
    }

    return true
}

// Auto-dispatch DualShock 4 input reports: 0x01 (USB/minimal) or 0x11 (Bluetooth full).
parse_ds4_report :: proc "contextless" (report: []u8, out: ^DualShock_State, verify_crc := true) -> bool {
    if len(report) == 0 || out == nil {
        return false
    }
    switch report[0] {
    case DS4_REPORT_ID_USB_INPUT:
        return parse_ds4_usb_report(report, out)
    case DS4_REPORT_ID_BT_INPUT:
        return parse_ds4_bt_report(report, out, verify_crc)
    case:
        return false
    }
}

// Parse a DualSense (DS5) USB HID Input Report (Report ID 0x01, >= 11 bytes).
parse_dualsense_usb_report :: proc "contextless" (report: []u8, out: ^DualShock_State) -> bool {
    if len(report) < 11 || report[0] != 0x01 || out == nil {
        return false
    }

    out^ = {}
    out.model      = .DualSense
    out.transport  = .USB
    out.left_x     = report[1]
    out.left_y     = report[2]
    out.right_x    = report[3]
    out.right_y    = report[4]
    out.l2_trigger = report[5]
    out.r2_trigger = report[6]

    b8  := report[8]
    b9  := report[9]
    b10 := report[10]

    out.dpad_hat = b8 & 0x0F
    out.buttons[DS_BTN_SQUARE]   = 0x80 if (b8 & 0x10) != 0 else 0x00
    out.buttons[DS_BTN_CROSS]    = 0x80 if (b8 & 0x20) != 0 else 0x00
    out.buttons[DS_BTN_CIRCLE]   = 0x80 if (b8 & 0x40) != 0 else 0x00
    out.buttons[DS_BTN_TRIANGLE] = 0x80 if (b8 & 0x80) != 0 else 0x00

    out.buttons[DS_BTN_L1]      = 0x80 if (b9 & 0x01) != 0 else 0x00
    out.buttons[DS_BTN_R1]      = 0x80 if (b9 & 0x02) != 0 else 0x00
    out.buttons[DS_BTN_L2]      = 0x80 if (b9 & 0x04) != 0 else 0x00
    out.buttons[DS_BTN_R2]      = 0x80 if (b9 & 0x08) != 0 else 0x00
    out.buttons[DS_BTN_SHARE]   = 0x80 if (b9 & 0x10) != 0 else 0x00
    out.buttons[DS_BTN_OPTIONS] = 0x80 if (b9 & 0x20) != 0 else 0x00
    out.buttons[DS_BTN_L3]      = 0x80 if (b9 & 0x40) != 0 else 0x00
    out.buttons[DS_BTN_R3]      = 0x80 if (b9 & 0x80) != 0 else 0x00

    out.buttons[DS_BTN_PS]       = 0x80 if (b10 & 0x01) != 0 else 0x00
    out.buttons[DS_BTN_TOUCHPAD] = 0x80 if (b10 & 0x02) != 0 else 0x00
    return true
}

// Parse DualShock 4 USB calibration feature report (Report ID 0x02, 37 bytes).
// Ordering: pitch+, pitch-, yaw+, yaw-, roll+, roll-.
parse_ds4_calibration_usb :: proc "contextless" (report: []u8, out: ^DS4_Calibration) -> bool {
    if len(report) < 37 || report[0] != DS4_REPORT_ID_USB_CALIB || out == nil {
        return false
    }
    out^ = {}
    out.gyro_bias[0] = read_i16_le(report, 1)
    out.gyro_bias[1] = read_i16_le(report, 3)
    out.gyro_bias[2] = read_i16_le(report, 5)

    out.gyro_plus[0]  = read_i16_le(report, 7)
    out.gyro_minus[0] = read_i16_le(report, 9)
    out.gyro_plus[1]  = read_i16_le(report, 11)
    out.gyro_minus[1] = read_i16_le(report, 13)
    out.gyro_plus[2]  = read_i16_le(report, 15)
    out.gyro_minus[2] = read_i16_le(report, 17)

    out.gyro_speed[0] = read_i16_le(report, 19)
    out.gyro_speed[1] = read_i16_le(report, 21)

    out.accel_plus[0]  = read_i16_le(report, 23)
    out.accel_minus[0] = read_i16_le(report, 25)
    out.accel_plus[1]  = read_i16_le(report, 27)
    out.accel_minus[1] = read_i16_le(report, 29)
    out.accel_plus[2]  = read_i16_le(report, 31)
    out.accel_minus[2] = read_i16_le(report, 33)
    return true
}

// Parse DualShock 4 Bluetooth calibration feature report (Report ID 0x05, 41 bytes).
// Ordering: pitch+, yaw+, roll+, pitch-, yaw-, roll-. Verifies CRC-32 with seed 0xA3.
parse_ds4_calibration_bt :: proc "contextless" (report: []u8, out: ^DS4_Calibration, verify_crc := true) -> bool {
    if len(report) < 41 || report[0] != DS4_REPORT_ID_BT_CALIB || out == nil {
        return false
    }
    if verify_crc {
        expected := read_u32_le(report, 37)
        actual   := ds4_crc32(DS4_CRC_SEED_BT_FEATURE, report[:37])
        if actual != expected {
            return false
        }
    }
    out^ = {}
    out.gyro_bias[0] = read_i16_le(report, 1)
    out.gyro_bias[1] = read_i16_le(report, 3)
    out.gyro_bias[2] = read_i16_le(report, 5)

    out.gyro_plus[0]  = read_i16_le(report, 7)
    out.gyro_plus[1]  = read_i16_le(report, 9)
    out.gyro_plus[2]  = read_i16_le(report, 11)
    out.gyro_minus[0] = read_i16_le(report, 13)
    out.gyro_minus[1] = read_i16_le(report, 15)
    out.gyro_minus[2] = read_i16_le(report, 17)

    out.gyro_speed[0] = read_i16_le(report, 19)
    out.gyro_speed[1] = read_i16_le(report, 21)

    out.accel_plus[0]  = read_i16_le(report, 23)
    out.accel_minus[0] = read_i16_le(report, 25)
    out.accel_plus[1]  = read_i16_le(report, 27)
    out.accel_minus[1] = read_i16_le(report, 29)
    out.accel_plus[2]  = read_i16_le(report, 31)
    out.accel_minus[2] = read_i16_le(report, 33)
    return true
}

// Build a DualShock 4 USB Output Report (Report ID 0x05, 32 bytes) for rumble & lightbar RGB.
build_ds4_usb_output_report :: proc "contextless" (
    rumble_weak:   u8,
    rumble_strong: u8,
    led_r:         u8,
    led_g:         u8,
    led_b:         u8,
    flash_on:      u8 = 0,
    flash_off:     u8 = 0,
    flags:         u8 = DS4_OUTPUT_FLAG_RUMBLE | DS4_OUTPUT_FLAG_LED | DS4_OUTPUT_FLAG_FLASH,
) -> [32]u8 {
    out: [32]u8
    out[0]  = DS4_REPORT_ID_USB_OUTPUT
    out[1]  = flags
    out[4]  = rumble_weak   // Right (small/high-freq) motor
    out[5]  = rumble_strong // Left (large/low-freq) motor
    out[6]  = led_r
    out[7]  = led_g
    out[8]  = led_b
    out[9]  = flash_on
    out[10] = flash_off
    return out
}

// Build a DualShock 4 Bluetooth Output Report (Report ID 0x11, 78 bytes) with CRC-32 (seed 0xA2).
build_ds4_bt_output_report :: proc "contextless" (
    rumble_weak:   u8,
    rumble_strong: u8,
    led_r:         u8,
    led_g:         u8,
    led_b:         u8,
    flash_on:      u8 = 0,
    flash_off:     u8 = 0,
    flags:         u8 = DS4_OUTPUT_FLAG_RUMBLE | DS4_OUTPUT_FLAG_LED | DS4_OUTPUT_FLAG_FLASH,
) -> [78]u8 {
    out: [78]u8
    out[0]  = DS4_REPORT_ID_BT_OUTPUT
    out[1]  = DS4_BT_HWCTL_HID | DS4_BT_HWCTL_CRC32 // 0xC0
    out[2]  = 0x00
    out[3]  = flags
    out[6]  = rumble_weak   // Right (small/high-freq) motor
    out[7]  = rumble_strong // Left (large/low-freq) motor
    out[8]  = led_r
    out[9]  = led_g
    out[10] = led_b
    out[11] = flash_on
    out[12] = flash_off

    crc := ds4_crc32(DS4_CRC_SEED_BT_OUTPUT, out[:74])
    write_u32_le(out[:], 74, crc)
    return out
}

// Build a DualSense USB Output Report (Report ID 0x02, 48 bytes) for basic rumble & LED.
build_dualsense_usb_output_report :: proc "contextless" (
    rumble_weak:   u8,
    rumble_strong: u8,
    led_r:         u8,
    led_g:         u8,
    led_b:         u8,
) -> [48]u8 {
    out: [48]u8
    out[0]  = 0x02 // USB Output Report ID
    out[1]  = 0x03 // Valid flags0: enable vibration + rumble emulation
    out[2]  = 0x04 // Valid flags1: enable LED color
    out[3]  = rumble_weak
    out[4]  = rumble_strong
    out[45] = led_r
    out[46] = led_g
    out[47] = led_b
    return out
}

// Helper: scale a raw 0..255 axis value to DirectInput range [lmin, lmax] with
// deadzone (0..10000) and saturation (0..10000).
scale_axis_u8 :: proc "contextless" (raw: u8, lmin, lmax: i32, deadzone, saturation: u32) -> i32 {
    // Normalize raw 0..255 -> -1.0..+1.0
    norm := (f64(raw) - 127.5) / 127.5
    mag := norm if norm >= 0 else -norm
    sign := f64(1.0) if norm >= 0 else f64(-1.0)

    dz := f64(deadzone) / 10000.0
    sat := f64(saturation) / 10000.0
    if sat <= dz {
        sat = 1.0
    }

    adjusted := f64(0.0)
    if mag > dz {
        if mag >= sat {
            adjusted = sign
        } else {
            adjusted = sign * ((mag - dz) / (sat - dz))
        }
    }

    center := f64(lmin + lmax) * 0.5
    half := f64(lmax - lmin) * 0.5
    res := center + adjusted * half
    if res < f64(lmin) { return lmin }
    if res > f64(lmax) { return lmax }
    return i32(res + (0.5 if res >= 0 else -0.5))
}
