package dinput8_tests

import "base:runtime"
import "core:testing"
import di "dinput8:dinput8"
import b  "dinput8:backend"

@(test)
test_vtable_slot_counts :: proc(t: ^testing.T) {
    ptr_sz := size_of(rawptr)
    testing.expect_value(t, size_of(di.IUnknown_VTable),             3  * ptr_sz)
    testing.expect_value(t, size_of(di.IClassFactory_VTable),        5  * ptr_sz)
    testing.expect_value(t, size_of(di.IDirectInput8A_VTable),       11 * ptr_sz)
    testing.expect_value(t, size_of(di.IDirectInput8W_VTable),       11 * ptr_sz)
    testing.expect_value(t, size_of(di.IDirectInputDevice8A_VTable), 32 * ptr_sz)
    testing.expect_value(t, size_of(di.IDirectInputDevice8W_VTable), 32 * ptr_sz)
    testing.expect_value(t, size_of(di.IDirectInputEffect_VTable),   13 * ptr_sz)
}

@(test)
test_struct_sizes :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(di.GUID),         16)
    testing.expect_value(t, size_of(di.DIMOUSESTATE), 16)
    testing.expect_value(t, size_of(di.DIMOUSESTATE2), 20)
    testing.expect_value(t, size_of(di.DIJOYSTATE),   80)
    testing.expect_value(t, size_of(di.DIJOYSTATE2),  272)
    testing.expect_value(t, size_of(di.DIPROPHEADER), 16)
    testing.expect_value(t, size_of(di.DIPROPDWORD),  20)
    testing.expect_value(t, size_of(di.DIPROPRANGE),  24)
    testing.expect_value(t, size_of(di.DIDEVCAPS),    44)
}

Enum_Ctx :: struct {
    count:     int,
    saw_kbd:   bool,
    saw_mouse: bool,
    saw_ds4:   bool,
    saw_ds5:   bool,
}

enum_cb_a :: proc "stdcall" (lpddi: ^di.DIDEVICEINSTANCEA, pvRef: di.LPVOID) -> di.BOOL {
    ctx := cast(^Enum_Ctx)pvRef
    ctx.count += 1
    if lpddi.guidInstance == di.GUID_SysKeyboard { ctx.saw_kbd = true }
    if lpddi.guidInstance == di.GUID_SysMouse    { ctx.saw_mouse = true }
    if lpddi.guidInstance == di.GUID_DualShock4  { ctx.saw_ds4 = true }
    if lpddi.guidInstance == di.GUID_DualSense   { ctx.saw_ds5 = true }
    return di.DIENUM_CONTINUE
}

enum_obj_cb_a :: proc "stdcall" (lpddoi: ^di.DIDEVICEOBJECTINSTANCEA, pvRef: di.LPVOID) -> di.BOOL {
    cnt := cast(^int)pvRef
    cnt^ += 1
    return di.DIENUM_CONTINUE
}

@(test)
test_class_factory_and_unicode_qi :: proc(t: ^testing.T) {
    clsid := di.CLSID_DirectInput8
    iid_cf := di.IID_IClassFactory
    raw_cf: di.LPVOID
    hr := di.DllGetClassObject(&clsid, &iid_cf, &raw_cf)
    testing.expect_value(t, hr, di.S_OK)
    testing.expect(t, raw_cf != nil)

    cf := cast(^di.IClassFactory)raw_cf
    iid_w := di.IID_IDirectInput8W
    raw_w: di.LPVOID
    hr = cf.lpVtbl.CreateInstance(cf, nil, &iid_w, &raw_w)
    testing.expect_value(t, hr, di.S_OK)
    testing.expect(t, raw_w != nil)

    di8w := cast(^di.IDirectInput8W)raw_w
    iid_a := di.IID_IDirectInput8A
    raw_a: di.LPVOID
    hr = di8w.lpVtbl.QueryInterface(di8w, &iid_a, &raw_a)
    testing.expect_value(t, hr, di.S_OK)
    testing.expect(t, raw_a != nil)

    di8a := cast(^di.IDirectInput8A)raw_a
    testing.expect_value(t, di8a.lpVtbl.Release(di8a), di.DWORD(1))
    testing.expect_value(t, di8w.lpVtbl.Release(di8w), di.DWORD(0))
    testing.expect_value(t, cf.lpVtbl.Release(cf),     di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(),      di.S_OK)
}

@(test)
test_directinput8_lifecycle_and_keyboard :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    hr := di.DirectInput8Create(nil, 0x0700, &iid, &raw, nil)
    testing.expect_value(t, hr, di.DIERR_OLDDIRECTINPUTVERSION)

    hr = di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil)
    testing.expect_value(t, hr, di.DI_OK)
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_FALSE)

    di8 := cast(^di.IDirectInput8A)raw

    ectx: Enum_Ctx
    hr = di8.lpVtbl.EnumDevices(di8, di.DI8DEVCLASS_ALL, enum_cb_a, &ectx, di.DIEDFL_ATTACHEDONLY)
    testing.expect_value(t, hr, di.DI_OK)
    testing.expect_value(t, ectx.count, 2)
    testing.expect(t, ectx.saw_kbd && ectx.saw_mouse && !ectx.saw_ds4 && !ectx.saw_ds5)

    all_ctx: Enum_Ctx
    hr = di8.lpVtbl.EnumDevices(di8, di.DI8DEVCLASS_ALL, enum_cb_a, &all_ctx, di.DIEDFL_ALLDEVICES)
    testing.expect_value(t, hr, di.DI_OK)
    testing.expect_value(t, all_ctx.count, 4)
    testing.expect(t, all_ctx.saw_kbd && all_ctx.saw_mouse && all_ctx.saw_ds4 && all_ctx.saw_ds5)

    guid_kbd := di.GUID_SysKeyboard
    kbd: ^di.IDirectInputDevice8A
    hr = di8.lpVtbl.CreateDevice(di8, &guid_kbd, &kbd, nil)
    testing.expect_value(t, hr, di.DI_OK)

    prop := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
        dwData = 16,
    }
    testing.expect_value(t, kbd.lpVtbl.SetProperty(kbd, di.DIPROP_BUFFERSIZE, &prop.diph), di.DI_OK)

    keys: [256]u8
    testing.expect_value(t, kbd.lpVtbl.GetDeviceState(kbd, size_of(keys), &keys[0]), di.DIERR_NOTACQUIRED)
    testing.expect_value(t, kbd.lpVtbl.Acquire(kbd), di.DI_OK)

    di.inject_keyboard_event(kbd, di.DIK_W, true,  1000)
    di.inject_keyboard_event(kbd, di.DIK_W, false, 1050)

    testing.expect_value(t, kbd.lpVtbl.GetDeviceState(kbd, size_of(keys), &keys[0]), di.DI_OK)
    testing.expect_value(t, keys[di.DIK_W], u8(0x00))

    ev_buf: [8]di.DIDEVICEOBJECTDATA
    ev_count := di.DWORD(len(ev_buf))
    testing.expect_value(t, kbd.lpVtbl.GetDeviceData(kbd, size_of(di.DIDEVICEOBJECTDATA), &ev_buf[0], &ev_count, di.DIGDD_PEEK), di.DI_OK)
    testing.expect_value(t, ev_count, di.DWORD(2))
    testing.expect_value(t, ev_buf[0].dwOfs,  di.DWORD(di.DIK_W))
    testing.expect_value(t, ev_buf[0].dwData, di.DWORD(0x80))
    testing.expect_value(t, ev_buf[1].dwData, di.DWORD(0x00))

    ev_count = len(ev_buf)
    testing.expect_value(t, kbd.lpVtbl.GetDeviceData(kbd, size_of(di.DIDEVICEOBJECTDATA), &ev_buf[0], &ev_count, 0), di.DI_OK)
    testing.expect_value(t, ev_count, di.DWORD(2))

    ev_count = len(ev_buf)
    testing.expect_value(t, kbd.lpVtbl.GetDeviceData(kbd, size_of(di.DIDEVICEOBJECTDATA), &ev_buf[0], &ev_count, 0), di.DI_OK)
    testing.expect_value(t, ev_count, di.DWORD(0))

    testing.expect_value(t, kbd.lpVtbl.Unacquire(kbd), di.DI_OK)
    testing.expect_value(t, kbd.lpVtbl.Release(kbd),   di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8),   di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(),      di.S_OK)
}

@(test)
test_dualshock4_hid_and_dinput_joystate2 :: proc(t: ^testing.T) {
    // 1. Verify DualShock 4 detection & output report encoding.
    model, ok := b.is_dualshock_device(b.SONY_VENDOR_ID, b.DS4_PID_V2)
    testing.expect(t, ok && model == .DualShock4)

    rumble_pkt := b.build_ds4_usb_output_report(0x40, 0xC0, 0x00, 0x80, 0xFF)
    testing.expect_value(t, rumble_pkt[0], u8(0x05))
    testing.expect_value(t, rumble_pkt[4], u8(0x40)) // weak motor
    testing.expect_value(t, rumble_pkt[5], u8(0xC0)) // strong motor
    testing.expect_value(t, rumble_pkt[6], u8(0x00)) // R
    testing.expect_value(t, rumble_pkt[7], u8(0x80)) // G
    testing.expect_value(t, rumble_pkt[8], u8(0xFF)) // B

    // 2. Verify end-to-end DualShock 4 through DirectInput 8 COM API.
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    // Enumerate axes on DS4.
    obj_count := 0
    testing.expect_value(t, pad.lpVtbl.EnumObjects(pad, enum_obj_cb_a, &obj_count, di.DIDFT_ABSAXIS), di.DI_OK)
    testing.expect_value(t, obj_count, 6)

    // Set custom signed axis range [-1000, 1000].
    rng := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
        lMin = -1000,
        lMax =  1000,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_RANGE, &rng.diph), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)

    // Craft a realistic DS4 USB Input Report (0x01):
    // Left stick full right (255), up (0), D-pad East (2), Cross + L1 pressed, R2 full (255).
    report: [64]u8
    report[0]  = 0x01
    report[1]  = 255  // LX
    report[2]  = 0    // LY
    report[3]  = 128  // RX
    report[4]  = 128  // RY
    report[5]  = 0x20 | 2 // Cross (0x20) + D-pad East (2)
    report[6]  = 0x01     // L1
    report[8]  = 0        // L2 analog
    report[9]  = 255      // R2 analog
    report[30] = 0x10 | 7 // charging + battery 7

    testing.expect(t, di.inject_dualshock_report(pad, report[:]))

    js2: di.DIJOYSTATE2
    testing.expect_value(t, pad.lpVtbl.GetDeviceState(pad, size_of(js2), &js2), di.DI_OK)
    testing.expect_value(t, js2.lX,  di.LONG(1000))
    testing.expect_value(t, js2.lY,  di.LONG(-1000))
    testing.expect_value(t, js2.lRy, di.LONG(1000))
    testing.expect_value(t, js2.rgdwPOV[0], di.DWORD(9000)) // East = 90.00 deg
    testing.expect_value(t, js2.rgbButtons[b.DS_BTN_CROSS], u8(0x80))
    testing.expect_value(t, js2.rgbButtons[b.DS_BTN_L1],    u8(0x80))
    testing.expect_value(t, js2.rgbButtons[b.DS_BTN_CIRCLE], u8(0x00))

    // Verify force feedback CreateEffect generates USB (0x05) rumble packet scaled by ff_gain.
    guid_cf := di.GUID_ConstantForce
    eff: ^di.IDirectInputEffect
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &guid_cf, nil, &eff, nil), di.DI_OK)
    testing.expect(t, eff != nil)
    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)
    status: di.DWORD
    testing.expect_value(t, eff.lpVtbl.GetEffectStatus(eff, &status), di.DI_OK)
    testing.expect_value(t, status, di.DWORD(1))

    usb_out := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, len(usb_out), 32)
    testing.expect_value(t, usb_out[0], u8(b.DS4_REPORT_ID_USB_OUTPUT))
    testing.expect_value(t, usb_out[1], b.DS4_OUTPUT_FLAG_RUMBLE)
    testing.expect_value(t, usb_out[4], u8(255))
    testing.expect_value(t, usb_out[5], u8(255))

    testing.expect_value(t, eff.lpVtbl.Stop(eff), di.DI_OK)
    usb_stop := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, usb_stop[4], u8(0))
    testing.expect_value(t, usb_stop[5], u8(0))

    testing.expect_value(t, eff.lpVtbl.Release(eff), di.DWORD(0))

    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(),    di.S_OK)
}

@(private)
put_u16_le :: proc(buf: []u8, ofs: int, v: u16) {
    buf[ofs]   = u8(v & 0xFF)
    buf[ofs+1] = u8((v >> 8) & 0xFF)
}

@(private)
put_i16_le :: proc(buf: []u8, ofs: int, v: i16) {
    put_u16_le(buf, ofs, u16(v))
}

@(private)
put_u32_le :: proc(buf: []u8, ofs: int, v: u32) {
    buf[ofs]   = u8(v & 0xFF)
    buf[ofs+1] = u8((v >> 8) & 0xFF)
    buf[ofs+2] = u8((v >> 16) & 0xFF)
    buf[ofs+3] = u8((v >> 24) & 0xFF)
}

@(private)
get_u32_le :: proc(buf: []u8, ofs: int) -> u32 {
    return u32(buf[ofs]) | (u32(buf[ofs+1]) << 8) | (u32(buf[ofs+2]) << 16) | (u32(buf[ofs+3]) << 24)
}

@(private)
pack_touch_point :: proc(dst: []u8, id: u8, active: bool, x, y: u16) {
    dst[0] = (id & 0x7F) | (u8(0x00) if active else u8(0x80))
    dst[1] = u8(x & 0xFF)
    dst[2] = u8(((x >> 8) & 0x0F) | ((y & 0x0F) << 4))
    dst[3] = u8((y >> 4) & 0xFF)
}

@(test)
test_ds4_usb_full_report_imu_status_touch :: proc(t: ^testing.T) {
    // Also check USB dongle PID recognition.
    model, ok := b.is_dualshock_device(b.SONY_VENDOR_ID, b.DS4_PID_DONGLE)
    testing.expect(t, ok && model == .DualShock4)

    // Minimal 10-byte 0x01 report (emitted over BT before calibration init).
    min_rep := [10]u8{0x01, 100, 150, 200, 50, 0x40 | 4, 0x20, 0x01 | (17 << 2), 120, 240}
    st_min: b.DualShock_State
    testing.expect(t, b.parse_ds4_usb_report(min_rep[:], &st_min))
    testing.expect_value(t, st_min.left_x, u8(100))
    testing.expect_value(t, st_min.right_y, u8(50))
    testing.expect_value(t, st_min.dpad_hat, u8(4))
    testing.expect_value(t, st_min.buttons[b.DS_BTN_CIRCLE], u8(0x80))
    testing.expect_value(t, st_min.buttons[b.DS_BTN_OPTIONS], u8(0x80))
    testing.expect_value(t, st_min.buttons[b.DS_BTN_PS], u8(0x80))
    testing.expect_value(t, st_min.sequence, u8(17))
    testing.expect_value(t, st_min.l2_trigger, u8(120))
    testing.expect_value(t, st_min.r2_trigger, u8(240))

    // Full 64-byte USB 0x01 report with IMU, status flags, and 2-finger touchpad.
    rep: [64]u8
    rep[0] = b.DS4_REPORT_ID_USB_INPUT
    rep[1] = 128
    rep[2] = 128
    rep[3] = 64
    rep[4] = 192
    rep[5] = 0x80 | 8 // Triangle + neutral dpad
    rep[6] = 0x02     // R1
    rep[7] = 0x02 | (42 << 2) // Touchpad click + seq 42
    rep[8] = 33
    rep[9] = 99
    put_u16_le(rep[:], 10, 0x1234) // timestamp
    rep[12] = 29                   // temperature
    put_i16_le(rep[:], 13, -120)   // gyro pitch
    put_i16_le(rep[:], 15,  340)   // gyro yaw
    put_i16_le(rep[:], 17,  -55)   // gyro roll
    put_i16_le(rep[:], 19,  100)   // accel x
    put_i16_le(rep[:], 21, -800)   // accel y
    put_i16_le(rep[:], 23, 8192)   // accel z
    // status0 at byte 30: battery=9, usb=1 (0x10), headphones=1 (0x20), mic=1 (0x40)
    rep[30] = 9 | 0x10 | 0x20 | 0x40

    // Touchpad: 2 packets present, latest (index 1 at offset 34+9=43) should be decoded.
    rep[33] = 2
    rep[43] = 0x77 // touch_timestamp
    pack_touch_point(rep[44:48], 5, true, 1234, 678)
    pack_touch_point(rep[48:52], 6, false, 1900, 900) // invalid / lifted

    st: b.DualShock_State
    testing.expect(t, b.parse_ds4_report(rep[:], &st))
    testing.expect_value(t, st.transport, b.DS4_Transport.USB)
    testing.expect_value(t, st.sequence, u8(42))
    testing.expect_value(t, st.timestamp, u16(0x1234))
    testing.expect_value(t, st.temperature, u8(29))
    testing.expect_value(t, st.gyro, [3]i16{-120, 340, -55})
    testing.expect_value(t, st.accel, [3]i16{100, -800, 8192})
    testing.expect_value(t, st.battery, u8(9))
    testing.expect(t, st.usb_connected && st.charging && st.headphones && st.microphone)
    testing.expect_value(t, st.buttons[b.DS_BTN_TRIANGLE], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_R1], u8(0x80))
    testing.expect_value(t, st.buttons[b.DS_BTN_TOUCHPAD], u8(0x80))
    testing.expect_value(t, st.touch_timestamp, u8(0x77))
    testing.expect(t, st.touches[0].active)
    testing.expect_value(t, st.touches[0].id, u8(5))
    testing.expect_value(t, st.touches[0].x, u16(1234))
    testing.expect_value(t, st.touches[0].y, u16(678))
    testing.expect(t, !st.touches[1].active)
    testing.expect_value(t, st.touches[1].id, u8(6))
}

@(test)
test_ds4_bluetooth_input_output_and_crc :: proc(t: ^testing.T) {
    // 1. Build a valid 78-byte Bluetooth 0x11 input report.
    bt_in: [78]u8
    bt_in[0] = b.DS4_REPORT_ID_BT_INPUT
    bt_in[1] = 0xC0
    bt_in[3] = 200  // LX
    bt_in[4] = 40   // LY
    bt_in[5] = 128  // RX
    bt_in[6] = 128  // RY
    bt_in[7] = 0x10 | 0 // Square + D-pad N
    bt_in[8] = 0x10     // Share
    bt_in[9] = 0x01 | (9 << 2) // PS + seq 9
    bt_in[10] = 10      // L2
    bt_in[11] = 250     // R2
    put_u16_le(bt_in[:], 12, 0xABCD)
    bt_in[14] = 31
    put_i16_le(bt_in[:], 15, 77)
    put_i16_le(bt_in[:], 17, -88)
    put_i16_le(bt_in[:], 19, 99)
    put_i16_le(bt_in[:], 21, -1000)
    put_i16_le(bt_in[:], 23, 2000)
    put_i16_le(bt_in[:], 25, 3000)
    bt_in[32] = 5 | 0x20 // battery 5, headphones connected, not charging

    bt_in[35] = 1
    bt_in[36] = 0x21
    pack_touch_point(bt_in[37:41], 12, true, 1919, 941)

    in_crc := b.ds4_crc32(b.DS4_CRC_SEED_BT_INPUT, bt_in[:74])
    put_u32_le(bt_in[:], 74, in_crc)

    st: b.DualShock_State
    testing.expect(t, b.parse_ds4_report(bt_in[:], &st))
    testing.expect_value(t, st.transport, b.DS4_Transport.Bluetooth)
    testing.expect_value(t, st.left_x, u8(200))
    testing.expect_value(t, st.sequence, u8(9))
    testing.expect_value(t, st.timestamp, u16(0xABCD))
    testing.expect_value(t, st.gyro, [3]i16{77, -88, 99})
    testing.expect_value(t, st.accel, [3]i16{-1000, 2000, 3000})
    testing.expect_value(t, st.battery, u8(5))
    testing.expect(t, !st.usb_connected && st.headphones && !st.microphone)
    testing.expect_value(t, st.touches[0].x, u16(1919))
    testing.expect_value(t, st.touches[0].y, u16(941))

    // Corrupted byte must fail CRC-32 validation.
    bt_corrupt := bt_in
    bt_corrupt[10] ~= 0xFF
    testing.expect(t, !b.parse_ds4_bt_report(bt_corrupt[:], &st, true))

    // 2. Verify BT 0x11 output report encoding and 0xA2 CRC-32.
    bt_out := b.build_ds4_bt_output_report(0x22, 0x88, 0x11, 0x22, 0x33, 5, 10)
    testing.expect_value(t, bt_out[0], u8(0x11))
    testing.expect_value(t, bt_out[1], u8(0xC0))
    testing.expect_value(t, bt_out[3], b.DS4_OUTPUT_FLAG_RUMBLE | b.DS4_OUTPUT_FLAG_LED | b.DS4_OUTPUT_FLAG_FLASH)
    testing.expect_value(t, bt_out[6], u8(0x22))
    testing.expect_value(t, bt_out[7], u8(0x88))
    testing.expect_value(t, bt_out[8], u8(0x11))
    testing.expect_value(t, bt_out[9], u8(0x22))
    testing.expect_value(t, bt_out[10], u8(0x33))
    testing.expect_value(t, bt_out[11], u8(5))
    testing.expect_value(t, bt_out[12], u8(10))
    expected_out_crc := b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, bt_out[:74])
    testing.expect_value(t, get_u32_le(bt_out[:], 74), expected_out_crc)

    // 3. Verify BT rumble packet generation through IDirectInputEffect with ff_gain scaling.
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw
    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    gain_prop := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
        dwData = 5000, // 50% -> ~127
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_FFGAIN, &gain_prop.diph), di.DI_OK)
    testing.expect(t, di.inject_dualshock_report(pad, bt_in[:]))

    guid_cf := di.GUID_ConstantForce
    eff: ^di.IDirectInputEffect
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &guid_cf, nil, &eff, nil), di.DI_OK)
    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)

    pkt := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, len(pkt), 78)
    testing.expect_value(t, pkt[0], u8(0x11))
    testing.expect_value(t, pkt[6], u8(127))
    testing.expect_value(t, pkt[7], u8(127))
    testing.expect_value(t, get_u32_le(pkt, 74), b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, pkt[:74]))

    testing.expect_value(t, eff.lpVtbl.Stop(eff), di.DI_OK)
    stop_pkt := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, stop_pkt[6], u8(0))
    testing.expect_value(t, stop_pkt[7], u8(0))
    testing.expect_value(t, get_u32_le(stop_pkt, 74), b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, stop_pkt[:74]))

    testing.expect_value(t, eff.lpVtbl.Release(eff), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(),    di.S_OK)
}

@(test)
test_ds4_calibration_usb_and_bt :: proc(t: ^testing.T) {
    // USB 0x02 (37 bytes): pitch+, pitch-, yaw+, yaw-, roll+, roll-
    usb: [37]u8
    usb[0] = b.DS4_REPORT_ID_USB_CALIB
    put_i16_le(usb[:], 1, 1)
    put_i16_le(usb[:], 3, 2)
    put_i16_le(usb[:], 5, 3)
    put_i16_le(usb[:], 7, 1000)   // pitch+
    put_i16_le(usb[:], 9, -1001)  // pitch-
    put_i16_le(usb[:], 11, 2000)  // yaw+
    put_i16_le(usb[:], 13, -2001) // yaw-
    put_i16_le(usb[:], 15, 3000)  // roll+
    put_i16_le(usb[:], 17, -3001) // roll-
    put_i16_le(usb[:], 19, 540)   // speed+
    put_i16_le(usb[:], 21, -540)  // speed-
    put_i16_le(usb[:], 23, 8190)  // acc_x+
    put_i16_le(usb[:], 25, -8190) // acc_x-
    put_i16_le(usb[:], 27, 8191)  // acc_y+
    put_i16_le(usb[:], 29, -8191) // acc_y-
    put_i16_le(usb[:], 31, 8192)  // acc_z+
    put_i16_le(usb[:], 33, -8192) // acc_z-

    cal_usb: b.DS4_Calibration
    testing.expect(t, b.parse_ds4_calibration_usb(usb[:], &cal_usb))
    testing.expect_value(t, cal_usb.gyro_bias, [3]i16{1, 2, 3})
    testing.expect_value(t, cal_usb.gyro_plus, [3]i16{1000, 2000, 3000})
    testing.expect_value(t, cal_usb.gyro_minus, [3]i16{-1001, -2001, -3001})
    testing.expect_value(t, cal_usb.gyro_speed, [2]i16{540, -540})
    testing.expect_value(t, cal_usb.accel_plus, [3]i16{8190, 8191, 8192})
    testing.expect_value(t, cal_usb.accel_minus, [3]i16{-8190, -8191, -8192})

    // BT 0x05 (41 bytes): pitch+, yaw+, roll+, pitch-, yaw-, roll- + 0xA3 CRC-32
    bt: [41]u8
    bt[0] = b.DS4_REPORT_ID_BT_CALIB
    put_i16_le(bt[:], 1, 1)
    put_i16_le(bt[:], 3, 2)
    put_i16_le(bt[:], 5, 3)
    put_i16_le(bt[:], 7, 1000)   // pitch+
    put_i16_le(bt[:], 9, 2000)   // yaw+
    put_i16_le(bt[:], 11, 3000)  // roll+
    put_i16_le(bt[:], 13, -1001) // pitch-
    put_i16_le(bt[:], 15, -2001) // yaw-
    put_i16_le(bt[:], 17, -3001) // roll-
    put_i16_le(bt[:], 19, 540)
    put_i16_le(bt[:], 21, -540)
    put_i16_le(bt[:], 23, 8190)
    put_i16_le(bt[:], 25, -8190)
    put_i16_le(bt[:], 27, 8191)
    put_i16_le(bt[:], 29, -8191)
    put_i16_le(bt[:], 31, 8192)
    put_i16_le(bt[:], 33, -8192)
    put_u32_le(bt[:], 37, b.ds4_crc32(b.DS4_CRC_SEED_BT_FEATURE, bt[:37]))

    cal_bt: b.DS4_Calibration
    testing.expect(t, b.parse_ds4_calibration_bt(bt[:], &cal_bt))
    testing.expect_value(t, cal_bt, cal_usb)

    // Corrupted CRC must be rejected.
    bt[5] ~= 0x01
    testing.expect(t, !b.parse_ds4_calibration_bt(bt[:], &cal_bt, true))
}

enum_obj_cb_w :: proc "stdcall" (lpddoi: ^di.DIDEVICEOBJECTINSTANCEW, pvRef: di.LPVOID) -> di.BOOL {
    cnt := cast(^int)pvRef
    cnt^ += 1
    return di.DIENUM_CONTINUE
}

enum_eff_cb_a :: proc "stdcall" (pdei: ^di.DIEFFECTINFOA, pvRef: di.LPVOID) -> di.BOOL {
    cnt := cast(^int)pvRef
    cnt^ += 1
    return di.DIENUM_CONTINUE
}

@(test)
test_custom_data_format_gamepad_and_mouse :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    // Custom packed struct layout for a DS4 gamepad
    Custom_Pad :: struct #packed {
        cross_btn: u8,  // offset 0
        pov:       u32, // offset 1
        lx:        i32, // offset 5
        ly:        i32, // offset 9
        r2_btn:    u8,  // offset 13
    }

    g_x   := di.GUID_XAxis
    g_y   := di.GUID_YAxis
    g_pov := di.GUID_POV
    g_btn := di.GUID_Button

    odf := [5]di.DIOBJECTDATAFORMAT{
        {pguid = &g_btn, dwOfs = 0,  dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(b.DS_BTN_CROSS)},
        {pguid = &g_pov, dwOfs = 1,  dwType = di.DIDFT_POV | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &g_x,   dwOfs = 5,  dwType = di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &g_y,   dwOfs = 9,  dwType = di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(1)},
        {pguid = &g_btn, dwOfs = 13, dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(b.DS_BTN_R2)},
    }
    df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = size_of(Custom_Pad),
        dwNumObjs  = len(odf),
        rgodf      = &odf[0],
    }

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &df), di.DI_OK)

    rng := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
        lMin = -500,
        lMax =  500,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_RANGE, &rng.diph), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)

    rep: [64]u8
    rep[0] = 0x01
    rep[1] = 255          // LX -> +500
    rep[2] = 0            // LY -> -500
    rep[5] = 0x20 | 6     // Cross + D-pad West (27000)
    rep[6] = 0x08         // R2 digital button
    testing.expect(t, di.inject_dualshock_report(pad, rep[:]))

    cp: Custom_Pad
    testing.expect_value(t, pad.lpVtbl.GetDeviceState(pad, size_of(cp), &cp), di.DI_OK)
    testing.expect_value(t, cp.cross_btn, u8(0x80))
    testing.expect_value(t, cp.r2_btn,    u8(0x80))
    testing.expect_value(t, cp.pov,       u32(27000))
    testing.expect_value(t, cp.lx,        i32(500))
    testing.expect_value(t, cp.ly,        i32(-500))

    // Also test custom mouse data format
    Custom_Mouse :: struct #packed {
        btn0: u8,
        dx:   i32,
        dy:   i32,
    }
    modf := [3]di.DIOBJECTDATAFORMAT{
        {pguid = &g_btn, dwOfs = 0, dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &g_x,   dwOfs = 1, dwType = di.DIDFT_RELAXIS | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &g_y,   dwOfs = 5, dwType = di.DIDFT_RELAXIS | di.DIDFT_MAKEINSTANCE(1)},
    }
    mdf := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_RELAXIS,
        dwDataSize = size_of(Custom_Mouse),
        dwNumObjs  = len(modf),
        rgodf      = &modf[0],
    }
    guid_mouse := di.GUID_SysMouse
    mouse: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_mouse, &mouse, nil), di.DI_OK)
    testing.expect_value(t, mouse.lpVtbl.SetDataFormat(mouse, &mdf), di.DI_OK)
    testing.expect_value(t, mouse.lpVtbl.Acquire(mouse), di.DI_OK)
    cm: Custom_Mouse
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(cm), &cm), di.DI_OK)

    testing.expect_value(t, mouse.lpVtbl.Release(mouse), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad),     di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8),     di.DWORD(0))
}

@(test)
test_extended_props_objects_and_dieffect :: proc(t: ^testing.T) {
    iid_w := di.IID_IDirectInput8W
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_w, &raw, nil), di.DI_OK)
    di8w := cast(^di.IDirectInput8W)raw

    guid_ds4 := di.GUID_DualShock4
    padw: ^di.IDirectInputDevice8W
    testing.expect_value(t, di8w.lpVtbl.CreateDevice(di8w, &guid_ds4, &padw, nil), di.DI_OK)

    // DIPROP_VIDPID
    vidpid := di.DIPROPDWORD{diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    testing.expect_value(t, padw.lpVtbl.GetProperty(padw, di.DIPROP_VIDPID, &vidpid.diph), di.DI_OK)
    testing.expect_value(t, vidpid.dwData & 0xFFFF, di.DWORD(b.SONY_VENDOR_ID))

    // DIPROP_JOYSTICKID
    jid := di.DIPROPDWORD{diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    testing.expect_value(t, padw.lpVtbl.GetProperty(padw, di.DIPROP_JOYSTICKID, &jid.diph), di.DI_OK)
    testing.expect_value(t, jid.dwData, di.DWORD(0))

    // DIPROP_INSTANCENAME & DIPROP_PRODUCTNAME
    pstr := di.DIPROPSTRING{diph = {dwSize = size_of(di.DIPROPSTRING), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    testing.expect_value(t, padw.lpVtbl.GetProperty(padw, di.DIPROP_INSTANCENAME, &pstr.diph), di.DI_OK)
    testing.expect_value(t, pstr.wsz[0], di.WCHAR('D'))
    testing.expect_value(t, padw.lpVtbl.GetProperty(padw, di.DIPROP_PRODUCTNAME, &pstr.diph), di.DI_OK)
    testing.expect_value(t, pstr.wsz[0], di.WCHAR('S'))

    // EnumObjectsW on DS4: 6 axes + 1 POV + 14 buttons = 21 objects
    obj_cnt := 0
    testing.expect_value(t, padw.lpVtbl.EnumObjects(padw, enum_obj_cb_w, &obj_cnt, di.DIDFT_ALL), di.DI_OK)
    testing.expect_value(t, obj_cnt, 21)

    // GetObjectInfoW for offset 0 (Left Stick X)
    oi_w := di.DIDEVICEOBJECTINSTANCEW{dwSize = size_of(di.DIDEVICEOBJECTINSTANCEW)}
    testing.expect_value(t, padw.lpVtbl.GetObjectInfo(padw, &oi_w, 0, di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, oi_w.guidType, di.GUID_XAxis)

    // QI to A interface to test EnumEffectsA, GetObjectInfoA, and DIEFFECT scaling
    iid_a := di.IID_IDirectInputDevice8A
    raw_a: di.LPVOID
    testing.expect_value(t, padw.lpVtbl.QueryInterface(padw, &iid_a, &raw_a), di.DI_OK)
    pada := cast(^di.IDirectInputDevice8A)raw_a

    eff_cnt := 0
    testing.expect_value(t, pada.lpVtbl.EnumEffects(pada, enum_eff_cb_a, &eff_cnt, 0), di.DI_OK)
    testing.expect_value(t, eff_cnt, 12)

    oi_a := di.DIDEVICEOBJECTINSTANCEA{dwSize = size_of(di.DIDEVICEOBJECTINSTANCEA)}
    testing.expect_value(t, pada.lpVtbl.GetObjectInfo(pada, &oi_a, 32, di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, oi_a.guidType, di.GUID_POV)

    // Create ConstantForce with dwGain=10000 and lMagnitude=5000 -> ~127 motor
    cf := di.DICONSTANTFORCE{lMagnitude = 5000}
    eff_params := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        dwGain                = 10000,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf,
    }
    g_cf := di.GUID_ConstantForce
    eff: ^di.IDirectInputEffect
    testing.expect_value(t, pada.lpVtbl.CreateEffect(pada, &g_cf, &eff_params, &eff, nil), di.DI_OK)
    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)

    pkt := di.get_last_ds4_output_report(pada)
    testing.expect_value(t, len(pkt), 32)
    testing.expect_value(t, pkt[4], u8(127))
    testing.expect_value(t, pkt[5], u8(127))

    testing.expect_value(t, eff.lpVtbl.Release(eff),   di.DWORD(0))
    testing.expect_value(t, pada.lpVtbl.Release(pada), di.DWORD(1))
    testing.expect_value(t, padw.lpVtbl.Release(padw), di.DWORD(0))
    testing.expect_value(t, di8w.lpVtbl.Release(di8w), di.DWORD(0))
}

@(test)
test_dinput8_enum_joystick_and_hid_usages :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)

    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    Usage_Ctx :: struct {
        count:          int,
        ds4_usage_page: di.WORD,
        ds4_usage:      di.WORD,
    }
    cb :: proc "stdcall" (lpddi: ^di.DIDEVICEINSTANCEA, pvRef: di.LPVOID) -> di.BOOL {
        ctx := cast(^Usage_Ctx)pvRef
        ctx.count += 1
        if lpddi.guidInstance == di.GUID_DualShock4 {
            ctx.ds4_usage_page = lpddi.wUsagePage
            ctx.ds4_usage      = lpddi.wUsage
        }
        return di.DIENUM_CONTINUE
    }

    guid_ds4 := di.GUID_DualShock4
    guid_ds5 := di.GUID_DualSense

    // No gamepads attached: DIEDFL_ATTACHEDONLY yields 0, GetDeviceStatus returns DI_NOTATTACHED.
    b.set_test_gamepad_enumerator(nil)
    empty_ctx: Usage_Ctx
    testing.expect_value(t, di8.lpVtbl.EnumDevices(di8, di.DI8DEVTYPE_JOYSTICK, cb, &empty_ctx, di.DIEDFL_ATTACHEDONLY), di.DI_OK)
    testing.expect_value(t, empty_ctx.count, 0)
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &guid_ds4), di.DI_NOTATTACHED)
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &guid_ds5), di.DI_NOTATTACHED)

    // With DIEDFL_ALLDEVICES both Sony profiles are advertised.
    all_ctx: Usage_Ctx
    testing.expect_value(t, di8.lpVtbl.EnumDevices(di8, di.DI8DEVTYPE_JOYSTICK, cb, &all_ctx, di.DIEDFL_ALLDEVICES), di.DI_OK)
    testing.expect_value(t, all_ctx.count, 2)
    testing.expect_value(t, all_ctx.ds4_usage_page, di.WORD(1))
    testing.expect_value(t, all_ctx.ds4_usage,      di.WORD(5))

    // Mock one attached DS4: DIEDFL_ATTACHEDONLY yields 1, GetDeviceStatus matches.
    enum_one_ds4 :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 1, allocator)
        out[0] = b.Platform_Device_Desc{
            kind      = .Gamepad,
            model     = .DualShock4,
            vid       = b.SONY_VENDOR_ID,
            pid       = b.DS4_PID_V2,
            transport = .USB,
            name      = "DualShock 4",
            path      = "mock://ds4-0",
        }
        return out
    }
    b.set_test_gamepad_enumerator(enum_one_ds4)

    ctx: Usage_Ctx
    testing.expect_value(t, di8.lpVtbl.EnumDevices(di8, di.DI8DEVTYPE_JOYSTICK, cb, &ctx, di.DIEDFL_ATTACHEDONLY), di.DI_OK)
    testing.expect_value(t, ctx.count, 1)
    testing.expect_value(t, ctx.ds4_usage_page, di.WORD(1))
    testing.expect_value(t, ctx.ds4_usage,      di.WORD(5))
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &guid_ds4), di.DI_OK)
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &guid_ds5), di.DI_NOTATTACHED)

    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
}

@(test)
test_xinput_struct_sizes :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(di.XINPUT_GAMEPAD),             12)
    testing.expect_value(t, size_of(di.XINPUT_STATE),               16)
    testing.expect_value(t, size_of(di.XINPUT_VIBRATION),            4)
    testing.expect_value(t, size_of(di.XINPUT_CAPABILITIES),        20)
    testing.expect_value(t, size_of(di.XINPUT_BATTERY_INFORMATION),  2)
    testing.expect_value(t, size_of(di.XINPUT_KEYSTROKE),            8)
}

@(test)
test_xinput_ds4_usb_and_bluetooth :: proc(t: ^testing.T) {
    defer di.xinput_reset_for_tests()
    di.xinput_reset_for_tests()

    // Disconnected slot returns ERROR_DEVICE_NOT_CONNECTED
    state: di.XINPUT_STATE
    testing.expect_value(t, di.XInputGetState(0, &state), di.ERROR_DEVICE_NOT_CONNECTED)

    // 1. Inject DS4 USB report:
    //    LX=255 (+32767), LY=0 (+32767 inverted!), RX=0 (-32768), RY=255 (-32767 inverted!)
    //    D-pad NE (1) -> DPAD_UP | DPAD_RIGHT
    //    Cross(A) | Circle(B) | Square(X) | Triangle(Y) = 0xF0
    //    L1 | R1 | Share(Back) | Options(Start) | L3 | R3 = 0xF3 (no L2/R2 digital)
    //    PS button = 0x01
    //    L2 analog = 111, R2 analog = 222
    //    status0 = battery 8 | USB wired (0x10)
    usb: [64]u8
    usb[0]  = b.DS4_REPORT_ID_USB_INPUT
    usb[1]  = 255
    usb[2]  = 0
    usb[3]  = 0
    usb[4]  = 255
    usb[5]  = 0xF0 | 1
    usb[6]  = 0xF3
    usb[7]  = 0x01
    usb[8]  = 111
    usb[9]  = 222
    usb[30] = 8 | 0x10

    testing.expect(t, di.xinput_inject_ds4_report(0, usb[:]))

    // XInputGetState masks out GUIDE button
    testing.expect_value(t, di.XInputGetState(0, &state), di.ERROR_SUCCESS)
    expected_btns := di.XINPUT_GAMEPAD_DPAD_UP | di.XINPUT_GAMEPAD_DPAD_RIGHT |
                     di.XINPUT_GAMEPAD_A | di.XINPUT_GAMEPAD_B | di.XINPUT_GAMEPAD_X | di.XINPUT_GAMEPAD_Y |
                     di.XINPUT_GAMEPAD_LEFT_SHOULDER | di.XINPUT_GAMEPAD_RIGHT_SHOULDER |
                     di.XINPUT_GAMEPAD_BACK | di.XINPUT_GAMEPAD_START |
                     di.XINPUT_GAMEPAD_LEFT_THUMB | di.XINPUT_GAMEPAD_RIGHT_THUMB
    testing.expect_value(t, state.Gamepad.wButtons, expected_btns)
    testing.expect_value(t, state.Gamepad.bLeftTrigger,  di.BYTE(111))
    testing.expect_value(t, state.Gamepad.bRightTrigger, di.BYTE(222))
    testing.expect(t, state.Gamepad.sThumbLX > 30000)
    testing.expect(t, state.Gamepad.sThumbLY > 30000)  // Y inverted: raw 0 = UP (+)
    testing.expect(t, state.Gamepad.sThumbRX < -30000)
    testing.expect(t, state.Gamepad.sThumbRY < -30000) // Y inverted: raw 255 = DOWN (-)

    // XInputGetStateEx (@100) exposes GUIDE button (0x0400)
    state_ex: di.XINPUT_STATE
    testing.expect_value(t, di.XInputGetStateEx(0, &state_ex), di.ERROR_SUCCESS)
    testing.expect_value(t, state_ex.Gamepad.wButtons, expected_btns | di.XINPUT_GAMEPAD_GUIDE)

    // Capabilities (wired USB)
    caps: di.XINPUT_CAPABILITIES
    testing.expect_value(t, di.XInputGetCapabilities(0, 0, &caps), di.ERROR_SUCCESS)
    testing.expect_value(t, caps.Type,    di.XINPUT_DEVTYPE_GAMEPAD)
    testing.expect_value(t, caps.SubType, di.XINPUT_DEVSUBTYPE_GAMEPAD)
    testing.expect_value(t, caps.Flags,   di.XINPUT_CAPS_FFB_SUPPORTED)

    // Battery (wired, level 8 -> FULL)
    batt: di.XINPUT_BATTERY_INFORMATION
    testing.expect_value(t, di.XInputGetBatteryInformation(0, 0, &batt), di.ERROR_SUCCESS)
    testing.expect_value(t, batt.BatteryType,  di.BATTERY_TYPE_WIRED)
    testing.expect_value(t, batt.BatteryLevel, di.BATTERY_LEVEL_FULL)

    // Rumble -> DS4 USB 0x05 (32 bytes)
    vib := di.XINPUT_VIBRATION{wLeftMotorSpeed = 0xC000, wRightMotorSpeed = 0x4000}
    testing.expect_value(t, di.XInputSetState(0, &vib), di.ERROR_SUCCESS)
    usb_out := di.xinput_get_last_output_report(0)
    testing.expect_value(t, len(usb_out), 32)
    testing.expect_value(t, usb_out[0], u8(b.DS4_REPORT_ID_USB_OUTPUT))
    testing.expect_value(t, usb_out[4], u8(0x40)) // weak/right
    testing.expect_value(t, usb_out[5], u8(0xC0)) // strong/left

    // XInputEnable(false) zeroes state & stops rumble
    di.XInputEnable(0)
    testing.expect_value(t, di.XInputGetState(0, &state), di.ERROR_SUCCESS)
    testing.expect_value(t, state.Gamepad.wButtons, di.WORD(0))
    usb_zero := di.xinput_get_last_output_report(0)
    testing.expect_value(t, usb_zero[4], u8(0))
    testing.expect_value(t, usb_zero[5], u8(0))
    di.XInputEnable(1)
    testing.expect_value(t, di.XInputGetState(0, &state), di.ERROR_SUCCESS)
    testing.expect_value(t, state.Gamepad.wButtons, expected_btns)

    // 2. Inject DS4 Bluetooth 0x11 report into slot 1 & check wireless caps/battery/rumble
    bt: [78]u8
    bt[0]  = b.DS4_REPORT_ID_BT_INPUT
    bt[3]  = 128
    bt[4]  = 128
    bt[5]  = 128
    bt[6]  = 128
    bt[7]  = 0x20 | 8 // Cross + neutral dpad
    bt[32] = 5        // wireless, battery 5 -> MEDIUM
    put_u32_le(bt[:], 74, b.ds4_crc32(b.DS4_CRC_SEED_BT_INPUT, bt[:74]))

    testing.expect(t, di.xinput_inject_ds4_report(1, bt[:]))
    testing.expect_value(t, di.XInputGetCapabilities(1, 0, &caps), di.ERROR_SUCCESS)
    testing.expect_value(t, caps.Flags, di.XINPUT_CAPS_FFB_SUPPORTED | di.XINPUT_CAPS_WIRELESS)
    testing.expect_value(t, di.XInputGetBatteryInformation(1, 0, &batt), di.ERROR_SUCCESS)
    testing.expect_value(t, batt.BatteryType,  di.BATTERY_TYPE_NIMH)
    testing.expect_value(t, batt.BatteryLevel, di.BATTERY_LEVEL_MEDIUM)

    vib_bt := di.XINPUT_VIBRATION{wLeftMotorSpeed = 0xAA00, wRightMotorSpeed = 0x5500}
    testing.expect_value(t, di.XInputSetState(1, &vib_bt), di.ERROR_SUCCESS)
    bt_out := di.xinput_get_last_output_report(1)
    testing.expect_value(t, len(bt_out), 78)
    testing.expect_value(t, bt_out[0], u8(b.DS4_REPORT_ID_BT_OUTPUT))
    testing.expect_value(t, bt_out[6], u8(0x55))
    testing.expect_value(t, bt_out[7], u8(0xAA))
    testing.expect_value(t, get_u32_le(bt_out, 74), b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, bt_out[:74]))

    // Keystroke queue returns KEYDOWN events for injected inputs, then ERROR_EMPTY once drained.
    ks: di.XINPUT_KEYSTROKE
    ks_count := 0
    for di.XInputGetKeystroke(0, 0, &ks) == di.ERROR_SUCCESS {
        ks_count += 1
    }
    testing.expect(t, ks_count > 0)
    testing.expect_value(t, di.XInputGetKeystroke(0, 0, &ks), di.ERROR_EMPTY)
    g1, g2: di.GUID
    testing.expect_value(t, di.XInputGetDSoundAudioDeviceGuids(0, &g1, &g2), di.ERROR_SUCCESS)
    c1, c2: di.UINT = 99, 99
    testing.expect_value(t, di.XInputGetAudioDeviceIds(0, nil, &c1, nil, &c2), di.ERROR_SUCCESS)
    testing.expect_value(t, c1, di.UINT(0))
    testing.expect_value(t, c2, di.UINT(0))
}

@(test)
test_joyconfig8_interface :: proc(t: ^testing.T) {
    testing.expect_value(t, size_of(di.IDirectInputJoyConfig8_VTable), 19 * size_of(rawptr))
    testing.expect_value(t, size_of(di.JOYPOS), 24)
    testing.expect_value(t, size_of(di.JOYRANGE), 72)
    testing.expect_value(t, size_of(di.JOYREGUSERVALUES), 100)
    testing.expect_value(t, size_of(di.JOYREGHWSETTINGS), 8)
    testing.expect_value(t, size_of(di.JOYREGHWVALUES), 92)
    testing.expect_value(t, size_of(di.JOYREGHWCONFIG), 112)
    testing.expect_value(t, size_of(di.DIJOYCONFIG_DX5), 1160)
    testing.expect_value(t, size_of(di.DIJOYCONFIG), 1176)
    testing.expect_value(t, size_of(di.DIJOYTYPEINFO_DX5), 1060)
    testing.expect_value(t, size_of(di.DIJOYTYPEINFO_DX6), 1576)
    testing.expect_value(t, size_of(di.DIJOYTYPEINFO), 2092)
    testing.expect_value(t, size_of(di.DIJOYUSERVALUES), 1128)

    iid_a := di.IID_IDirectInput8A
    raw_di: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_a, &raw_di, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw_di

    iid_jc := di.IID_IDirectInputJoyConfig8
    raw_jc: di.LPVOID
    testing.expect_value(t, di8.lpVtbl.QueryInterface(di8, &iid_jc, &raw_jc), di.S_OK)
    testing.expect(t, raw_jc != nil)
    jc := cast(^di.IDirectInputJoyConfig8)raw_jc

    testing.expect_value(t, jc.lpVtbl.Acquire(jc), di.DI_OK)

    jti: di.DIJOYTYPEINFO
    jti.dwSize = size_of(di.DIJOYTYPEINFO)
    testing.expect_value(t, jc.lpVtbl.GetTypeInfo(jc, nil, &jti, di.DITC_DISPLAYNAME), di.DI_OK)
    testing.expect_value(t, jti.dwSize, di.DWORD(size_of(di.DIJOYTYPEINFO)))
    testing.expect_value(t, jti.hws.dwNumButtons, di.DWORD(14))

    jc_cfg: di.DIJOYCONFIG
    jc_cfg.dwSize = size_of(di.DIJOYCONFIG)
    cfg_hr := jc.lpVtbl.GetConfig(jc, 0, &jc_cfg, di.DIJC_GUIDINSTANCE | di.DIJC_REGHWCONFIGTYPE)
    // In headless CI without a DS4 attached, GetConfig returns DIERR_NOMOREITEMS.
    testing.expect(t, cfg_hr == di.DI_OK || cfg_hr == di.DIERR_NOMOREITEMS)

    juv: di.DIJOYUSERVALUES
    juv.dwSize = size_of(di.DIJOYUSERVALUES)
    testing.expect_value(t, jc.lpVtbl.GetUserValues(jc, &juv, 0), di.DI_OK)

    testing.expect_value(t, jc.lpVtbl.Unacquire(jc), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.Release(jc), di.DWORD(1))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

@(test)
test_effect_outlives_device :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    guid_cf := di.GUID_ConstantForce
    eff: ^di.IDirectInputEffect
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &guid_cf, nil, &eff, nil), di.DI_OK)
    testing.expect(t, eff != nil)

    // Release the device while the effect is still alive: device refcount must remain 1.
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(1))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_FALSE)

    // Effect must still safely access its held device reference.
    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)
    testing.expect_value(t, eff.lpVtbl.Stop(eff), di.DI_OK)

    // Releasing the effect frees the effect and releases the last device reference.
    testing.expect_value(t, eff.lpVtbl.Release(eff), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

@(test)
test_mouse_relative_vs_absolute_axes :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_mouse := di.GUID_SysMouse
    mouse: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_mouse, &mouse, nil), di.DI_OK)
    testing.expect_value(t, mouse.lpVtbl.Acquire(mouse), di.DI_OK)

    // Relative mode (default for mouse): Poll() preserves delta, GetDeviceState() consumes and resets it.
    di.inject_mouse_delta(mouse, 12, -7, 1)
    testing.expect_value(t, mouse.lpVtbl.Poll(mouse), di.DI_OK)

    ms: di.DIMOUSESTATE
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms), &ms), di.DI_OK)
    testing.expect_value(t, ms.lX, di.LONG(12))
    testing.expect_value(t, ms.lY, di.LONG(-7))
    testing.expect_value(t, ms.lZ, di.LONG(1))

    // Second read with no new motion returns 0, 0, 0.
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms), &ms), di.DI_OK)
    testing.expect_value(t, ms.lX, di.LONG(0))
    testing.expect_value(t, ms.lY, di.LONG(0))
    testing.expect_value(t, ms.lZ, di.LONG(0))

    // DIMOUSESTATE2 also resets in relative mode.
    di.inject_mouse_delta(mouse, -5, 9, -2)
    ms2: di.DIMOUSESTATE2
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms2), &ms2), di.DI_OK)
    testing.expect_value(t, ms2.lX, di.LONG(-5))
    testing.expect_value(t, ms2.lY, di.LONG(9))
    testing.expect_value(t, ms2.lZ, di.LONG(-2))
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms2), &ms2), di.DI_OK)
    testing.expect_value(t, ms2.lX, di.LONG(0))
    testing.expect_value(t, ms2.lY, di.LONG(0))
    testing.expect_value(t, ms2.lZ, di.LONG(0))

    // Absolute mode remains cumulative across reads (must unacquire before SetProperty).
    testing.expect_value(t, mouse.lpVtbl.Unacquire(mouse), di.DI_OK)
    axis_prop := di.DIPROPDWORD{
        diph   = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
        dwData = di.DIPROPAXISMODE_ABS,
    }
    testing.expect_value(t, mouse.lpVtbl.SetProperty(mouse, di.DIPROP_AXISMODE, &axis_prop.diph), di.DI_OK)
    testing.expect_value(t, mouse.lpVtbl.Acquire(mouse), di.DI_OK)
    di.inject_mouse_delta(mouse, 3, 4, 0)
    di.inject_mouse_delta(mouse, 2, -1, 0)
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms), &ms), di.DI_OK)
    testing.expect_value(t, ms.lX, di.LONG(5))
    testing.expect_value(t, ms.lY, di.LONG(3))
    testing.expect_value(t, mouse.lpVtbl.GetDeviceState(mouse, size_of(ms), &ms), di.DI_OK)
    testing.expect_value(t, ms.lX, di.LONG(5))
    testing.expect_value(t, ms.lY, di.LONG(3))

    testing.expect_value(t, mouse.lpVtbl.Release(mouse), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

@(test)
test_xinput_hotplug_unplug_and_slot_stability :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)
    defer di.xinput_reset_for_tests()
    di.xinput_reset_for_tests()

    enum_two :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 2, allocator)
        out[0] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 A", path = "mock://ds4-A"}
        out[1] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 B", path = "mock://ds4-B"}
        return out
    }
    enum_only_b :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 1, allocator)
        out[0] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 B", path = "mock://ds4-B"}
        return out
    }
    enum_c_and_b :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 2, allocator)
        out[0] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 C", path = "mock://ds4-C"}
        out[1] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 B", path = "mock://ds4-B"}
        return out
    }

    // 1. Two pads map deterministically to slots 0 and 1.
    b.set_test_gamepad_enumerator(enum_two)
    st: di.XINPUT_STATE
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputGetState(1, &st), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputGetState(2, &st), di.ERROR_DEVICE_NOT_CONNECTED)

    // 2. Unplug pad A: slot 0 disconnects while pad B remains stable in slot 1.
    b.set_test_gamepad_enumerator(enum_only_b)
    di.xinput_force_refresh_for_tests()
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_DEVICE_NOT_CONNECTED)
    testing.expect_value(t, di.XInputGetState(1, &st), di.ERROR_SUCCESS)

    // 3. Attach pad C at enumeration index 0: takes slot 0 without disturbing pad B in slot 1.
    b.set_test_gamepad_enumerator(enum_c_and_b)
    di.xinput_force_refresh_for_tests()
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_SUCCESS)
    testing.expect_value(t, di.XInputGetState(1, &st), di.ERROR_SUCCESS)

    // 4. Periodic PROBE_INTERVAL reconciliation catches disconnect even when polling a connected slot.
    b.set_test_gamepad_enumerator(nil)
    disconnected := false
    for _ in 0 ..< 130 {
        if di.XInputGetState(1, &st) == di.ERROR_DEVICE_NOT_CONNECTED {
            disconnected = true
            break
        }
    }
    testing.expect(t, disconnected)
    testing.expect_value(t, di.XInputGetState(0, &st), di.ERROR_DEVICE_NOT_CONNECTED)
}

@(test)
test_set_data_format_failure_preserves_prior_format :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    Custom_Pad :: struct #packed {
        btn_cross: u8,
        lx:        i32,
    }
    g_btn := di.GUID_Button
    g_x   := di.GUID_XAxis
    odf := [2]di.DIOBJECTDATAFORMAT{
        {pguid = &g_btn, dwOfs = 0, dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(1)}, // Cross
        {pguid = &g_x,   dwOfs = 1, dwType = di.DIDFT_ABSAXIS   | di.DIDFT_MAKEINSTANCE(0)},
    }
    valid_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = size_of(Custom_Pad),
        dwNumObjs  = len(odf),
        rgodf      = &odf[0],
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &valid_df), di.DI_OK)

    // Invalid out-of-bounds offset must fail without destroying valid_df.
    bad_odf := [2]di.DIOBJECTDATAFORMAT{
        {pguid = &g_btn, dwOfs = 0, dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &g_x,   dwOfs = 4, dwType = di.DIDFT_ABSAXIS   | di.DIDFT_MAKEINSTANCE(0)}, // 4+4 > 5
    }
    bad_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = size_of(Custom_Pad),
        dwNumObjs  = len(bad_odf),
        rgodf      = &bad_odf[0],
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &bad_df), di.DIERR_INVALIDPARAM)

    // Non-zero dwNumObjs with nil rgodf must also fail without clearing prior format.
    nil_odf_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = size_of(Custom_Pad),
        dwNumObjs  = 1,
        rgodf      = nil,
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &nil_odf_df), di.DIERR_INVALIDPARAM)

    // Original custom format must still be intact and usable.
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)
    rep: [64]u8
    rep[0] = b.DS4_REPORT_ID_USB_INPUT
    rep[1] = 255 // LX max
    rep[2] = 128
    rep[3] = 128
    rep[4] = 128
    rep[5] = 0x20 | 8 // Cross + neutral hat
    testing.expect(t, di.inject_dualshock_report(pad, rep[:]))

    cp: Custom_Pad
    testing.expect_value(t, pad.lpVtbl.GetDeviceState(pad, size_of(cp), &cp), di.DI_OK)
    testing.expect_value(t, cp.btn_cross, u8(0x80))
    testing.expect_value(t, cp.lx, i32(65535))

    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

when ODIN_OS == .Linux {
    @(test)
    test_linux_evdev_cap_classification :: proc(t: ^testing.T) {
        testing.expect_value(t, size_of(b.Hidraw_Devinfo), 8)

        set_bit :: proc(bits: []u8, bit: u32) {
            bits[bit / 8] |= u8(1) << (bit % 8)
        }

        ev_bits:  [4]u8
        key_bits: [96]u8
        rel_bits: [4]u8
        testing.expect_value(t, b.classify_evdev_caps(ev_bits[:], key_bits[:], rel_bits[:]), b.Device_Kind.Unknown)

        // Keyboard capabilities: EV_KEY + KEY_ESC (1) + KEY_A (30) + KEY_SPACE (57)
        set_bit(ev_bits[:],  u32(b.EV_KEY))
        set_bit(key_bits[:], 1)
        set_bit(key_bits[:], 30)
        set_bit(key_bits[:], 57)
        testing.expect_value(t, b.classify_evdev_caps(ev_bits[:], key_bits[:], rel_bits[:]), b.Device_Kind.Keyboard)

        // Mouse capabilities: EV_REL + REL_X (0) + REL_Y (1) + BTN_LEFT (0x110)
        ev_bits  = {}
        key_bits = {}
        rel_bits = {}
        set_bit(ev_bits[:],  u32(b.EV_REL))
        set_bit(rel_bits[:], u32(b.REL_X))
        set_bit(rel_bits[:], u32(b.REL_Y))
        set_bit(key_bits[:], u32(b.BTN_LEFT))
        testing.expect_value(t, b.classify_evdev_caps(ev_bits[:], key_bits[:], rel_bits[:]), b.Device_Kind.Mouse)

        // HID report descriptor filtering
        testing.expect_value(t, size_of(b.Hidraw_Report_Descriptor), 4100)
        gamepad_desc := [?]u8{0x05, 0x01, 0x09, 0x05, 0xA1, 0x01, 0xC0} // Generic Desktop / Gamepad
        joystick_desc := [?]u8{0x05, 0x01, 0x09, 0x04, 0xA1, 0x01, 0xC0} // Generic Desktop / Joystick
        vendor_desc := [?]u8{0x06, 0x00, 0xFF, 0x09, 0x01, 0xA1, 0x01, 0xC0} // Vendor-defined
        consumer_desc := [?]u8{0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0xC0} // Consumer Control
        testing.expect(t, b.hid_descriptor_is_gamepad(gamepad_desc[:]))
        testing.expect(t, b.hid_descriptor_is_gamepad(joystick_desc[:]))
        testing.expect(t, !b.hid_descriptor_is_gamepad(vendor_desc[:]))
        testing.expect(t, !b.hid_descriptor_is_gamepad(consumer_desc[:]))
    }
}

@(test)
test_multiple_directinput_controllers_distinct_guids :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)

    enum_two_ds4 :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 2, allocator)
        out[0] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 0", path = "mock://ds4-0"}
        out[1] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 1", path = "mock://ds4-1"}
        return out
    }
    b.set_test_gamepad_enumerator(enum_two_ds4)

    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    Multi_Ctx :: struct {
        count:    int,
        inst:     [4]di.GUID,
        product:  [4]di.GUID,
    }
    cb :: proc "stdcall" (lpddi: ^di.DIDEVICEINSTANCEA, pvRef: di.LPVOID) -> di.BOOL {
        ctx := cast(^Multi_Ctx)pvRef
        if ctx.count < len(ctx.inst) {
            ctx.inst[ctx.count]    = lpddi.guidInstance
            ctx.product[ctx.count] = lpddi.guidProduct
        }
        ctx.count += 1
        return di.DIENUM_CONTINUE
    }

    ctx: Multi_Ctx
    testing.expect_value(t, di8.lpVtbl.EnumDevices(di8, di.DI8DEVTYPE_JOYSTICK, cb, &ctx, di.DIEDFL_ATTACHEDONLY), di.DI_OK)
    testing.expect_value(t, ctx.count, 2)
    testing.expect(t, ctx.inst[0] != ctx.inst[1])
    testing.expect_value(t, ctx.product[0], di.GUID_DualShock4)
    testing.expect_value(t, ctx.product[1], di.GUID_DualShock4)

    // GetDeviceStatus validates per-model index.
    g0 := ctx.inst[0]
    g1 := ctx.inst[1]
    g2 := di.GUID_DualShock4
    g2.Data2 = 2
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &g0), di.DI_OK)
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &g1), di.DI_OK)
    testing.expect_value(t, di8.lpVtbl.GetDeviceStatus(di8, &g2), di.DI_NOTATTACHED)

    // CreateDevice resolves each GUID to its own controller path and joystick ID.
    pad0, pad1, pad2: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &g0, &pad0, nil), di.DI_OK)
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &g1, &pad1, nil), di.DI_OK)
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &g2, &pad2, nil), di.DIERR_DEVICENOTREG)

    jid0 := di.DIPROPDWORD{diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    jid1 := di.DIPROPDWORD{diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    testing.expect_value(t, pad0.lpVtbl.GetProperty(pad0, di.DIPROP_JOYSTICKID, &jid0.diph), di.DI_OK)
    testing.expect_value(t, pad1.lpVtbl.GetProperty(pad1, di.DIPROP_JOYSTICKID, &jid1.diph), di.DI_OK)
    testing.expect_value(t, jid0.dwData, di.DWORD(0))
    testing.expect_value(t, jid1.dwData, di.DWORD(1))

    gp0 := di.DIPROPGUIDANDPATH{diph = {dwSize = size_of(di.DIPROPGUIDANDPATH), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    gp1 := di.DIPROPGUIDANDPATH{diph = {dwSize = size_of(di.DIPROPGUIDANDPATH), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE}}
    testing.expect_value(t, pad0.lpVtbl.GetProperty(pad0, di.DIPROP_GUIDANDPATH, &gp0.diph), di.DI_OK)
    testing.expect_value(t, pad1.lpVtbl.GetProperty(pad1, di.DIPROP_GUIDANDPATH, &gp1.diph), di.DI_OK)

    wsz_eq :: proc(wsz: []di.WCHAR, expected: string) -> bool {
        for i in 0 ..< len(expected) {
            if i >= len(wsz) || wsz[i] != di.WCHAR(expected[i]) {
                return false
            }
        }
        return len(expected) < len(wsz) && wsz[len(expected)] == 0
    }
    testing.expect(t, wsz_eq(gp0.wszPath[:], "mock://ds4-0"))
    testing.expect(t, wsz_eq(gp1.wszPath[:], "mock://ds4-1"))

    testing.expect_value(t, pad1.lpVtbl.Release(pad1), di.DWORD(0))
    testing.expect_value(t, pad0.lpVtbl.Release(pad0), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

@(test)
test_xinput_battery_wired_before_get_state :: proc(t: ^testing.T) {
    defer b.set_test_gamepad_enumerator(nil)
    defer di.xinput_reset_for_tests()
    di.xinput_reset_for_tests()

    enum_usb_ds4 :: proc(allocator: runtime.Allocator) -> []b.Platform_Device_Desc {
        out := make([]b.Platform_Device_Desc, 1, allocator)
        out[0] = b.Platform_Device_Desc{kind = .Gamepad, model = .DualShock4, vid = b.SONY_VENDOR_ID, pid = b.DS4_PID_V2, transport = .USB, name = "DS4 USB", path = "mock://ds4-usb"}
        return out
    }
    b.set_test_gamepad_enumerator(enum_usb_ds4)

    batt: di.XINPUT_BATTERY_INFORMATION
    testing.expect_value(t, di.XInputGetBatteryInformation(0, 0, &batt), di.ERROR_SUCCESS)
    testing.expect_value(t, batt.BatteryType, di.BATTERY_TYPE_WIRED)
}

@(private)
g_test_signal_count: int
@(private)
g_test_last_signal_handle: rawptr

@(private)
test_record_event_signal :: proc(h: rawptr) {
    g_test_signal_count += 1
    g_test_last_signal_handle = h
}

@(test)
test_dualsense_force_feedback :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds5 := di.GUID_DualSense
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds5, &pad, nil), di.DI_OK)

    caps := di.DIDEVCAPS{dwSize = size_of(di.DIDEVCAPS)}
    testing.expect_value(t, pad.lpVtbl.GetCapabilities(pad, &caps), di.DI_OK)
    testing.expect(t, (caps.dwFlags & di.DIDC_FORCEFEEDBACK) != 0)

    ff_gain := di.DIPROPDWORD{
        diph = {
            dwSize       = size_of(di.DIPROPDWORD),
            dwHeaderSize = size_of(di.DIPROPHEADER),
            dwHow        = di.DIPH_DEVICE,
        },
        dwData = 8000,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_FFGAIN, &ff_gain.diph), di.DI_OK)

    cf := di.DICONSTANTFORCE{lMagnitude = 5000}
    eff_params := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        dwGain                = 10000,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf,
    }
    g_cf := di.GUID_ConstantForce
    eff: ^di.IDirectInputEffect
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &g_cf, &eff_params, &eff, nil), di.DI_OK)
    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)

    pkt := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, len(pkt), 48)
    testing.expect_value(t, pkt[0], u8(0x02))
    testing.expect_value(t, pkt[1], u8(0x03))
    testing.expect_value(t, pkt[3], u8(102))
    testing.expect_value(t, pkt[4], u8(102))

    testing.expect_value(t, pad.lpVtbl.SendForceFeedbackCommand(pad, di.DISFFC_STOPALL), di.DI_OK)
    pkt = di.get_last_ds4_output_report(pad)
    testing.expect_value(t, len(pkt), 48)
    testing.expect_value(t, pkt[3], u8(0))
    testing.expect_value(t, pkt[4], u8(0))

    testing.expect_value(t, eff.lpVtbl.Start(eff, 1, 0), di.DI_OK)
    pkt = di.get_last_ds4_output_report(pad)
    testing.expect_value(t, pkt[3], u8(102))
    testing.expect_value(t, eff.lpVtbl.Stop(eff), di.DI_OK)
    pkt = di.get_last_ds4_output_report(pad)
    testing.expect_value(t, pkt[3], u8(0))
    testing.expect_value(t, pkt[4], u8(0))

    testing.expect_value(t, eff.lpVtbl.Release(eff), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

@(test)
test_event_notification_signaling :: proc(t: ^testing.T) {
    g_test_signal_count = 0
    g_test_last_signal_handle = nil
    b.set_test_event_signaler(test_record_event_signal)
    defer b.set_test_event_signaler(nil)

    iid_a := di.IID_IDirectInput8A
    raw_a: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_a, &raw_a, nil), di.DI_OK)
    di8a := cast(^di.IDirectInput8A)raw_a

    iid_w := di.IID_IDirectInput8W
    raw_w: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_w, &raw_w, nil), di.DI_OK)
    di8w := cast(^di.IDirectInput8W)raw_w

    // 1. Keyboard via IDirectInputDevice8A
    guid_kbd := di.GUID_SysKeyboard
    kbd: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_kbd, &kbd, nil), di.DI_OK)
    kbd_ev := di.HANDLE(uintptr(0x1111))
    testing.expect_value(t, kbd.lpVtbl.SetEventNotification(kbd, kbd_ev), di.DI_OK)
    testing.expect_value(t, kbd.lpVtbl.Acquire(kbd), di.DI_OK)
    testing.expect_value(t, kbd.lpVtbl.SetEventNotification(kbd, nil), di.DIERR_ACQUIRED)

    di.inject_keyboard_event(kbd, 0x1E, true, 100)
    testing.expect_value(t, g_test_signal_count, 1)
    testing.expect_value(t, g_test_last_signal_handle, kbd_ev)

    // Same key state with buffer_size == 0 must not signal again.
    di.inject_keyboard_event(kbd, 0x1E, true, 101)
    testing.expect_value(t, g_test_signal_count, 1)

    // Enable buffering and inject same state -> new buffered event must signal.
    testing.expect_value(t, kbd.lpVtbl.Unacquire(kbd), di.DI_OK)
    buf_prop := di.DIPROPDWORD{
        diph = {
            dwSize       = size_of(di.DIPROPDWORD),
            dwHeaderSize = size_of(di.DIPROPHEADER),
            dwHow        = di.DIPH_DEVICE,
        },
        dwData = 8,
    }
    testing.expect_value(t, kbd.lpVtbl.SetProperty(kbd, di.DIPROP_BUFFERSIZE, &buf_prop.diph), di.DI_OK)
    testing.expect_value(t, kbd.lpVtbl.Acquire(kbd), di.DI_OK)
    di.inject_keyboard_event(kbd, 0x1E, true, 102)
    testing.expect_value(t, g_test_signal_count, 2)

    // Clearing handle after unacquire stops signaling.
    testing.expect_value(t, kbd.lpVtbl.Unacquire(kbd), di.DI_OK)
    testing.expect_value(t, kbd.lpVtbl.SetEventNotification(kbd, nil), di.DI_OK)
    di.inject_keyboard_event(kbd, 0x1E, false, 103)
    testing.expect_value(t, g_test_signal_count, 2)

    // 2. Gamepad (DS4) via IDirectInputDevice8A
    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_ds4, &pad, nil), di.DI_OK)
    pad_ev := di.HANDLE(uintptr(0x2222))
    testing.expect_value(t, pad.lpVtbl.SetEventNotification(pad, pad_ev), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.SetEventNotification(pad, pad_ev), di.DIERR_ACQUIRED)

    usb: [64]u8
    usb[0] = b.DS4_REPORT_ID_USB_INPUT
    usb[1] = 128
    usb[2] = 128
    usb[3] = 128
    usb[4] = 128
    usb[5] = 0x20 | 8 // Cross + neutral dpad
    testing.expect(t, di.inject_dualshock_report(pad, usb[:]))
    testing.expect_value(t, g_test_signal_count, 3)
    testing.expect_value(t, g_test_last_signal_handle, pad_ev)

    // Identical report must not signal again.
    testing.expect(t, di.inject_dualshock_report(pad, usb[:]))
    testing.expect_value(t, g_test_signal_count, 3)

    // 3. Mouse via IDirectInputDevice8W
    guid_mouse := di.GUID_SysMouse
    mouse_w: ^di.IDirectInputDevice8W
    testing.expect_value(t, di8w.lpVtbl.CreateDevice(di8w, &guid_mouse, &mouse_w, nil), di.DI_OK)
    mouse_ev := di.HANDLE(uintptr(0x3333))
    testing.expect_value(t, mouse_w.lpVtbl.SetEventNotification(mouse_w, mouse_ev), di.DI_OK)
    testing.expect_value(t, mouse_w.lpVtbl.Acquire(mouse_w), di.DI_OK)
    testing.expect_value(t, mouse_w.lpVtbl.SetEventNotification(mouse_w, nil), di.DIERR_ACQUIRED)

    iid_deva := di.IID_IDirectInputDevice8A
    mouse_a_raw: di.LPVOID
    testing.expect_value(t, mouse_w.lpVtbl.QueryInterface(mouse_w, &iid_deva, &mouse_a_raw), di.S_OK)
    mouse_a := cast(^di.IDirectInputDevice8A)mouse_a_raw

    di.inject_mouse_delta(mouse_a, 0, 0, 0)
    testing.expect_value(t, g_test_signal_count, 3)
    di.inject_mouse_delta(mouse_a, 5, -3, 0)
    testing.expect_value(t, g_test_signal_count, 4)
    testing.expect_value(t, g_test_last_signal_handle, mouse_ev)

    testing.expect_value(t, mouse_a.lpVtbl.Release(mouse_a), di.DWORD(1))
    testing.expect_value(t, mouse_w.lpVtbl.Release(mouse_w), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, kbd.lpVtbl.Release(kbd), di.DWORD(0))
    testing.expect_value(t, di8w.lpVtbl.Release(di8w), di.DWORD(0))
    testing.expect_value(t, di8a.lpVtbl.Release(di8a), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}



