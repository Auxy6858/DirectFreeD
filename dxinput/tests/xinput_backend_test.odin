package dinput8_tests

import "base:runtime"
import "core:testing"
import di "dinput8:dinput8"
import b  "dinput8:backend"

@(private="file")
xh_put_u16_le :: proc(buf: []u8, ofs: int, v: u16) {
    buf[ofs]     = u8(v & 0xFF)
    buf[ofs + 1] = u8((v >> 8) & 0xFF)
}

@(private="file")
xh_put_i16_le :: proc(buf: []u8, ofs: int, v: i16) {
    xh_put_u16_le(buf, ofs, u16(v))
}

@(private="file")
xh_put_u32_le :: proc(buf: []u8, ofs: int, v: u32) {
    buf[ofs]     = u8(v & 0xFF)
    buf[ofs + 1] = u8((v >> 8) & 0xFF)
    buf[ofs + 2] = u8((v >> 16) & 0xFF)
    buf[ofs + 3] = u8((v >> 24) & 0xFF)
}

@(private="file")
xh_get_u32_le :: proc(buf: []u8, ofs: int) -> u32 {
    return u32(buf[ofs]) |
           (u32(buf[ofs + 1]) << 8) |
           (u32(buf[ofs + 2]) << 16) |
           (u32(buf[ofs + 3]) << 24)
}

@(private="file")
xh_pack_touch_point :: proc(dst: []u8, id: u8, active: bool, x, y: u16) {
    dst[0] = (id & 0x7F) | (u8(0x00) if active else u8(0x80))
    dst[1] = u8(x & 0xFF)
    dst[2] = u8(((x >> 8) & 0x0F) | ((y & 0x0F) << 4))
    dst[3] = u8((y >> 4) & 0xFF)
}

@(private="file")
xh_enum_empty :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
    return nil
}

@(test)
test_dualsense_bt_input_output_and_crc :: proc(t: ^testing.T) {
    // Build a valid 78-byte DualSense Bluetooth 0x31 input report.
    // Common payload starts at report[2:74].
    report: [78]u8
    report[0] = b.DUALSENSE_REPORT_ID_BT_INPUT // 0x31
    report[1] = 0x02

    p := report[2:74]
    p[0] = 0x20 // left_x
    p[1] = 0xE0 // left_y
    p[2] = 0x40 // right_x
    p[3] = 0xC0 // right_y
    p[4] = 175  // l2_trigger
    p[5] = 240  // r2_trigger
    p[6] = 0x37 // sequence
    p[7] = 0x05 | 0x10 | 0x20 | 0x80 // D-pad SW (5) + Square + Cross + Triangle
    p[8] = 0x01 | 0x02 | 0x08 | 0x20 | 0x40 // L1 + R1 + R2 + Options + L3
    p[9] = 0x01 | 0x02 | 0x04 // PS + Touchpad + Mute (extra_buttons[14])

    // IMU: gyro at p[15..21], accel at p[21..27], timestamp at p[27..29], temp at p[31]
    xh_put_i16_le(p, 15, -1234)
    xh_put_i16_le(p, 17, 5678)
    xh_put_i16_le(p, 19, -9012)
    xh_put_i16_le(p, 21, 111)
    xh_put_i16_le(p, 23, -222)
    xh_put_i16_le(p, 25, 8192)
    xh_put_u16_le(p, 27, 0xBEEF)
    p[31] = 42

    // Touch contacts at p[32..40], touch timestamp at p[40]
    xh_pack_touch_point(p[32:36], 3, true, 1234, 567)
    xh_pack_touch_point(p[36:40], 4, false, 0, 0)
    p[40] = 0x7A

    // Battery / power / headset status at p[52] and p[53]
    p[52] = (0x01 << 4) | 0x09 // charging + usb_connected, battery 9
    p[53] = 0x01 | 0x02        // headphones + microphone

    xh_put_u32_le(report[:], 74, b.ds4_crc32(b.DS4_CRC_SEED_BT_INPUT, report[:74]))

    // 1. Parse via parse_dualsense_bt_report
    st: b.DualShock_State
    testing.expect(t, b.parse_dualsense_bt_report(report[:], &st, true))
    testing.expect_value(t, st.model, b.Controller_Model.DualSense)
    testing.expect_value(t, st.transport, b.DS4_Transport.Bluetooth)
    testing.expect_value(t, st.left_x, u8(0x20))
    testing.expect_value(t, st.left_y, u8(0xE0))
    testing.expect_value(t, st.right_x, u8(0x40))
    testing.expect_value(t, st.right_y, u8(0xC0))
    testing.expect_value(t, st.l2_trigger, u8(175))
    testing.expect_value(t, st.r2_trigger, u8(240))
    testing.expect_value(t, st.sequence, u8(0x37))
    testing.expect_value(t, st.dpad_hat, u8(5))
    testing.expect_value(t, st.povs[0], u32(22500))

    testing.expect_value(t, st.buttons[b.DS_BTN_SQUARE], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_CROSS], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_CIRCLE], u8(0x00))
    testing.expect_value(t, st.buttons[b.DS_BTN_TRIANGLE], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_L1], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_R1], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_L2], u8(0x00))
    testing.expect_value(t, st.buttons[b.DS_BTN_R2], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_SHARE], u8(0x00))
    testing.expect_value(t, st.buttons[b.DS_BTN_OPTIONS], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_L3], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_R3], u8(0x00))
    testing.expect_value(t, st.buttons[b.DS_BTN_PS], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_TOUCHPAD], u8(0x80))
    testing.expect_value(t, st.extra_buttons[14], u8(0x80)) // Mute
    testing.expect_value(t, st.num_buttons, u8(14))

    testing.expect_value(t, st.gyro, [3]i16{-1234, 5678, -9012})
    testing.expect_value(t, st.accel, [3]i16{111, -222, 8192})
    testing.expect_value(t, st.timestamp, u16(0xBEEF))
    testing.expect_value(t, st.temperature, u8(42))
    testing.expect(t, st.touches[0].active)
    testing.expect_value(t, st.touches[0].id, u8(3))
    testing.expect_value(t, st.touches[0].x, u16(1234))
    testing.expect_value(t, st.touches[0].y, u16(567))
    testing.expect(t, !st.touches[1].active)
    testing.expect_value(t, st.touch_timestamp, u8(0x7A))

    testing.expect_value(t, st.battery, u8(9))
    testing.expect(t, st.charging)
    testing.expect(t, st.usb_connected)
    testing.expect(t, st.headphones)
    testing.expect(t, st.microphone)

    // 2. Auto-dispatch via parse_dualsense_report
    st2: b.DualShock_State
    testing.expect(t, b.parse_dualsense_report(report[:], &st2, true))
    testing.expect_value(t, st2, st)

    // 3. Corrupted CRC rejected when verify_crc = true (and accepted when false)
    corrupt := report
    corrupt[74] ~= 0x01
    testing.expect(t, !b.parse_dualsense_bt_report(corrupt[:], &st2, true))
    testing.expect(t, !b.parse_dualsense_report(corrupt[:], &st2, true))
    testing.expect(t, b.parse_dualsense_bt_report(corrupt[:], &st2, false))

    // Short / wrong-ID rejection
    testing.expect(t, !b.parse_dualsense_bt_report(report[:77], &st2, false))
    wrong_id := report
    wrong_id[0] = 0x11
    testing.expect(t, !b.parse_dualsense_bt_report(wrong_id[:], &st2, false))
    testing.expect(t, !b.parse_dualsense_report(wrong_id[:], &st2, false))

    // 4. DualSense BT output report (78 bytes, report ID 0x31, CRC seed 0xA2)
    l2_trig := [11]u8{0x21, 0x10, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}
    r2_trig := [11]u8{0x22, 0x20, 0x80, 0xAA, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00}
    bt_out := b.build_dualsense_bt_output_report(0x33, 0xCC, 0x11, 0x22, 0x33, 0x04, l2_trig, r2_trig, 0x0A)
    testing.expect_value(t, len(bt_out), 78)
    testing.expect_value(t, bt_out[0], b.DUALSENSE_REPORT_ID_BT_OUTPUT)
    testing.expect_value(t, bt_out[1], u8((0x0A << 4) | 0x02))
    testing.expect_value(t, bt_out[2], u8(0x02))
    testing.expect_value(t, bt_out[3], u8(0x0F)) // valid0: rumble(0x03) | r2(0x04) | l2(0x08)
    testing.expect_value(t, bt_out[4], u8(0x14)) // valid1: led(0x04) | player_leds(0x10)
    testing.expect_value(t, bt_out[5], u8(0x33)) // weak
    testing.expect_value(t, bt_out[6], u8(0xCC)) // strong
    for i in 0 ..< 11 {
        testing.expect_value(t, bt_out[13 + i], r2_trig[i])
        testing.expect_value(t, bt_out[24 + i], l2_trig[i])
    }
    testing.expect_value(t, bt_out[46], u8(0x04)) // player_leds
    testing.expect_value(t, bt_out[47], u8(0x11)) // led_r
    testing.expect_value(t, bt_out[48], u8(0x22)) // led_g
    testing.expect_value(t, bt_out[49], u8(0x33)) // led_b
    testing.expect_value(t, xh_get_u32_le(bt_out[:], 74), b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, bt_out[:74]))

    // 5. DualSense USB output report: 5-arg default behavior
    usb_default := b.build_dualsense_usb_output_report(0x44, 0x88, 0xAA, 0xBB, 0xCC)
    testing.expect_value(t, len(usb_default), 48)
    testing.expect_value(t, usb_default[0], b.DUALSENSE_REPORT_ID_USB_OUTPUT)
    testing.expect_value(t, usb_default[1], u8(0x03)) // valid0: rumble only
    testing.expect_value(t, usb_default[2], u8(0x04)) // valid1: RGB LED only
    testing.expect_value(t, usb_default[3], u8(0x44)) // weak
    testing.expect_value(t, usb_default[4], u8(0x88)) // strong
    testing.expect_value(t, usb_default[44], u8(0x00)) // player_leds unset
    testing.expect_value(t, usb_default[45], u8(0xAA))
    testing.expect_value(t, usb_default[46], u8(0xBB))
    testing.expect_value(t, usb_default[47], u8(0xCC))
    for i in 0 ..< 11 {
        testing.expect_value(t, usb_default[11 + i], u8(0))
        testing.expect_value(t, usb_default[22 + i], u8(0))
    }

    // 6. DualSense USB output report: optional player_leds & adaptive triggers
    usb_ext := b.build_dualsense_usb_output_report(0x55, 0x99, 0x10, 0x20, 0x30, 0x15, l2_trig, r2_trig)
    testing.expect_value(t, usb_ext[0], b.DUALSENSE_REPORT_ID_USB_OUTPUT)
    testing.expect_value(t, usb_ext[1], u8(0x0F)) // valid0: rumble + r2 + l2
    testing.expect_value(t, usb_ext[2], u8(0x14)) // valid1: RGB LED + player_leds
    testing.expect_value(t, usb_ext[3], u8(0x55))
    testing.expect_value(t, usb_ext[4], u8(0x99))
    for i in 0 ..< 11 {
        testing.expect_value(t, usb_ext[11 + i], r2_trig[i])
        testing.expect_value(t, usb_ext[22 + i], l2_trig[i])
    }
    testing.expect_value(t, usb_ext[44], u8(0x15))
    testing.expect_value(t, usb_ext[45], u8(0x10))
    testing.expect_value(t, usb_ext[46], u8(0x20))
    testing.expect_value(t, usb_ext[47], u8(0x30))
}

@(test)
test_generic_hid_descriptor_and_report_parsing :: proc(t: ^testing.T) {
    // Realistic Gamepad HID descriptor with Report ID 0x01:
    //   X, Y: signed 16-bit (-32768..32767)
    //   Z, Rz: unsigned 8-bit (0..255)
    //   Hat Switch (0x39): 4-bit (0..7)
    //   4-bit constant padding
    //   32 buttons (Usage Page 0x09, Usage 1..32, 1-bit each)
    gamepad_desc := []u8{
        0x05, 0x01,       // Usage Page (Generic Desktop)
        0x09, 0x05,       // Usage (Gamepad)
        0xA1, 0x01,       // Collection (Application)
        0x85, 0x01,       //   Report ID (1)
        0x09, 0x30,       //   Usage (X)
        0x09, 0x31,       //   Usage (Y)
        0x16, 0x00, 0x80, //   Logical Minimum (-32768)
        0x26, 0xFF, 0x7F, //   Logical Maximum (32767)
        0x75, 0x10,       //   Report Size (16)
        0x95, 0x02,       //   Report Count (2)
        0x81, 0x02,       //   Input (Data, Var, Abs)
        0x09, 0x32,       //   Usage (Z)
        0x09, 0x35,       //   Usage (Rz)
        0x15, 0x00,       //   Logical Minimum (0)
        0x26, 0xFF, 0x00, //   Logical Maximum (255)
        0x75, 0x08,       //   Report Size (8)
        0x95, 0x02,       //   Report Count (2)
        0x81, 0x02,       //   Input (Data, Var, Abs)
        0x09, 0x39,       //   Usage (Hat switch)
        0x15, 0x00,       //   Logical Minimum (0)
        0x25, 0x07,       //   Logical Maximum (7)
        0x75, 0x04,       //   Report Size (4)
        0x95, 0x01,       //   Report Count (1)
        0x81, 0x02,       //   Input (Data, Var, Abs)
        0x75, 0x04,       //   Report Size (4)
        0x95, 0x01,       //   Report Count (1)
        0x81, 0x03,       //   Input (Const, Var, Abs) -- padding
        0x05, 0x09,       //   Usage Page (Button)
        0x19, 0x01,       //   Usage Minimum (1)
        0x29, 0x20,       //   Usage Maximum (32)
        0x15, 0x00,       //   Logical Minimum (0)
        0x25, 0x01,       //   Logical Maximum (1)
        0x75, 0x01,       //   Report Size (1)
        0x95, 0x20,       //   Report Count (32)
        0x81, 0x02,       //   Input (Data, Var, Abs)
        0xC0,             // End Collection
    }

    kbd_desc := []u8{
        0x05, 0x01, // Usage Page (Generic Desktop)
        0x09, 0x06, // Usage (Keyboard)
        0xA1, 0x01, // Collection (Application)
        0xC0,       // End Collection
    }

    vendor_desc := []u8{
        0x06, 0x00, 0xFF, // Usage Page (Vendor Defined 0xFF00)
        0x09, 0x01,       // Usage (1)
        0xA1, 0x01,       // Collection (Application)
        0xC0,             // End Collection
    }

    testing.expect(t, b.generic_hid_descriptor_is_gamepad(gamepad_desc))
    testing.expect(t, !b.generic_hid_descriptor_is_gamepad(kbd_desc))
    testing.expect(t, !b.generic_hid_descriptor_is_gamepad(vendor_desc))

    layout: b.Generic_HID_Layout
    testing.expect(t, b.parse_hid_report_descriptor(gamepad_desc, &layout))
    testing.expect(t, layout.has_report_id)
    testing.expect_value(t, layout.axis_count, u8(4))
    testing.expect_value(t, layout.hat_count, u8(1))
    testing.expect_value(t, layout.button_count, u8(32))

    // Construct sample report:
    //   [0]     = 0x01 (Report ID)
    //   [1..3]  = X = +32767
    //   [3..5]  = Y = -32768
    //   [5]     = Z = 128
    //   [6]     = Rz = 255
    //   [7]     = low nibble Hat=2 (E -> 9000), high nibble padding=0xF
    //   [8..12] = 32 buttons: press indices 0, 1, 13, 31
    report: [12]u8
    report[0] = 0x01
    xh_put_i16_le(report[:], 1, 32767)
    xh_put_i16_le(report[:], 3, -32768)
    report[5] = 128
    report[6] = 255
    report[7] = 0xF2 // Hat=2 (E), padding=0xF
    btn_bits := u32(1 << 0) | u32(1 << 1) | u32(1 << 13) | u32(1 << 31)
    xh_put_u32_le(report[:], 8, btn_bits)

    st: b.DualShock_State
    testing.expect(t, b.parse_generic_hid_report(&layout, report[:], &st))
    testing.expect_value(t, st.model, b.Controller_Model.GenericHID)
    testing.expect(t, st.has_generic_layout)
    testing.expect_value(t, st.num_buttons, u8(32))

    testing.expect(t, st.generic_axis_present[int(b.HID_Axis_Slot.X)])
    testing.expect(t, st.generic_axis_present[int(b.HID_Axis_Slot.Y)])
    testing.expect(t, st.generic_axis_present[int(b.HID_Axis_Slot.Z)])
    testing.expect(t, st.generic_axis_present[int(b.HID_Axis_Slot.Rz)])
    testing.expect(t, !st.generic_axis_present[int(b.HID_Axis_Slot.Rx)])
    testing.expect(t, !st.generic_axis_present[int(b.HID_Axis_Slot.Ry)])
    testing.expect(t, !st.generic_axis_present[int(b.HID_Axis_Slot.Slider0)])
    testing.expect(t, !st.generic_axis_present[int(b.HID_Axis_Slot.Slider1)])

    testing.expect_value(t, st.generic_axes[int(b.HID_Axis_Slot.X)], i32(65535))
    testing.expect_value(t, st.generic_axes[int(b.HID_Axis_Slot.Y)], i32(0))
    testing.expect(t, st.generic_axes[int(b.HID_Axis_Slot.Z)] >= 32700 && st.generic_axes[int(b.HID_Axis_Slot.Z)] <= 33000)
    testing.expect_value(t, st.generic_axes[int(b.HID_Axis_Slot.Rz)], i32(65535))

    testing.expect_value(t, st.left_x, u8(255))
    testing.expect_value(t, st.left_y, u8(0))
    testing.expect_value(t, st.l2_trigger, u8(128))
    testing.expect_value(t, st.r2_trigger, u8(255))

    testing.expect_value(t, st.povs[0], u32(9000))
    testing.expect_value(t, st.dpad_hat, u8(2))

    for i in 0 ..< 32 {
        expected := u8(0x80) if (i == 0 || i == 1 || i == 13 || i == 31) else u8(0x00)
        testing.expect_value(t, st.extra_buttons[i], expected)
    }
    for i in 0 ..< 14 {
        testing.expect_value(t, st.buttons[i], st.extra_buttons[i])
    }

    // Centered hat value (8 > logical_max 7) produces centered POV
    report[7] = 0xF8
    testing.expect(t, b.parse_generic_hid_report(&layout, report[:], &st))
    testing.expect_value(t, st.povs[0], u32(0xFFFFFFFF))
    testing.expect_value(t, st.dpad_hat, u8(8))

    // Descriptor WITHOUT Report ID: verify padding bits are skipped accurately
    no_rid_desc := []u8{
        0x05, 0x01, // Usage Page (Generic Desktop)
        0x09, 0x04, // Usage (Joystick)
        0xA1, 0x01, // Collection (Application)
        0x09, 0x30, //   Usage (X)
        0x09, 0x31, //   Usage (Y)
        0x15, 0x81, //   Logical Minimum (-127)
        0x25, 0x7F, //   Logical Maximum (127)
        0x75, 0x08, //   Report Size (8)
        0x95, 0x02, //   Report Count (2)
        0x81, 0x02, //   Input (Data, Var, Abs)
        0x75, 0x03, //   Report Size (3)
        0x95, 0x01, //   Report Count (1)
        0x81, 0x03, //   Input (Const, Var, Abs) -- 3 padding bits
        0x05, 0x09, //   Usage Page (Button)
        0x19, 0x01, //   Usage Minimum (1)
        0x29, 0x05, //   Usage Maximum (5)
        0x15, 0x00, //   Logical Minimum (0)
        0x25, 0x01, //   Logical Maximum (1)
        0x75, 0x01, //   Report Size (1)
        0x95, 0x05, //   Report Count (5)
        0x81, 0x02, //   Input (Data, Var, Abs)
        0xC0,       // End Collection
    }

    testing.expect(t, b.generic_hid_descriptor_is_gamepad(no_rid_desc))
    no_rid_layout: b.Generic_HID_Layout
    testing.expect(t, b.parse_hid_report_descriptor(no_rid_desc, &no_rid_layout))
    testing.expect(t, !no_rid_layout.has_report_id)
    testing.expect_value(t, no_rid_layout.axis_count, u8(2))
    testing.expect_value(t, no_rid_layout.button_count, u8(5))

    // Byte 0: X=-127 (0x81), Byte 1: Y=+127 (0x7F),
    // Byte 2: padding bits 0..2 = 0b111 (ignored), buttons 1..5 in bits 3..7 (press btn 0 & btn 4)
    no_rid_report := [3]u8{
        0x81,
        0x7F,
        0b1000_1111, // bits 0..2 padding (1s), bit 3 (btn 0) = 1, bits 4..6 (btn 1..3) = 0, bit 7 (btn 4) = 1
    }
    no_rid_st: b.DualShock_State
    testing.expect(t, b.parse_generic_hid_report(&no_rid_layout, no_rid_report[:], &no_rid_st))
    testing.expect_value(t, no_rid_st.model, b.Controller_Model.GenericHID)
    testing.expect_value(t, no_rid_st.generic_axes[int(b.HID_Axis_Slot.X)], i32(0))
    testing.expect_value(t, no_rid_st.generic_axes[int(b.HID_Axis_Slot.Y)], i32(65535))
    testing.expect_value(t, no_rid_st.left_x, u8(0))
    testing.expect_value(t, no_rid_st.left_y, u8(255))
    testing.expect_value(t, no_rid_st.num_buttons, u8(5))
    testing.expect_value(t, no_rid_st.extra_buttons[0], u8(0x80))
    testing.expect_value(t, no_rid_st.extra_buttons[1], u8(0x00))
    testing.expect_value(t, no_rid_st.extra_buttons[2], u8(0x00))
    testing.expect_value(t, no_rid_st.extra_buttons[3], u8(0x00))
    testing.expect_value(t, no_rid_st.extra_buttons[4], u8(0x80))

    // All padding bits set, all button bits cleared -> no buttons reported pressed
    no_rid_report[2] = 0b0000_0111
    testing.expect(t, b.parse_generic_hid_report(&no_rid_layout, no_rid_report[:], &no_rid_st))
    for i in 0 ..< 5 {
        testing.expect_value(t, no_rid_st.extra_buttons[i], u8(0x00))
    }
}

@(test)
test_xinput_keystroke_queue_and_thresholds :: proc(t: ^testing.T) {
    defer di.xinput_reset_for_tests()
    di.xinput_reset_for_tests()

    // Values at/below thresholds should not emit keystrokes.
    below: [64]u8
    below[0] = b.DS4_REPORT_ID_USB_INPUT
    below[1] = 158 // (158 - 128) * 256 = 7680 <= XINPUT_GAMEPAD_LEFT_THUMB_DEADZONE (7849)
    below[2] = 128
    below[3] = 128
    below[4] = 128
    below[5] = 8 // neutral d-pad
    below[8] = u8(di.XINPUT_GAMEPAD_TRIGGER_THRESHOLD) // equal, not strictly greater
    testing.expect(t, di.xinput_inject_ds4_report(0, below[:]))

    ks: di.XINPUT_KEYSTROKE
    testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_EMPTY)

    // Inject active DS4 report: Cross (A), D-Pad Up, L2 > threshold, Left Stick X > deadzone.
    active: [64]u8
    active[0] = b.DS4_REPORT_ID_USB_INPUT
    active[1] = 200 // (200 - 128) * 256 = 18432 > 7849
    active[2] = 128
    active[3] = 128
    active[4] = 128
    active[5] = 0x20 | 0 // Cross (A) + D-Pad Up (0)
    active[8] = 120      // > 30
    testing.expect(t, di.xinput_inject_ds4_report(0, active[:]))

    expected_vks := [4]di.WORD{
        di.VK_PAD_A,
        di.VK_PAD_DPAD_UP,
        di.VK_PAD_LTRIGGER,
        di.VK_PAD_LTHUMB_RIGHT,
    }
    for exp_vk in expected_vks {
        testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_SUCCESS)
        testing.expect_value(t, ks.VirtualKey, exp_vk)
        testing.expect_value(t, ks.Flags, di.XINPUT_KEYSTROKE_KEYDOWN)
        testing.expect_value(t, ks.UserIndex, di.BYTE(0))
    }
    testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_EMPTY)

    // Inject neutral release report and verify KEYUP events.
    neutral: [64]u8
    neutral[0] = b.DS4_REPORT_ID_USB_INPUT
    neutral[1] = 128
    neutral[2] = 128
    neutral[3] = 128
    neutral[4] = 128
    neutral[5] = 8
    testing.expect(t, di.xinput_inject_ds4_report(0, neutral[:]))

    for exp_vk in expected_vks {
        testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_SUCCESS)
        testing.expect_value(t, ks.VirtualKey, exp_vk)
        testing.expect_value(t, ks.Flags, di.XINPUT_KEYSTROKE_KEYUP)
        testing.expect_value(t, ks.UserIndex, di.BYTE(0))
    }
    testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_EMPTY)

    // Verify XUSER_INDEX_ANY polls across slots.
    slot1: [64]u8
    slot1[0] = b.DS4_REPORT_ID_USB_INPUT
    slot1[1] = 128
    slot1[2] = 128
    slot1[3] = 128
    slot1[4] = 128
    slot1[5] = 0x40 | 8 // Circle (B)
    testing.expect(t, di.xinput_inject_ds4_report(1, slot1[:]))

    testing.expect_value(t, di.XInputGetKeystroke(di.XUSER_INDEX_ANY, 0, &ks), di.ERROR_SUCCESS)
    testing.expect_value(t, ks.UserIndex, di.BYTE(1))
    testing.expect_value(t, ks.VirtualKey, di.VK_PAD_B)
    testing.expect_value(t, ks.Flags, di.XINPUT_KEYSTROKE_KEYDOWN)
    testing.expect_value(t, di.XInputGetKeystroke(di.XUSER_INDEX_ANY, 0, &ks), di.ERROR_EMPTY)
}

@(test)
test_xinput_guide_wait_cancel_and_power_off :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)
    defer di.xinput_reset_for_tests()
    b.set_test_gamepad_enumerator(xh_enum_empty)
    di.xinput_reset_for_tests()

    neutral: [64]u8
    neutral[0] = b.DS4_REPORT_ID_USB_INPUT
    neutral[1] = 128
    neutral[2] = 128
    neutral[3] = 128
    neutral[4] = 128
    neutral[5] = 8
    testing.expect(t, di.xinput_inject_ds4_report(0, neutral[:]))

    // Non-blocking check before PS pressed -> ERROR_EMPTY
    testing.expect_value(t, di.XInputWaitForGuideButton(0, 1, nil), di.ERROR_EMPTY)

    // Inject PS button rising edge -> non-blocking check returns ERROR_SUCCESS
    ps_down := neutral
    ps_down[7] = 0x01
    testing.expect(t, di.xinput_inject_ds4_report(0, ps_down[:]))
    testing.expect_value(t, di.XInputWaitForGuideButton(0, 1, nil), di.ERROR_SUCCESS)

    // Subsequent check is empty (flag consumed) and holding PS does not re-trigger
    testing.expect_value(t, di.XInputWaitForGuideButton(0, 1, nil), di.ERROR_EMPTY)
    testing.expect(t, di.xinput_inject_ds4_report(0, ps_down[:]))
    testing.expect_value(t, di.XInputWaitForGuideButton(0, 1, nil), di.ERROR_EMPTY)

    // Cancel returns ERROR_SUCCESS and ensures blocking wait returns without hanging
    testing.expect_value(t, di.XInputCancelGuideButtonWait(0), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputWaitForGuideButton(0, 0, nil), di.ERROR_SUCCESS)

    // Power off zeroes rumble and disconnects slot
    vib := di.XINPUT_VIBRATION{wLeftMotorSpeed = 0xFFFF, wRightMotorSpeed = 0x8000}
    testing.expect_value(t, di.XInputSetState(0, &vib), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputPowerOffController(0), di.ERROR_SUCCESS)

    st: di.XINPUT_STATE
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_DEVICE_NOT_CONNECTED)
    testing.expect_value(t, di.XInputPowerOffController(0), di.ERROR_DEVICE_NOT_CONNECTED)
}

@(test)
test_xinput_bus_info_caps_ex_and_headset_audio :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)
    defer di.xinput_reset_for_tests()
    b.set_test_gamepad_enumerator(xh_enum_empty)
    di.xinput_reset_for_tests()

    // DS4 USB report with headphones (0x20) + microphone (0x40) + USB (0x10)
    ds4: [64]u8
    ds4[0]  = b.DS4_REPORT_ID_USB_INPUT
    ds4[1]  = 128
    ds4[2]  = 128
    ds4[3]  = 128
    ds4[4]  = 128
    ds4[5]  = 8
    ds4[30] = 7 | 0x10 | 0x20 | 0x40
    testing.expect(t, di.xinput_inject_ds4_report(0, ds4[:]))

    // Base bus info (USB = 1)
    bus: di.XINPUT_BUSINFO
    testing.expect_value(t, di.XInputGetBaseBusInformation(0, &bus), di.ERROR_SUCCESS)
    testing.expect_value(t, bus.VendorId, b.SONY_VENDOR_ID)
    testing.expect_value(t, bus.ProductId, b.DS4_PID_V2)
    testing.expect_value(t, bus.BusType, di.BYTE(1))

    // Extended capabilities
    caps_ex: di.XINPUT_CAPABILITIES_EX
    testing.expect_value(t, di.XInputGetCapabilitiesEx(1, 0, 0, &caps_ex), di.ERROR_SUCCESS)
    testing.expect_value(t, caps_ex.Capabilities.Type, di.XINPUT_DEVTYPE_GAMEPAD)
    testing.expect_value(t, caps_ex.Capabilities.SubType, di.XINPUT_DEVSUBTYPE_GAMEPAD)
    testing.expect_value(t, caps_ex.Capabilities.Flags, di.XINPUT_CAPS_FFB_SUPPORTED)
    testing.expect_value(t, caps_ex.VendorId, b.SONY_VENDOR_ID)
    testing.expect_value(t, caps_ex.ProductId, b.DS4_PID_V2)
    testing.expect_value(t, caps_ex.RevisionId, di.WORD(0x0100))

    // Headset battery present -> WIRED / FULL
    batt: di.XINPUT_BATTERY_INFORMATION
    testing.expect_value(t, di.XInputGetBatteryInformation(0, di.BATTERY_DEVTYPE_HEADSET, &batt), di.ERROR_SUCCESS)
    testing.expect_value(t, batt.BatteryType, di.BATTERY_TYPE_WIRED)
    testing.expect_value(t, batt.BatteryLevel, di.BATTERY_LEVEL_FULL)

    // DSound audio device GUIDs non-zero and distinct
    render_guid: di.GUID
    capture_guid: di.GUID
    testing.expect_value(t, di.XInputGetDSoundAudioDeviceGuids(0, &render_guid, &capture_guid), di.ERROR_SUCCESS)
    zero_guid: di.GUID
    testing.expect(t, render_guid != zero_guid)
    testing.expect(t, capture_guid != zero_guid)
    testing.expect(t, render_guid != capture_guid)

    // Audio device IDs: insufficient buffer reports required counts
    render_buf: [64]di.WCHAR
    capture_buf: [64]di.WCHAR
    r_cnt := di.UINT(2)
    c_cnt := di.UINT(2)
    testing.expect_value(
        t,
        di.XInputGetAudioDeviceIds(0, raw_data(render_buf[:]), &r_cnt, raw_data(capture_buf[:]), &c_cnt),
        di.ERROR_INSUFFICIENT_BUFFER,
    )
    testing.expect(t, r_cnt > 2)
    testing.expect(t, c_cnt > 2)
    testing.expect(t, int(r_cnt) <= len(render_buf))
    testing.expect(t, int(c_cnt) <= len(capture_buf))

    // Audio device IDs: sufficient buffer succeeds with non-empty null-terminated UTF-16 strings
    testing.expect_value(
        t,
        di.XInputGetAudioDeviceIds(0, raw_data(render_buf[:]), &r_cnt, raw_data(capture_buf[:]), &c_cnt),
        di.ERROR_SUCCESS,
    )
    testing.expect(t, r_cnt > 1 && render_buf[0] != 0 && render_buf[r_cnt - 1] == 0)
    testing.expect(t, c_cnt > 1 && capture_buf[0] != 0 && capture_buf[c_cnt - 1] == 0)

    // Without headset bits -> disconnected battery, zero GUIDs, zero counts
    ds4[30] = 7 | 0x10
    testing.expect(t, di.xinput_inject_ds4_report(0, ds4[:]))
    testing.expect_value(t, di.XInputGetBatteryInformation(0, di.BATTERY_DEVTYPE_HEADSET, &batt), di.ERROR_SUCCESS)
    testing.expect_value(t, batt.BatteryType, di.BATTERY_TYPE_DISCONNECTED)
    testing.expect_value(t, batt.BatteryLevel, di.BATTERY_LEVEL_EMPTY)

    testing.expect_value(t, di.XInputGetDSoundAudioDeviceGuids(0, &render_guid, &capture_guid), di.ERROR_SUCCESS)
    testing.expect_value(t, render_guid, zero_guid)
    testing.expect_value(t, capture_guid, zero_guid)

    r_cnt = di.UINT(len(render_buf))
    c_cnt = di.UINT(len(capture_buf))
    testing.expect_value(
        t,
        di.XInputGetAudioDeviceIds(0, raw_data(render_buf[:]), &r_cnt, raw_data(capture_buf[:]), &c_cnt),
        di.ERROR_SUCCESS,
    )
    testing.expect_value(t, r_cnt, di.UINT(0))
    testing.expect_value(t, c_cnt, di.UINT(0))

    // DualSense BT 0x31 report via xinput_inject_dualsense_report -> XInputSetState produces 78-byte 0x31 report with valid CRC-32
    ds5_bt: [78]u8
    ds5_bt[0] = b.DUALSENSE_REPORT_ID_BT_INPUT // 0x31
    ds5_bt[1] = 0x02
    ds5_bt[2] = 128
    ds5_bt[3] = 128
    ds5_bt[4] = 128
    ds5_bt[5] = 128
    ds5_bt[9] = 8 // neutral d-pad
    xh_put_u32_le(ds5_bt[:], 74, b.ds4_crc32(b.DS4_CRC_SEED_BT_INPUT, ds5_bt[:74]))
    testing.expect(t, di.xinput_inject_dualsense_report(1, ds5_bt[:]))

    ds5_bus: di.XINPUT_BUSINFO
    testing.expect_value(t, di.XInputGetBaseBusInformation(1, &ds5_bus), di.ERROR_SUCCESS)
    testing.expect_value(t, ds5_bus.VendorId, b.SONY_VENDOR_ID)
    testing.expect_value(t, ds5_bus.ProductId, b.DUALSENSE_PID)
    testing.expect_value(t, ds5_bus.BusType, di.BYTE(2)) // Bluetooth

    vib := di.XINPUT_VIBRATION{wLeftMotorSpeed = 0xBC00, wRightMotorSpeed = 0x4500}
    testing.expect_value(t, di.XInputSetState(1, &vib), di.ERROR_SUCCESS)
    out := di.xinput_get_last_output_report(1)
    testing.expect_value(t, len(out), 78)
    testing.expect_value(t, out[0], u8(0x31))
    testing.expect_value(t, out[5], u8(0x45)) // weak/right
    testing.expect_value(t, out[6], u8(0xBC)) // strong/left
    testing.expect_value(t, xh_get_u32_le(out, 74), b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, out[:74]))
}

@(private = "file")
g_merge_test_pads: [2]b.Platform_Device_Desc

@(private = "file")
merge_test_enum :: proc(allocator := context.temp_allocator) -> []b.Platform_Device_Desc {
    out := make([]b.Platform_Device_Desc, len(g_merge_test_pads), allocator)
    copy(out, g_merge_test_pads[:])
    return out
}

@(test)
test_xinput_merges_real_xbox_and_sony_slots :: proc(t: ^testing.T) {
    di.xinput_shutdown()
    defer {
        b.set_test_gamepad_enumerator(nil)
        di.xinput_shutdown()
    }

    g_merge_test_pads = {
        {
            kind      = .Gamepad,
            model     = .DualShock4,
            transport = .USB,
            vid       = b.SONY_VENDOR_ID,
            pid       = b.DS4_PID_V2,
            name      = "DualShock 4",
            path      = "mock://ds4-usb-0",
        },
        {
            kind      = .Gamepad,
            model     = .DualSense,
            transport = .Bluetooth,
            vid       = b.SONY_VENDOR_ID,
            pid       = b.DUALSENSE_PID,
            name      = "DualSense",
            path      = "mock://ds5-bt-1",
        },
    }
    b.set_test_gamepad_enumerator(merge_test_enum)

    // Simulate real System32 Xbox controllers occupying slots 0 and 2 (mask = 0b0101).
    di.xinput_set_test_sys_slot_mask(0b0101)

    // Trigger probe via slot 1.
    st: di.XINPUT_STATE
    testing.expect_value(t, di.XInputGetState(1, &st), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputGetState(3, &st), di.ERROR_SUCCESS)

    // Slots 0 and 2 must NOT be claimed locally (they stay reserved for real System32 Xbox pads).
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_DEVICE_NOT_CONNECTED)
    testing.expect_value(t, di.XInputGetState(2, &st), di.ERROR_DEVICE_NOT_CONNECTED)

    // Verify DS4 landed in slot 1 and DualSense landed in slot 3.
    bus1: di.XINPUT_BUSINFO
    bus3: di.XINPUT_BUSINFO
    testing.expect_value(t, di.XInputGetBaseBusInformation(1, &bus1), di.ERROR_SUCCESS)
    testing.expect_value(t, bus1.VendorId, b.SONY_VENDOR_ID)
    testing.expect_value(t, bus1.ProductId, b.DS4_PID_V2)

    testing.expect_value(t, di.XInputGetBaseBusInformation(3, &bus3), di.ERROR_SUCCESS)
    testing.expect_value(t, bus3.VendorId, b.SONY_VENDOR_ID)
    testing.expect_value(t, bus3.ProductId, b.DUALSENSE_PID)
}

@(test)
test_dinput8_system_proxy_filters_and_dx3_sizes :: proc(t: ^testing.T) {
    // 1. Sony DS4/DualSense guidProduct (PID<<16 | VID) must be filtered from System32
    //    enumeration so they are not duplicated, while non-Sony devices pass straight through.
    ds4_prod := di.GUID{Data1 = (u32(b.DS4_PID_V2) << 16) | u32(b.SONY_VENDOR_ID)}
    ds5_prod := di.GUID{Data1 = (u32(b.DUALSENSE_PID) << 16) | u32(b.SONY_VENDOR_ID)}
    xbox_prod := di.GUID{Data1 = (u32(0x028E) << 16) | u32(0x045E)}     // Microsoft Xbox 360
    logitech_prod := di.GUID{Data1 = (u32(0xC24F) << 16) | u32(0x046D)} // Logitech G29 wheel

    testing.expect(t, di.is_sony_ds_product_guid(ds4_prod))
    testing.expect(t, di.is_sony_ds_product_guid(ds5_prod))
    testing.expect(t, !di.is_sony_ds_product_guid(xbox_prod))
    testing.expect(t, !di.is_sony_ds_product_guid(logitech_prod))

    // 2. Native instance GUID routing: DS4/DS5 go to dxinput; Keyboard/Mouse/arbitrary GUIDs
    //    route to System32 dinput8.dll when available on Windows.
    testing.expect(t, di.is_native_sony_instance_guid(di.GUID_DualShock4))
    testing.expect(t, di.is_native_sony_instance_guid(di.GUID_DualSense))
    testing.expect(t, !di.is_native_sony_instance_guid(di.GUID_SysKeyboard))
    testing.expect(t, !di.is_native_sony_instance_guid(di.GUID_SysMouse))
    testing.expect(t, !di.is_native_sony_instance_guid(logitech_prod))

    // 3. Legacy DirectX 3 dwSize structs (DIDEVCAPS_DX3=24, DIDEVICEINSTANCE_DX3A=560,
    //    DIDEVICEOBJECTINSTANCE_DX3A=292) must be accepted cleanly without overflow.
    raw_di: di.LPVOID
    iid := di.IID_IDirectInput8A
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw_di, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw_di
    defer _ = di8.lpVtbl.Release(di8)

    dev: ^di.IDirectInputDevice8A
    g := di.GUID_DualShock4
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &g, &dev, nil), di.DI_OK)
    defer _ = dev.lpVtbl.Release(dev)

    caps_dx3: di.DIDEVCAPS
    caps_dx3.dwSize = di.DIDEVCAPS_DX3_SIZE
    testing.expect_value(t, dev.lpVtbl.GetCapabilities(dev, &caps_dx3), di.DI_OK)
    testing.expect_value(t, caps_dx3.dwSize, di.DIDEVCAPS_DX3_SIZE)

    inst_dx3: di.DIDEVICEINSTANCEA
    inst_dx3.dwSize = di.DIDEVICEINSTANCE_DX3A_SIZE
    testing.expect_value(t, dev.lpVtbl.GetDeviceInfo(dev, &inst_dx3), di.DI_OK)
    testing.expect_value(t, inst_dx3.dwSize, di.DIDEVICEINSTANCE_DX3A_SIZE)

    obj_dx3: di.DIDEVICEOBJECTINSTANCEA
    obj_dx3.dwSize = di.DIDEVICEOBJECTINSTANCE_DX3A_SIZE
    testing.expect_value(t, dev.lpVtbl.GetObjectInfo(dev, &obj_dx3, 0, di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, obj_dx3.dwSize, di.DIDEVICEOBJECTINSTANCE_DX3A_SIZE)
}

