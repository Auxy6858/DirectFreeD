package dinput8_tests

import "base:runtime"
import "core:os"
import "core:testing"
import di "dinput8:dinput8"
import b  "dinput8:backend"

// ============================================================================
// File-local helpers & canonical offsets
// ============================================================================

@(private="file")
PARITY_DIJOFS_X       :: di.DWORD(offset_of(di.DIJOYSTATE2, lX))
@(private="file")
PARITY_DIJOFS_Y       :: di.DWORD(offset_of(di.DIJOYSTATE2, lY))
@(private="file")
PARITY_DIJOFS_Z       :: di.DWORD(offset_of(di.DIJOYSTATE2, lZ))
@(private="file")
PARITY_DIJOFS_RX      :: di.DWORD(offset_of(di.DIJOYSTATE2, lRx))
@(private="file")
PARITY_DIJOFS_RY      :: di.DWORD(offset_of(di.DIJOYSTATE2, lRy))
@(private="file")
PARITY_DIJOFS_RZ      :: di.DWORD(offset_of(di.DIJOYSTATE2, lRz))
@(private="file")
PARITY_DIJOFS_POV0    :: di.DWORD(offset_of(di.DIJOYSTATE2, rgdwPOV))
@(private="file")
PARITY_DIJOFS_BUTTON0 :: di.DWORD(offset_of(di.DIJOYSTATE2, rgbButtons))

@(private="file")
PARITY_DIMOFS_X       :: di.DWORD(offset_of(di.DIMOUSESTATE2, lX))
@(private="file")
PARITY_DIMOFS_Y       :: di.DWORD(offset_of(di.DIMOUSESTATE2, lY))
@(private="file")
PARITY_DIMOFS_BUTTON0 :: di.DWORD(offset_of(di.DIMOUSESTATE2, rgbButtons))

@(private="file")
utf16_from_ascii :: proc(dst: []di.WCHAR, s: string) {
    n := min(len(s), len(dst) - 1)
    for i in 0 ..< n {
        dst[i] = di.WCHAR(s[i])
    }
    dst[n] = 0
}

@(private="file")
utf16_eq_ascii :: proc "contextless" (buf: []di.WCHAR, s: string) -> bool {
    for i in 0 ..< len(s) {
        if i >= len(buf) || buf[i] != di.WCHAR(s[i]) {
            return false
        }
    }
    return len(s) < len(buf) && buf[len(s)] == 0
}

@(private="file")
utf16_len :: proc(buf: []di.WCHAR) -> int {
    n := 0
    for n < len(buf) && buf[n] != 0 {
        n += 1
    }
    return n
}

@(private="file")
cstr_eq_ascii :: proc(buf: []u8, s: string) -> bool {
    for i in 0 ..< len(s) {
        if i >= len(buf) || buf[i] != s[i] {
            return false
        }
    }
    return len(s) < len(buf) && buf[len(s)] == 0
}

@(private="file")
copy_ascii_cstr :: proc(dst: []u8, s: string) {
    n := min(len(s), len(dst) - 1)
    for i in 0 ..< n {
        dst[i] = s[i]
    }
    dst[n] = 0
}

@(private="file")
make_ds4_report :: proc(lx, ly, rx, ry: u8, hat_and_face: u8 = 0x08, shoulder: u8 = 0, l2: u8 = 0, r2: u8 = 0) -> [64]u8 {
    r: [64]u8
    r[0] = 0x01
    r[1] = lx
    r[2] = ly
    r[3] = rx
    r[4] = ry
    r[5] = hat_and_face
    r[6] = shoulder
    r[8] = l2
    r[9] = r2
    return r
}

@(private="file")
g_parity_fg_ok := true

@(private="file")
parity_fg_check :: proc(hwnd: rawptr) -> bool {
    _ = hwnd
    return g_parity_fg_ok
}

// ============================================================================
// 1. Buffered gamepad overflow, flush, and custom SetDataFormat remapping
// ============================================================================

@(test)
test_buffered_gamepad_overflow_and_flush :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    // Set buffer size = 2 so injecting multiple axis/POV/button changes overflows.
    buf_prop := di.DIPROPDWORD{
        diph = {
            dwSize       = size_of(di.DIPROPDWORD),
            dwHeaderSize = size_of(di.DIPROPHEADER),
            dwHow        = di.DIPH_DEVICE,
        },
        dwData = 2,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_BUFFERSIZE, &buf_prop.diph), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)

    // First report sets baseline + emits diffs for multiple axes, POV, and button.
    // LX=255, LY=0, RX=200, RY=64, D-pad East (2) + Cross (0x20), L1 (0x01), R2=255.
    r1 := make_ds4_report(255, 0, 200, 64, 0x20 | 2, 0x01, 0, 255)
    testing.expect(t, di.inject_dualshock_report(pad, r1[:]))

    // Second report changes more objects to guarantee overflow.
    r2 := make_ds4_report(10, 240, 128, 128, 0x40 | 4, 0x02, 128, 0)
    testing.expect(t, di.inject_dualshock_report(pad, r2[:]))

    // Peek should return DI_BUFFEROVERFLOW and 2 valid buffered transitions.
    ev: [4]di.DIDEVICEOBJECTDATA
    cnt := di.DWORD(len(ev))
    hr := pad.lpVtbl.GetDeviceData(pad, size_of(di.DIDEVICEOBJECTDATA), &ev[0], &cnt, di.DIGDD_PEEK)
    testing.expect_value(t, hr, di.DI_BUFFEROVERFLOW)
    testing.expect_value(t, cnt, di.DWORD(2))
    testing.expect_value(t, ev[0].dwOfs, PARITY_DIJOFS_X)
    testing.expect_value(t, ev[1].dwOfs, PARITY_DIJOFS_Y)
    testing.expect(t, ev[0].dwSequence > 0 && ev[1].dwSequence > ev[0].dwSequence)

    // Flush with rgdod == nil and *pdwInOut == 0xFFFFFFFF.
    flush_count := di.DWORD(0xFFFFFFFF)
    hr = pad.lpVtbl.GetDeviceData(pad, size_of(di.DIDEVICEOBJECTDATA), nil, &flush_count, 0)
    testing.expect_value(t, hr, di.DI_BUFFEROVERFLOW)
    testing.expect_value(t, flush_count, di.DWORD(2))

    // Subsequent read must return DI_OK with 0 items (overflow flag cleared).
    cnt = di.DWORD(len(ev))
    hr = pad.lpVtbl.GetDeviceData(pad, size_of(di.DIDEVICEOBJECTDATA), &ev[0], &cnt, 0)
    testing.expect_value(t, hr, di.DI_OK)
    testing.expect_value(t, cnt, di.DWORD(0))

    // Unacquire to test SetDataFormat.
    testing.expect_value(t, pad.lpVtbl.Unacquire(pad), di.DI_OK)

    // Non-optional invalid object must be rejected with DIERR_INVALIDPARAM.
    bad_odf := [1]di.DIOBJECTDATAFORMAT{
        {
            pguid  = nil,
            dwOfs  = 0,
            dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(200), // >= 128 buttons invalid
        },
    }
    bad_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = 16,
        dwNumObjs  = len(bad_odf),
        rgodf      = &bad_odf[0],
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &bad_df), di.DIERR_INVALIDPARAM)

    // Verify DIDF_RELAXIS propagates to DIPROP_AXISMODE.
    rel_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_RELAXIS,
        dwDataSize = size_of(di.DIJOYSTATE2),
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &rel_df), di.DI_OK)
    am_prop := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_AXISMODE, &am_prop.diph), di.DI_OK)
    testing.expect_value(t, am_prop.dwData, di.DIPROPAXISMODE_REL)

    // Custom layout remapping X->8, POV0->4, Button Cross(1)->0, plus DIDF_ABSAXIS propagation.
    Custom_Pad :: struct {
        cross: u8,
        pad0:  [3]u8,
        pov:   di.DWORD,
        x:     di.LONG,
    }
    gx := di.GUID_XAxis
    gp := di.GUID_POV
    gb := di.GUID_Button
    custom_odf := [3]di.DIOBJECTDATAFORMAT{
        {pguid = &gb, dwOfs = di.DWORD(offset_of(Custom_Pad, cross)), dwType = di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(b.DS_BTN_CROSS)},
        {pguid = &gp, dwOfs = di.DWORD(offset_of(Custom_Pad, pov)),   dwType = di.DIDFT_POV | di.DIDFT_MAKEINSTANCE(0)},
        {pguid = &gx, dwOfs = di.DWORD(offset_of(Custom_Pad, x)),     dwType = di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(0)},
    }
    custom_df := di.DIDATAFORMAT{
        dwSize     = size_of(di.DIDATAFORMAT),
        dwObjSize  = size_of(di.DIOBJECTDATAFORMAT),
        dwFlags    = di.DIDF_ABSAXIS,
        dwDataSize = size_of(Custom_Pad),
        dwNumObjs  = len(custom_odf),
        rgodf      = &custom_odf[0],
    }
    testing.expect_value(t, pad.lpVtbl.SetDataFormat(pad, &custom_df), di.DI_OK)
    am_prop.dwData = 0xDEAD
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_AXISMODE, &am_prop.diph), di.DI_OK)
    testing.expect_value(t, am_prop.dwData, di.DIPROPAXISMODE_ABS)

    // Increase buffer so all 3 remapped transitions fit cleanly.
    buf_prop.dwData = 16
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_BUFFERSIZE, &buf_prop.diph), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)

    // Change X, POV0, and Cross relative to r2 (lx=10, pov=4, cross=0).
    r3 := make_ds4_report(255, 240, 128, 128, 0x20 | 0, 0x02, 128, 0) // LX=255, POV=North(0), Cross=0x80
    testing.expect(t, di.inject_dualshock_report(pad, r3[:]))

    ev_c: [8]di.DIDEVICEOBJECTDATA
    cnt_c := di.DWORD(len(ev_c))
    hr = pad.lpVtbl.GetDeviceData(pad, size_of(di.DIDEVICEOBJECTDATA), &ev_c[0], &cnt_c, 0)
    testing.expect_value(t, hr, di.DI_OK)
    testing.expect_value(t, cnt_c, di.DWORD(3))

    saw_x, saw_pov, saw_cross := false, false, false
    for i in 0 ..< int(cnt_c) {
        switch ev_c[i].dwOfs {
        case di.DWORD(offset_of(Custom_Pad, x)):     saw_x = true
        case di.DWORD(offset_of(Custom_Pad, pov)):   saw_pov = true; testing.expect_value(t, ev_c[i].dwData, di.DWORD(0))
        case di.DWORD(offset_of(Custom_Pad, cross)): saw_cross = true; testing.expect_value(t, ev_c[i].dwData, di.DWORD(0x80))
        }
    }
    testing.expect(t, saw_x && saw_pov && saw_cross)

    // Verify GetDeviceState also writes to the custom offsets.
    cp: Custom_Pad
    testing.expect_value(t, pad.lpVtbl.GetDeviceState(pad, size_of(cp), &cp), di.DI_OK)
    testing.expect_value(t, cp.cross, u8(0x80))
    testing.expect_value(t, cp.pov, di.DWORD(0))
    testing.expect_value(t, cp.x, di.LONG(65535))

    testing.expect_value(t, pad.lpVtbl.Unacquire(pad), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

// ============================================================================
// 2. Per-object properties and all DIPROP_* keys
// ============================================================================

@(test)
test_per_object_properties_and_all_diprop_keys :: proc(t: ^testing.T) {
    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    // Set X axis range via DIPH_BYOFFSET and verify Y axis is unaffected.
    rng_x := di.DIPROPRANGE{
        diph = {
            dwSize       = size_of(di.DIPROPRANGE),
            dwHeaderSize = size_of(di.DIPROPHEADER),
            dwObj        = PARITY_DIJOFS_X,
            dwHow        = di.DIPH_BYOFFSET,
        },
        lMin = -500,
        lMax =  500,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_RANGE, &rng_x.diph), di.DI_OK)

    rng_get_x := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_X, dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_RANGE, &rng_get_x.diph), di.DI_OK)
    testing.expect_value(t, rng_get_x.lMin, di.LONG(-500))
    testing.expect_value(t, rng_get_x.lMax, di.LONG(500))

    // Y axis must still have default [0, 65535].
    rng_get_y := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_Y, dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_RANGE, &rng_get_y.diph), di.DI_OK)
    testing.expect_value(t, rng_get_y.lMin, di.LONG(0))
    testing.expect_value(t, rng_get_y.lMax, di.LONG(65535))

    // Verify DIPH_BYID (Rx = axis instance 3) and DIPH_BYUSAGE (Ry = Generic Desktop 0x01 / Usage 0x34).
    rx_id    := di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(3)
    ry_usage := di.DWORD((0x01 << 16) | 0x34)

    rng_rx := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = rx_id, dwHow = di.DIPH_BYID},
        lMin = -100,
        lMax =  100,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_RANGE, &rng_rx.diph), di.DI_OK)
    rng_rx_ofs := di.DIPROPRANGE{
        diph = {dwSize = size_of(di.DIPROPRANGE), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_RX, dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_RANGE, &rng_rx_ofs.diph), di.DI_OK)
    testing.expect_value(t, rng_rx_ofs.lMin, di.LONG(-100))
    testing.expect_value(t, rng_rx_ofs.lMax, di.LONG(100))

    // DIPROP_DEADZONE via DIPH_BYUSAGE.
    dz_ry := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = ry_usage, dwHow = di.DIPH_BYUSAGE},
        dwData = 1500,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_DEADZONE, &dz_ry.diph), di.DI_OK)
    dz_ry_get := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_RY, dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_DEADZONE, &dz_ry_get.diph), di.DI_OK)
    testing.expect_value(t, dz_ry_get.dwData, di.DWORD(1500))

    // DIPROP_SATURATION via DIPH_BYID.
    sat_rx := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = rx_id, dwHow = di.DIPH_BYID},
        dwData = 8500,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_SATURATION, &sat_rx.diph), di.DI_OK)
    sat_rx_get := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = rx_id, dwHow = di.DIPH_BYID},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_SATURATION, &sat_rx_get.diph), di.DI_OK)
    testing.expect_value(t, sat_rx_get.dwData, di.DWORD(8500))

    // DIPROP_APPDATA via DIPH_BYOFFSET.
    ad_set := di.DIPROPPOINTER{
        diph = {dwSize = size_of(di.DIPROPPOINTER), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_Z, dwHow = di.DIPH_BYOFFSET},
        uData = uintptr(0xCAFEBABE),
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_APPDATA, &ad_set.diph), di.DI_OK)
    ad_get := di.DIPROPPOINTER{
        diph = {dwSize = size_of(di.DIPROPPOINTER), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = (0x01 << 16) | 0x32, dwHow = di.DIPH_BYUSAGE},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_APPDATA, &ad_get.diph), di.DI_OK)
    testing.expect_value(t, ad_get.uData, uintptr(0xCAFEBABE))

    // DIPROP_CALIBRATION via DIPH_BYOFFSET.
    cal_set := di.DIPROPCAL{
        diph = {dwSize = size_of(di.DIPROPCAL), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_Y, dwHow = di.DIPH_BYOFFSET},
        lMin    = 10,
        lCenter = 128,
        lMax    = 245,
    }
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_CALIBRATION, &cal_set.diph), di.DI_OK)
    cal_get := di.DIPROPCAL{
        diph = {dwSize = size_of(di.DIPROPCAL), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(1), dwHow = di.DIPH_BYID},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_CALIBRATION, &cal_get.diph), di.DI_OK)
    testing.expect_value(t, cal_get.lMin, di.LONG(10))
    testing.expect_value(t, cal_get.lCenter, di.LONG(128))
    testing.expect_value(t, cal_get.lMax, di.LONG(245))

    // DIPROP_CPOINTS via DIPH_BYUSAGE (Z axis).
    cp_set := di.DIPROPCPOINTS{
        diph = {dwSize = size_of(di.DIPROPCPOINTS), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = (0x01 << 16) | 0x32, dwHow = di.DIPH_BYUSAGE},
        dwCPointsNum = 3,
    }
    cp_set.cp[0] = {lP = 0, dwLog = 0}
    cp_set.cp[1] = {lP = 128, dwLog = 5000}
    cp_set.cp[2] = {lP = 255, dwLog = 10000}
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_CPOINTS, &cp_set.diph), di.DI_OK)
    cp_get := di.DIPROPCPOINTS{
        diph = {dwSize = size_of(di.DIPROPCPOINTS), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = PARITY_DIJOFS_Z, dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_CPOINTS, &cp_get.diph), di.DI_OK)
    testing.expect_value(t, cp_get.dwCPointsNum, di.DWORD(3))
    testing.expect_value(t, cp_get.cp[1].lP, di.LONG(128))
    testing.expect_value(t, cp_get.cp[1].dwLog, di.DWORD(5000))

    // Device properties: CALIBRATIONMODE, AUTOCENTER, FFLOAD, USERNAME, TYPENAME, GETPORTDISPLAYNAME.
    dw_prop := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
    }
    dw_prop.dwData = di.DIPROPCALIBRATIONMODE_RAW
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_CALIBRATIONMODE, &dw_prop.diph), di.DI_OK)
    dw_prop.dwData = 99
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_CALIBRATIONMODE, &dw_prop.diph), di.DI_OK)
    testing.expect_value(t, dw_prop.dwData, di.DIPROPCALIBRATIONMODE_RAW)

    dw_prop.dwData = di.DIPROPAUTOCENTER_OFF
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_AUTOCENTER, &dw_prop.diph), di.DI_OK)
    dw_prop.dwData = 99
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_AUTOCENTER, &dw_prop.diph), di.DI_OK)
    testing.expect_value(t, dw_prop.dwData, di.DIPROPAUTOCENTER_OFF)

    dw_prop.dwData = 99
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_FFLOAD, &dw_prop.diph), di.DI_OK)
    testing.expect_value(t, dw_prop.dwData, di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_FFLOAD, &dw_prop.diph), di.DIERR_READONLY)

    str_prop := di.DIPROPSTRING{
        diph = {dwSize = size_of(di.DIPROPSTRING), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
    }
    utf16_from_ascii(str_prop.wsz[:], "PlayerOne")
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_USERNAME, &str_prop.diph), di.DI_OK)
    str_prop.wsz = {}
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_USERNAME, &str_prop.diph), di.DI_OK)
    testing.expect(t, utf16_eq_ascii(str_prop.wsz[:], "PlayerOne"))

    str_prop.wsz = {}
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_TYPENAME, &str_prop.diph), di.DI_OK)
    testing.expect(t, utf16_eq_ascii(str_prop.wsz[:], "VID_054C&PID_09CC"))

    str_prop.wsz = {}
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_GETPORTDISPLAYNAME, &str_prop.diph), di.DI_OK)
    testing.expect(t, utf16_len(str_prop.wsz[:]) > 0)
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_GETPORTDISPLAYNAME, &str_prop.diph), di.DIERR_READONLY)

    // Verify per-object range isolation on actual GetDeviceState in cooked mode.
    dw_prop.dwData = di.DIPROPCALIBRATIONMODE_COOKED
    testing.expect_value(t, pad.lpVtbl.SetProperty(pad, di.DIPROP_CALIBRATIONMODE, &dw_prop.diph), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.Acquire(pad), di.DI_OK)
    r := make_ds4_report(255, 245, 128, 128)
    testing.expect(t, di.inject_dualshock_report(pad, r[:]))
    js2: di.DIJOYSTATE2
    testing.expect_value(t, pad.lpVtbl.GetDeviceState(pad, size_of(js2), &js2), di.DI_OK)
    testing.expect_value(t, js2.lX, di.LONG(500))
    testing.expect_value(t, js2.lY, di.LONG(65535)) // Y unaffected by X range & calibrated max=245
    testing.expect_value(t, pad.lpVtbl.Unacquire(pad), di.DI_OK)

    // Keyboard DIPROP_KEYNAME & DIPROP_SCANCODE.
    guid_kbd := di.GUID_SysKeyboard
    kbd: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_kbd, &kbd, nil), di.DI_OK)

    kn := di.DIPROPSTRING{
        diph = {dwSize = size_of(di.DIPROPSTRING), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = di.DWORD(di.DIK_W), dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, kbd.lpVtbl.GetProperty(kbd, di.DIPROP_KEYNAME, &kn.diph), di.DI_OK)
    testing.expect(t, utf16_len(kn.wsz[:]) > 0)

    sc := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = di.DWORD(di.DIK_W), dwHow = di.DIPH_BYOFFSET},
    }
    testing.expect_value(t, kbd.lpVtbl.GetProperty(kbd, di.DIPROP_SCANCODE, &sc.diph), di.DI_OK)
    testing.expect_value(t, sc.dwData, di.DWORD(di.DIK_W))

    // Also via keyboard HID usage (0x07, 0x1A -> DIK_W).
    sc_u := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwObj = (0x07 << 16) | 0x1A, dwHow = di.DIPH_BYUSAGE},
    }
    testing.expect_value(t, kbd.lpVtbl.GetProperty(kbd, di.DIPROP_SCANCODE, &sc_u.diph), di.DI_OK)
    testing.expect_value(t, sc_u.dwData, di.DWORD(di.DIK_W))

    testing.expect_value(t, kbd.lpVtbl.Release(kbd), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

// ============================================================================
// 3. Keyboard EnumObjects, GetObjectInfo (A/W), FindDevice (A/W), coop level
// ============================================================================

@(private="file")
count_obj_cb_a :: proc "stdcall" (lpddoi: ^di.DIDEVICEOBJECTINSTANCEA, pvRef: di.LPVOID) -> di.BOOL {
    _ = lpddoi
    (cast(^int)pvRef)^ += 1
    return di.DIENUM_CONTINUE
}

@(test)
test_keyboard_enum_objects_get_object_info_find_device_and_coop :: proc(t: ^testing.T) {
    g_parity_fg_ok = true
    b.set_test_foreground_check(nil)
    defer {
        g_parity_fg_ok = true
        b.set_test_foreground_check(nil)
    }

    iid_a := di.IID_IDirectInput8A
    raw_a: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_a, &raw_a, nil), di.DI_OK)
    di8a := cast(^di.IDirectInput8A)raw_a

    iid_w := di.IID_IDirectInput8W
    raw_w: di.LPVOID
    testing.expect_value(t, di8a.lpVtbl.QueryInterface(di8a, &iid_w, &raw_w), di.S_OK)
    di8w := cast(^di.IDirectInput8W)raw_w

    // FindDevice (A/W)
    cls_all := di.GUID{}
    found: di.GUID
    testing.expect_value(t, di8a.lpVtbl.FindDevice(di8a, &cls_all, "DualShock 4", &found), di.DI_OK)
    testing.expect_value(t, found, di.GUID_DualShock4)
    found = {}
    testing.expect_value(t, di8a.lpVtbl.FindDevice(di8a, &cls_all, "Keyboard", &found), di.DI_OK)
    testing.expect_value(t, found, di.GUID_SysKeyboard)
    testing.expect_value(t, di8a.lpVtbl.FindDevice(di8a, &cls_all, "NoSuchDeviceXYZ", &found), di.DIERR_OBJECTNOTFOUND)

    w_ds4: [32]di.WCHAR
    utf16_from_ascii(w_ds4[:], "DualShock 4")
    w_kbd: [32]di.WCHAR
    utf16_from_ascii(w_kbd[:], "Keyboard")
    w_bad: [32]di.WCHAR
    utf16_from_ascii(w_bad[:], "MissingController")
    found = {}
    testing.expect_value(t, di8w.lpVtbl.FindDevice(di8w, &cls_all, &w_ds4[0], &found), di.DI_OK)
    testing.expect_value(t, found, di.GUID_DualShock4)
    found = {}
    testing.expect_value(t, di8w.lpVtbl.FindDevice(di8w, &cls_all, &w_kbd[0], &found), di.DI_OK)
    testing.expect_value(t, found, di.GUID_SysKeyboard)
    testing.expect_value(t, di8w.lpVtbl.FindDevice(di8w, &cls_all, &w_bad[0], &found), di.DIERR_OBJECTNOTFOUND)

    // Keyboard EnumObjects > 50
    guid_kbd := di.GUID_SysKeyboard
    kbd_a: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_kbd, &kbd_a, nil), di.DI_OK)
    kbd_count := 0
    testing.expect_value(t, kbd_a.lpVtbl.EnumObjects(kbd_a, count_obj_cb_a, &kbd_count, di.DIDFT_ALL), di.DI_OK)
    testing.expect(t, kbd_count > 50)

    // QI for Keyboard W
    iid_dw := di.IID_IDirectInputDevice8W
    raw_kbd_w: di.LPVOID
    testing.expect_value(t, kbd_a.lpVtbl.QueryInterface(kbd_a, &iid_dw, &raw_kbd_w), di.S_OK)
    kbd_w := cast(^di.IDirectInputDevice8W)raw_kbd_w

    // GetObjectInfo (A/W) on Keyboard across BYOFFSET, BYID, BYUSAGE
    oi_a: di.DIDEVICEOBJECTINSTANCEA
    oi_w: di.DIDEVICEOBJECTINSTANCEW
    oi_a.dwSize = size_of(di.DIDEVICEOBJECTINSTANCEA)
    oi_w.dwSize = size_of(di.DIDEVICEOBJECTINSTANCEW)

    testing.expect_value(t, kbd_a.lpVtbl.GetObjectInfo(kbd_a, &oi_a, di.DWORD(di.DIK_SPACE), di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, oi_a.guidType, di.GUID_Key)
    testing.expect_value(t, oi_a.dwOfs, di.DWORD(di.DIK_SPACE))

    testing.expect_value(t, kbd_a.lpVtbl.GetObjectInfo(kbd_a, &oi_a, di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(u32(di.DIK_SPACE)), di.DIPH_BYID), di.DI_OK)
    testing.expect_value(t, oi_a.dwOfs, di.DWORD(di.DIK_SPACE))

    testing.expect_value(t, kbd_w.lpVtbl.GetObjectInfo(kbd_w, &oi_w, (0x07 << 16) | 0x2C, di.DIPH_BYUSAGE), di.DI_OK) // 0x2C = Space
    testing.expect_value(t, oi_w.guidType, di.GUID_Key)
    testing.expect_value(t, oi_w.dwOfs, di.DWORD(di.DIK_SPACE))

    // Mouse GetObjectInfo (A/W) across BYOFFSET, BYID, BYUSAGE
    guid_mouse := di.GUID_SysMouse
    mouse_a: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_mouse, &mouse_a, nil), di.DI_OK)
    raw_mouse_w: di.LPVOID
    testing.expect_value(t, mouse_a.lpVtbl.QueryInterface(mouse_a, &iid_dw, &raw_mouse_w), di.S_OK)
    mouse_w := cast(^di.IDirectInputDevice8W)raw_mouse_w

    testing.expect_value(t, mouse_a.lpVtbl.GetObjectInfo(mouse_a, &oi_a, PARITY_DIMOFS_X, di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, oi_a.guidType, di.GUID_XAxis)
    testing.expect_value(t, mouse_a.lpVtbl.GetObjectInfo(mouse_a, &oi_a, di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(0), di.DIPH_BYID), di.DI_OK)
    testing.expect_value(t, oi_a.dwOfs, PARITY_DIMOFS_BUTTON0)
    testing.expect_value(t, mouse_w.lpVtbl.GetObjectInfo(mouse_w, &oi_w, (0x01 << 16) | 0x31, di.DIPH_BYUSAGE), di.DI_OK)
    testing.expect_value(t, oi_w.guidType, di.GUID_YAxis)
    testing.expect_value(t, oi_w.dwOfs, PARITY_DIMOFS_Y)

    // Gamepad GetObjectInfo (A/W) across BYOFFSET, BYID, BYUSAGE
    guid_ds4 := di.GUID_DualShock4
    pad_a: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_ds4, &pad_a, nil), di.DI_OK)
    raw_pad_w: di.LPVOID
    testing.expect_value(t, pad_a.lpVtbl.QueryInterface(pad_a, &iid_dw, &raw_pad_w), di.S_OK)
    pad_w := cast(^di.IDirectInputDevice8W)raw_pad_w

    testing.expect_value(t, pad_a.lpVtbl.GetObjectInfo(pad_a, &oi_a, PARITY_DIJOFS_POV0, di.DIPH_BYOFFSET), di.DI_OK)
    testing.expect_value(t, oi_a.guidType, di.GUID_POV)
    testing.expect_value(t, pad_a.lpVtbl.GetObjectInfo(pad_a, &oi_a, di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(0), di.DIPH_BYID), di.DI_OK)
    testing.expect_value(t, oi_a.guidType, di.GUID_XAxis)
    testing.expect_value(t, pad_w.lpVtbl.GetObjectInfo(pad_w, &oi_w, (0x09 << 16) | 2, di.DIPH_BYUSAGE), di.DI_OK)
    testing.expect_value(t, oi_w.guidType, di.GUID_Button)
    testing.expect_value(t, oi_w.dwOfs, PARITY_DIJOFS_BUTTON0 + 1)

    // SetCooperativeLevel validation
    fake_hwnd := di.HWND(uintptr(0x1234))
    testing.expect_value(t, kbd_a.lpVtbl.SetCooperativeLevel(kbd_a, fake_hwnd, di.DISCL_EXCLUSIVE | di.DISCL_BACKGROUND), di.E_INVALIDARG)
    testing.expect_value(t, kbd_a.lpVtbl.SetCooperativeLevel(kbd_a, nil, di.DISCL_FOREGROUND | di.DISCL_NONEXCLUSIVE), di.E_INVALIDARG)
    testing.expect_value(t, kbd_a.lpVtbl.SetCooperativeLevel(kbd_a, fake_hwnd, di.DISCL_FOREGROUND | di.DISCL_NONEXCLUSIVE), di.DI_OK)

    // Foreground loss -> DIERR_INPUTLOST on Poll & GetDeviceState
    b.set_test_foreground_check(parity_fg_check)
    g_parity_fg_ok = true
    testing.expect_value(t, kbd_a.lpVtbl.Acquire(kbd_a), di.DI_OK)

    g_parity_fg_ok = false
    testing.expect_value(t, kbd_a.lpVtbl.Poll(kbd_a), di.DIERR_INPUTLOST)

    // Re-acquire when foreground returns, then lose foreground before GetDeviceState.
    g_parity_fg_ok = true
    testing.expect_value(t, kbd_a.lpVtbl.Acquire(kbd_a), di.DI_OK)
    g_parity_fg_ok = false
    keys: [256]u8
    testing.expect_value(t, kbd_a.lpVtbl.GetDeviceState(kbd_a, size_of(keys), &keys[0]), di.DIERR_INPUTLOST)

    testing.expect_value(t, pad_w.lpVtbl.Release(pad_w), di.DWORD(1))
    testing.expect_value(t, pad_a.lpVtbl.Release(pad_a), di.DWORD(0))
    testing.expect_value(t, mouse_w.lpVtbl.Release(mouse_w), di.DWORD(1))
    testing.expect_value(t, mouse_a.lpVtbl.Release(mouse_a), di.DWORD(0))
    testing.expect_value(t, kbd_w.lpVtbl.Release(kbd_w), di.DWORD(1))
    testing.expect_value(t, kbd_a.lpVtbl.Release(kbd_a), di.DWORD(0))
    testing.expect_value(t, di8w.lpVtbl.Release(di8w), di.DWORD(1))
    testing.expect_value(t, di8a.lpVtbl.Release(di8a), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

// ============================================================================
// 4. Force feedback: all 12 types, mixing, envelope, pause, escape, .ffe I/O
// ============================================================================

@(private="file")
Enum_Created_Ctx :: struct {
    count: int,
    ptrs:  [8]^di.IDirectInputEffect,
}

@(private="file")
enum_created_cb :: proc "stdcall" (peff: ^di.IDirectInputEffect, pvRef: di.LPVOID) -> di.BOOL {
    ctx := cast(^Enum_Created_Ctx)pvRef
    if ctx.count < len(ctx.ptrs) {
        ctx.ptrs[ctx.count] = peff
    }
    ctx.count += 1
    return di.DIENUM_CONTINUE
}

@(private="file")
FFE_Test_Ctx :: struct {
    count:      int,
    guid:       di.GUID,
    name:       [di.MAX_PATH]u8,
    duration:   di.DWORD,
    gain:       di.DWORD,
    magnitude:  di.LONG,
    has_env:    bool,
    atk_level:  di.DWORD,
    fade_level: di.DWORD,
}

@(private="file")
enum_ffe_cb :: proc "stdcall" (fe: ^di.DIFILEEFFECT, pvRef: di.LPVOID) -> di.BOOL {
    ctx := cast(^FFE_Test_Ctx)pvRef
    ctx.count += 1
    ctx.guid = fe.GuidEffect
    ctx.name = fe.szFriendlyName
    if fe.lpDiEffect != nil {
        ctx.duration = fe.lpDiEffect.dwDuration
        ctx.gain     = fe.lpDiEffect.dwGain
        if fe.lpDiEffect.lpEnvelope != nil {
            env := cast(^di.DIENVELOPE)fe.lpDiEffect.lpEnvelope
            ctx.has_env    = true
            ctx.atk_level  = env.dwAttackLevel
            ctx.fade_level = env.dwFadeLevel
        }
        if fe.lpDiEffect.lpvTypeSpecificParams != nil && fe.lpDiEffect.cbTypeSpecificParams >= size_of(di.DICONSTANTFORCE) {
            ctx.magnitude = (cast(^di.DICONSTANTFORCE)fe.lpDiEffect.lpvTypeSpecificParams).lMagnitude
        }
    }
    return di.DIENUM_CONTINUE
}

@(test)
test_ff_all_12_types_mixing_envelope_pause_escape_and_ffe :: proc(t: ^testing.T) {
    tmp_ffe :: "/tmp/dxinput_test_ff.ffe"
    defer {
        _ = os.remove(tmp_ffe)
    }

    iid := di.IID_IDirectInput8A
    raw: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid, &raw, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw

    guid_ds4 := di.GUID_DualShock4
    pad: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds4, &pad, nil), di.DI_OK)

    // 1. Verify GetEffectInfo & CreateEffect for all 12 standard effect GUIDs.
    all_guids := [12]di.GUID{
        di.GUID_ConstantForce,
        di.GUID_RampForce,
        di.GUID_Square,
        di.GUID_Sine,
        di.GUID_Triangle,
        di.GUID_SawtoothUp,
        di.GUID_SawtoothDown,
        di.GUID_Spring,
        di.GUID_Damper,
        di.GUID_Inertia,
        di.GUID_Friction,
        di.GUID_CustomForce,
    }
    for i in 0 ..< len(all_guids) {
        g := all_guids[i]
        info: di.DIEFFECTINFOA
        info.dwSize = size_of(di.DIEFFECTINFOA)
        testing.expect_value(t, pad.lpVtbl.GetEffectInfo(pad, &info, &g), di.DI_OK)
        testing.expect_value(t, info.guid, g)
        testing.expect(t, info.tszName[0] != 0)

        e: ^di.IDirectInputEffect
        testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &g, nil, &e, nil), di.DI_OK)
        testing.expect(t, e != nil)
        testing.expect_value(t, e.lpVtbl.Release(e), di.DWORD(0))
    }

    // 2. Full SetParameters / GetParameters round-trip (ConstantForce + envelope + axes + directions).
    guid_cf := di.GUID_ConstantForce
    eff1: ^di.IDirectInputEffect
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &guid_cf, nil, &eff1, nil), di.DI_OK)

    axes := [2]di.DWORD{PARITY_DIJOFS_X, PARITY_DIJOFS_Y}
    dirs := [2]di.LONG{1000, -500}
    env_in := di.DIENVELOPE{
        dwSize        = size_of(di.DIENVELOPE),
        dwAttackLevel = 2000,
        dwAttackTime  = 50000,
        dwFadeLevel   = 1000,
        dwFadeTime    = 80000,
    }
    cf_in := di.DICONSTANTFORCE{lMagnitude = 2500}
    params_in := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        dwFlags               = di.DIEFF_CARTESIAN | di.DIEFF_OBJECTOFFSETS,
        dwDuration            = 5_000_000,
        dwSamplePeriod        = 1000,
        dwGain                = 10000,
        dwTriggerButton       = di.DIEB_NOTRIGGER,
        cAxes                 = 2,
        rgdwAxes              = &axes[0],
        rglDirection          = &dirs[0],
        lpEnvelope            = &env_in,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf_in,
        dwStartDelay          = 0,
    }
    testing.expect_value(t, eff1.lpVtbl.SetParameters(eff1, &params_in, di.DIEP_ALLPARAMS), di.DI_OK)

    axes_out: [2]di.DWORD
    dirs_out: [2]di.LONG
    env_out := di.DIENVELOPE{dwSize = size_of(di.DIENVELOPE)}
    cf_out: di.DICONSTANTFORCE
    params_out := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        cAxes                 = 2,
        rgdwAxes              = &axes_out[0],
        rglDirection          = &dirs_out[0],
        lpEnvelope            = &env_out,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf_out,
    }
    testing.expect_value(t, eff1.lpVtbl.GetParameters(eff1, &params_out, di.DIEP_ALLPARAMS), di.DI_OK)
    testing.expect_value(t, params_out.dwDuration, di.DWORD(5_000_000))
    testing.expect_value(t, params_out.dwSamplePeriod, di.DWORD(1000))
    testing.expect_value(t, params_out.dwGain, di.DWORD(10000))
    testing.expect_value(t, axes_out[0], PARITY_DIJOFS_X)
    testing.expect_value(t, axes_out[1], PARITY_DIJOFS_Y)
    testing.expect_value(t, dirs_out[0], di.LONG(1000))
    testing.expect_value(t, dirs_out[1], di.LONG(-500))
    testing.expect_value(t, env_out.dwAttackLevel, di.DWORD(2000))
    testing.expect_value(t, env_out.dwAttackTime, di.DWORD(50000))
    testing.expect_value(t, env_out.dwFadeLevel, di.DWORD(1000))
    testing.expect_value(t, env_out.dwFadeTime, di.DWORD(80000))
    testing.expect_value(t, cf_out.lMagnitude, di.LONG(2500))

    // 3. Multi-effect mixing: two 25% ConstantForce effects (no envelope) sum to ~50%.
    env_none_in := di.DIEFFECT{
        dwSize     = size_of(di.DIEFFECT),
        lpEnvelope = nil,
    }
    testing.expect_value(t, eff1.lpVtbl.SetParameters(eff1, &env_none_in, di.DIEP_ENVELOPE), di.DI_OK)

    eff2: ^di.IDirectInputEffect
    cf2 := di.DICONSTANTFORCE{lMagnitude = 2500}
    p2 := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        dwFlags               = di.DIEFF_CARTESIAN | di.DIEFF_OBJECTOFFSETS,
        dwDuration            = di.INFINITE_DURATION,
        dwGain                = 10000,
        dwTriggerButton       = di.DIEB_NOTRIGGER,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf2,
    }
    testing.expect_value(t, pad.lpVtbl.CreateEffect(pad, &guid_cf, &p2, &eff2, nil), di.DI_OK)

    // EnumCreatedEffectObjects should list both live effects.
    ec_ctx: Enum_Created_Ctx
    testing.expect_value(t, pad.lpVtbl.EnumCreatedEffectObjects(pad, rawptr(enum_created_cb), &ec_ctx, 0), di.DI_OK)
    testing.expect_value(t, ec_ctx.count, 2)

    testing.expect_value(t, eff1.lpVtbl.Start(eff1, 1, 0), di.DI_OK)
    testing.expect_value(t, eff2.lpVtbl.Start(eff2, 1, 0), di.DI_OK)

    mix_out := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, len(mix_out), 32)
    // 25% + 25% = 50% of 255 ≈ 127 (allow small rounding tolerance).
    testing.expect(t, mix_out[4] >= 120 && mix_out[4] <= 135)
    testing.expect(t, mix_out[5] >= 120 && mix_out[5] <= 135)

    // DIPROP_FFLOAD should reflect ~50% active load.
    ff_load := di.DIPROPDWORD{
        diph = {dwSize = size_of(di.DIPROPDWORD), dwHeaderSize = size_of(di.DIPROPHEADER), dwHow = di.DIPH_DEVICE},
    }
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_FFLOAD, &ff_load.diph), di.DI_OK)
    testing.expect(t, ff_load.dwData >= 45 && ff_load.dwData <= 55)

    // DIES_SOLO stops other effects.
    testing.expect_value(t, eff1.lpVtbl.Start(eff1, 1, di.DIES_SOLO), di.DI_OK)
    st1, st2: di.DWORD
    testing.expect_value(t, eff1.lpVtbl.GetEffectStatus(eff1, &st1), di.DI_OK)
    testing.expect_value(t, eff2.lpVtbl.GetEffectStatus(eff2, &st2), di.DI_OK)
    testing.expect_value(t, st1, di.DIEGES_PLAYING)
    testing.expect_value(t, st2, di.DWORD(0))

    // DISFFC_PAUSE / CONTINUE / STOPALL / RESET
    ff_state: di.DWORD
    testing.expect_value(t, pad.lpVtbl.SendForceFeedbackCommand(pad, di.DISFFC_PAUSE), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.GetForceFeedbackState(pad, &ff_state), di.DI_OK)
    testing.expect(t, (ff_state & di.DIGFFS_PAUSED) != 0)
    paused_out := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, paused_out[4], u8(0))
    testing.expect_value(t, paused_out[5], u8(0))

    testing.expect_value(t, pad.lpVtbl.SendForceFeedbackCommand(pad, di.DISFFC_CONTINUE), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.GetForceFeedbackState(pad, &ff_state), di.DI_OK)
    testing.expect(t, (ff_state & di.DIGFFS_PAUSED) == 0)
    resumed_out := di.get_last_ds4_output_report(pad)
    testing.expect(t, resumed_out[4] >= 60 && resumed_out[4] <= 70)

    testing.expect_value(t, pad.lpVtbl.SendForceFeedbackCommand(pad, di.DISFFC_STOPALL), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.GetForceFeedbackState(pad, &ff_state), di.DI_OK)
    testing.expect(t, (ff_state & di.DIGFFS_STOPPED) != 0)
    testing.expect_value(t, pad.lpVtbl.GetProperty(pad, di.DIPROP_FFLOAD, &ff_load.diph), di.DI_OK)
    testing.expect_value(t, ff_load.dwData, di.DWORD(0))

    testing.expect_value(t, pad.lpVtbl.SendForceFeedbackCommand(pad, di.DISFFC_RESET), di.DI_OK)
    testing.expect_value(t, pad.lpVtbl.GetForceFeedbackState(pad, &ff_state), di.DI_OK)
    testing.expect(t, (ff_state & di.DIGFFS_ACTUATORSON) != 0)

    // 4. Escape commands: 0x01 (lightbar RGB), 0x02 (player LEDs), 0x03 (adaptive triggers), unknown -> E_NOTIMPL.
    rgb := [3]u8{0x12, 0x34, 0x56}
    esc := di.DIEFFESCAPE{
        dwSize      = size_of(di.DIEFFESCAPE),
        dwCommand   = 0x01,
        lpvInBuffer = &rgb[0],
        cbInBuffer  = len(rgb),
    }
    testing.expect_value(t, pad.lpVtbl.Escape(pad, &esc), di.DI_OK)
    ds4_led_out := di.get_last_ds4_output_report(pad)
    testing.expect_value(t, ds4_led_out[6], u8(0x12))
    testing.expect_value(t, ds4_led_out[7], u8(0x34))
    testing.expect_value(t, ds4_led_out[8], u8(0x56))

    esc.dwCommand = 0x99
    testing.expect_value(t, pad.lpVtbl.Escape(pad, &esc), di.E_NOTIMPL)

    // DualSense adaptive triggers (0x03) and player LEDs (0x02) + RGB (0x01).
    guid_ds5 := di.GUID_DualSense
    ds5: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8.lpVtbl.CreateDevice(di8, &guid_ds5, &ds5, nil), di.DI_OK)
    esc.dwCommand = 0x01
    testing.expect_value(t, ds5.lpVtbl.Escape(ds5, &esc), di.DI_OK)
    pled := u8(0x0A)
    esc.dwCommand   = 0x02
    esc.lpvInBuffer = &pled
    esc.cbInBuffer  = 1
    testing.expect_value(t, ds5.lpVtbl.Escape(ds5, &esc), di.DI_OK)

    trig: [22]u8
    trig[0]  = 0x01 // L2 mode
    trig[1]  = 0x55
    trig[11] = 0x02 // R2 mode
    trig[12] = 0xAA
    esc.dwCommand   = 0x03
    esc.lpvInBuffer = &trig[0]
    esc.cbInBuffer  = len(trig)
    testing.expect_value(t, ds5.lpVtbl.Escape(ds5, &esc), di.DI_OK)

    ds5_out := di.get_last_ds4_output_report(ds5)
    testing.expect_value(t, len(ds5_out), 48)
    testing.expect(t, (ds5_out[1] & 0x0C) == 0x0C) // R2 + L2 valid flags
    testing.expect(t, (ds5_out[2] & 0x10) == 0x10) // player LED valid flag
    testing.expect_value(t, ds5_out[11], u8(0x02))
    testing.expect_value(t, ds5_out[12], u8(0xAA))
    testing.expect_value(t, ds5_out[22], u8(0x01))
    testing.expect_value(t, ds5_out[23], u8(0x55))
    testing.expect_value(t, ds5_out[44], u8(0x0A))
    testing.expect_value(t, ds5_out[45], u8(0x12))
    testing.expect_value(t, ds5_out[46], u8(0x34))
    testing.expect_value(t, ds5_out[47], u8(0x56))

    // 5. WriteEffectToFile + EnumEffectsInFile round-trip.
    ffe_eff := di.DIEFFECT{
        dwSize                = size_of(di.DIEFFECT),
        dwFlags               = di.DIEFF_CARTESIAN | di.DIEFF_OBJECTOFFSETS,
        dwDuration            = 750_000,
        dwGain                = 8800,
        cAxes                 = 2,
        rgdwAxes              = &axes[0],
        rglDirection          = &dirs[0],
        lpEnvelope            = &env_in,
        cbTypeSpecificParams  = size_of(di.DICONSTANTFORCE),
        lpvTypeSpecificParams = &cf_in,
    }
    fe := di.DIFILEEFFECT{
        dwSize     = size_of(di.DIFILEEFFECT),
        GuidEffect = di.GUID_ConstantForce,
        lpDiEffect = &ffe_eff,
    }
    copy_ascii_cstr(fe.szFriendlyName[:], "TestBuzz")
    testing.expect_value(t, pad.lpVtbl.WriteEffectToFile(pad, tmp_ffe, 1, &fe, 0), di.DI_OK)

    ffe_ctx: FFE_Test_Ctx
    testing.expect_value(t, pad.lpVtbl.EnumEffectsInFile(pad, tmp_ffe, rawptr(enum_ffe_cb), &ffe_ctx, 0), di.DI_OK)
    testing.expect_value(t, ffe_ctx.count, 1)
    testing.expect_value(t, ffe_ctx.guid, di.GUID_ConstantForce)
    testing.expect(t, cstr_eq_ascii(ffe_ctx.name[:], "TestBuzz"))
    testing.expect_value(t, ffe_ctx.duration, di.DWORD(750_000))
    testing.expect_value(t, ffe_ctx.gain, di.DWORD(8800))
    testing.expect_value(t, ffe_ctx.magnitude, di.LONG(2500))
    testing.expect(t, ffe_ctx.has_env)
    testing.expect_value(t, ffe_ctx.atk_level, di.DWORD(2000))
    testing.expect_value(t, ffe_ctx.fade_level, di.DWORD(1000))

    testing.expect_value(t, ds5.lpVtbl.Release(ds5), di.DWORD(0))
    testing.expect_value(t, eff2.lpVtbl.Release(eff2), di.DWORD(0))
    testing.expect_value(t, eff1.lpVtbl.Release(eff1), di.DWORD(0))
    testing.expect_value(t, pad.lpVtbl.Release(pad), di.DWORD(0))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

// ============================================================================
// 5. Action Mapping, EnumDevicesBySemantics, ConfigureDevices, GetImageInfo
// ============================================================================

@(private="file")
enum_sem_cb_a :: proc "stdcall" (lpddi: ^di.DIDEVICEINSTANCEA, lpdid: ^di.IDirectInputDevice8A, dwFlags: di.DWORD, dwRemaining: di.DWORD, pvRef: di.LPVOID) -> di.BOOL {
    _ = lpddi
    _ = dwFlags
    _ = dwRemaining
    if lpdid != nil {
        (cast(^int)pvRef)^ += 1
    }
    return di.DIENUM_CONTINUE
}

@(private="file")
cfg_dev_cb :: proc "stdcall" (lpUnk: ^di.IUnknown, pvRef: di.LPVOID) -> di.BOOL {
    _ = lpUnk
    (cast(^bool)pvRef)^ = true
    return di.DIENUM_CONTINUE
}

@(test)
test_action_mapping_and_device_image_info :: proc(t: ^testing.T) {
    iid_a := di.IID_IDirectInput8A
    raw_a: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_a, &raw_a, nil), di.DI_OK)
    di8a := cast(^di.IDirectInput8A)raw_a

    iid_w := di.IID_IDirectInput8W
    raw_w: di.LPVOID
    testing.expect_value(t, di8a.lpVtbl.QueryInterface(di8a, &iid_w, &raw_w), di.S_OK)
    di8w := cast(^di.IDirectInput8W)raw_w

    // Gamepad BuildActionMap (A) & SetActionMap (A)
    guid_ds4 := di.GUID_DualShock4
    pad_a: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_ds4, &pad_a, nil), di.DI_OK)

    acts_pad := [3]di.DIACTIONA{
        {uAppData = 0x101, dwSemantic = di.DIAXIS_ANY_X_1,     lptszActionName = "Steer"},
        {uAppData = 0x102, dwSemantic = di.DIBUTTON_ANY(1),   lptszActionName = "Fire"},
        {uAppData = 0x103, dwSemantic = di.DIHATSWITCH_ANY,   lptszActionName = "DPad"},
    }
    af_pad := di.DIACTIONFORMATA{
        dwSize       = size_of(di.DIACTIONFORMATA),
        dwActionSize = size_of(di.DIACTIONA),
        dwNumActions = len(acts_pad),
        rgoAction    = &acts_pad[0],
        dwBufferSize = 16,
        lAxisMin     = -1000,
        lAxisMax     =  1000,
    }
    testing.expect_value(t, pad_a.lpVtbl.BuildActionMap(pad_a, &af_pad, "Alice", di.DIDBAM_DEFAULT), di.DI_OK)
    testing.expect_value(t, acts_pad[0].guidInstance, di.GUID_DualShock4)
    testing.expect_value(t, acts_pad[0].dwObjID, di.DIDFT_ABSAXIS | di.DIDFT_MAKEINSTANCE(0))
    testing.expect_value(t, acts_pad[0].dwHow, di.DIAH_DEFAULT)
    testing.expect_value(t, acts_pad[1].guidInstance, di.GUID_DualShock4)
    testing.expect_value(t, acts_pad[1].dwObjID, di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(0))
    testing.expect_value(t, acts_pad[1].dwHow, di.DIAH_DEFAULT)
    testing.expect_value(t, acts_pad[2].guidInstance, di.GUID_DualShock4)
    testing.expect_value(t, acts_pad[2].dwObjID, di.DIDFT_POV | di.DIDFT_MAKEINSTANCE(0))
    testing.expect_value(t, acts_pad[2].dwHow, di.DIAH_DEFAULT)

    testing.expect_value(t, pad_a.lpVtbl.SetActionMap(pad_a, &af_pad, "Alice", di.DIDSAM_DEFAULT), di.DI_OK)
    testing.expect_value(t, pad_a.lpVtbl.Acquire(pad_a), di.DI_OK)

    // Inject report changing X, POV0, and Button 0 -> verify uAppData propagates into buffered events.
    r := make_ds4_report(255, 128, 128, 128, 0x10 | 0, 0, 0, 0) // Square (btn 0) + D-pad North (0) + LX=255
    testing.expect(t, di.inject_dualshock_report(pad_a, r[:]))

    ev: [16]di.DIDEVICEOBJECTDATA
    cnt := di.DWORD(len(ev))
    testing.expect_value(t, pad_a.lpVtbl.GetDeviceData(pad_a, size_of(di.DIDEVICEOBJECTDATA), &ev[0], &cnt, 0), di.DI_OK)
    saw_x_ad, saw_btn_ad, saw_pov_ad := false, false, false
    for i in 0 ..< int(cnt) {
        switch ev[i].dwOfs {
        case PARITY_DIJOFS_X:       saw_x_ad   = ev[i].uAppData == 0x101
        case PARITY_DIJOFS_BUTTON0: saw_btn_ad = ev[i].uAppData == 0x102
        case PARITY_DIJOFS_POV0:    saw_pov_ad = ev[i].uAppData == 0x103
        }
    }
    testing.expect(t, saw_x_ad && saw_btn_ad && saw_pov_ad)
    testing.expect_value(t, pad_a.lpVtbl.Unacquire(pad_a), di.DI_OK)

    // Keyboard BuildActionMap (W) with DIKEYBOARD_BASE | DIK_SPACE.
    guid_kbd := di.GUID_SysKeyboard
    kbd_a: ^di.IDirectInputDevice8A
    testing.expect_value(t, di8a.lpVtbl.CreateDevice(di8a, &guid_kbd, &kbd_a, nil), di.DI_OK)
    iid_dw := di.IID_IDirectInputDevice8W
    raw_kbd_w: di.LPVOID
    testing.expect_value(t, kbd_a.lpVtbl.QueryInterface(kbd_a, &iid_dw, &raw_kbd_w), di.S_OK)
    kbd_w := cast(^di.IDirectInputDevice8W)raw_kbd_w

    w_jump: [16]di.WCHAR
    utf16_from_ascii(w_jump[:], "Jump")
    acts_kbd := [1]di.DIACTIONW{
        {uAppData = 0x201, dwSemantic = di.DIKEYBOARD_BASE | di.DWORD(di.DIK_SPACE), lptszActionName = &w_jump[0]},
    }
    af_kbd := di.DIACTIONFORMATW{
        dwSize       = size_of(di.DIACTIONFORMATW),
        dwActionSize = size_of(di.DIACTIONW),
        dwNumActions = len(acts_kbd),
        rgoAction    = &acts_kbd[0],
        dwBufferSize = 8,
    }
    testing.expect_value(t, kbd_w.lpVtbl.BuildActionMap(kbd_w, &af_kbd, nil, di.DIDBAM_DEFAULT), di.DI_OK)
    testing.expect_value(t, acts_kbd[0].guidInstance, di.GUID_SysKeyboard)
    testing.expect_value(t, acts_kbd[0].dwObjID, di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(u32(di.DIK_SPACE)))
    testing.expect_value(t, acts_kbd[0].dwHow, di.DIAH_DEFAULT)

    // EnumDevicesBySemantics (A)
    sem_count := 0
    testing.expect_value(t, di8a.lpVtbl.EnumDevicesBySemantics(di8a, "Alice", &af_pad, rawptr(enum_sem_cb_a), &sem_count, di.DIEDBSFL_ATTACHEDONLY), di.DI_OK)
    testing.expect(t, sem_count >= 2)

    // ConfigureDevices (A) invokes callback and auto-maps unmapped actions.
    cfg_acts := [1]di.DIACTIONA{
        {uAppData = 0x301, dwSemantic = di.DIKEYBOARD_BASE | di.DWORD(di.DIK_SPACE), lptszActionName = "Jump"},
    }
    cfg_af := di.DIACTIONFORMATA{
        dwSize       = size_of(di.DIACTIONFORMATA),
        dwActionSize = size_of(di.DIACTIONA),
        dwNumActions = len(cfg_acts),
        rgoAction    = &cfg_acts[0],
    }
    cfg_params := di.DICONFIGUREDEVICESPARAMSA{
        dwSize      = size_of(di.DICONFIGUREDEVICESPARAMSA),
        dwcFormats  = 1,
        lprgFormats = &cfg_af,
    }
    cb_called := false
    testing.expect_value(t, di8a.lpVtbl.ConfigureDevices(di8a, rawptr(cfg_dev_cb), &cfg_params, 0, &cb_called), di.DI_OK)
    testing.expect(t, cb_called)
    testing.expect_value(t, cfg_acts[0].dwObjID, di.DIDFT_PSHBUTTON | di.DIDFT_MAKEINSTANCE(u32(di.DIK_SPACE)))
    testing.expect_value(t, cfg_acts[0].dwHow, di.DIAH_DEFAULT)

    // GetImageInfo: size query (0), too small (DIERR_MOREDATA), sufficient buffer (DI_OK).
    img_hdr := di.DIDEVICEIMAGEINFOHEADERA{
        dwSize          = size_of(di.DIDEVICEIMAGEINFOHEADERA),
        dwSizeImageInfo = size_of(di.DIDEVICEIMAGEINFOA),
        dwBufferSize    = 0,
    }
    testing.expect_value(t, pad_a.lpVtbl.GetImageInfo(pad_a, &img_hdr), di.DI_OK)
    testing.expect_value(t, img_hdr.dwcViews, di.DWORD(1))
    testing.expect_value(t, img_hdr.dwcAxes, di.DWORD(6))
    testing.expect_value(t, img_hdr.dwcButtons, di.DWORD(14))
    testing.expect_value(t, img_hdr.dwcPOVs, di.DWORD(1))
    testing.expect_value(t, img_hdr.dwBufferUsed, di.DWORD(size_of(di.DIDEVICEIMAGEINFOA)))

    img_arr: [1]di.DIDEVICEIMAGEINFOA
    img_hdr.dwBufferSize       = size_of(di.DIDEVICEIMAGEINFOA) - 1
    img_hdr.lprgImageInfoArray = &img_arr[0]
    testing.expect_value(t, pad_a.lpVtbl.GetImageInfo(pad_a, &img_hdr), di.DIERR_MOREDATA)

    img_hdr.dwBufferSize = size_of(di.DIDEVICEIMAGEINFOA)
    testing.expect_value(t, pad_a.lpVtbl.GetImageInfo(pad_a, &img_hdr), di.DI_OK)
    testing.expect(t, cstr_eq_ascii(img_arr[0].tszImagePath[:], "gamepad.png"))

    testing.expect_value(t, kbd_w.lpVtbl.Release(kbd_w), di.DWORD(1))
    testing.expect_value(t, kbd_a.lpVtbl.Release(kbd_a), di.DWORD(0))
    testing.expect_value(t, pad_a.lpVtbl.Release(pad_a), di.DWORD(0))
    testing.expect_value(t, di8w.lpVtbl.Release(di8w), di.DWORD(1))
    testing.expect_value(t, di8a.lpVtbl.Release(di8a), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}

// ============================================================================
// 6. IDirectInputJoyConfig8 full CRUD
// ============================================================================

@(private="file")
Enum_Types_Ctx :: struct {
    count:      int,
    saw_custom: bool,
}

@(private="file")
enum_types_cb :: proc "stdcall" (pwszType: di.LPCWSTR, pvRef: di.LPVOID) -> di.BOOL {
    ctx := cast(^Enum_Types_Ctx)pvRef
    ctx.count += 1
    if pwszType != nil && utf16_eq_ascii(pwszType[:32], "CUSTOM_PAD_TEST") {
        ctx.saw_custom = true
    }
    return di.DIENUM_CONTINUE
}

@(test)
test_joyconfig8_full_crud :: proc(t: ^testing.T) {
    defer {
        context = runtime.default_context()
        di.jc_store_reset_for_tests()
    }

    iid_a := di.IID_IDirectInput8A
    raw_di: di.LPVOID
    testing.expect_value(t, di.DirectInput8Create(nil, di.DIRECTINPUT_VERSION, &iid_a, &raw_di, nil), di.DI_OK)
    di8 := cast(^di.IDirectInput8A)raw_di

    iid_jc := di.IID_IDirectInputJoyConfig8
    raw_jc: di.LPVOID
    testing.expect_value(t, di8.lpVtbl.QueryInterface(di8, &iid_jc, &raw_jc), di.S_OK)
    jc := cast(^di.IDirectInputJoyConfig8)raw_jc

    // Acquire / SetCooperativeLevel / SendNotify / Unacquire
    testing.expect_value(t, jc.lpVtbl.SetCooperativeLevel(jc, di.HWND(uintptr(0x5555)), di.DISCL_BACKGROUND | di.DISCL_NONEXCLUSIVE), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.Acquire(jc), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.Acquire(jc), di.S_FALSE)
    testing.expect_value(t, jc.lpVtbl.SendNotify(jc), di.DI_OK)

    // SetTypeInfo -> GetTypeInfo -> EnumTypes -> DeleteType
    type_name: [32]di.WCHAR
    utf16_from_ascii(type_name[:], "CUSTOM_PAD_TEST")
    jti_in: di.DIJOYTYPEINFO
    jti_in.dwSize = size_of(di.DIJOYTYPEINFO)
    jti_in.hws.dwFlags = di.JOY_HWS_ISGAMEPAD | di.JOY_HWS_HASZ
    jti_in.hws.dwNumButtons = 12
    utf16_from_ascii(jti_in.wszDisplayName[:], "Custom Test Pad")
    utf16_from_ascii(jti_in.wszHardwareId[:], "HID\\CUSTOM_TEST")
    testing.expect_value(t, jc.lpVtbl.SetTypeInfo(jc, &type_name[0], &jti_in, 0, nil), di.DI_OK)

    jti_out: di.DIJOYTYPEINFO
    jti_out.dwSize = size_of(di.DIJOYTYPEINFO)
    testing.expect_value(t, jc.lpVtbl.GetTypeInfo(jc, &type_name[0], &jti_out, 0), di.DI_OK)
    testing.expect_value(t, jti_out.hws.dwNumButtons, di.DWORD(12))
    testing.expect(t, utf16_eq_ascii(jti_out.wszDisplayName[:], "Custom Test Pad"))
    testing.expect(t, utf16_eq_ascii(jti_out.wszHardwareId[:], "HID\\CUSTOM_TEST"))

    et_ctx: Enum_Types_Ctx
    testing.expect_value(t, jc.lpVtbl.EnumTypes(jc, enum_types_cb, &et_ctx), di.DI_OK)
    testing.expect(t, et_ctx.count >= 4)
    testing.expect(t, et_ctx.saw_custom)

    testing.expect_value(t, jc.lpVtbl.DeleteType(jc, &type_name[0]), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.GetTypeInfo(jc, &type_name[0], &jti_out, 0), di.DIERR_NOTFOUND)

    // SetConfig -> GetConfig -> DeleteConfig
    cfg_in: di.DIJOYCONFIG
    cfg_in.dwSize       = size_of(di.DIJOYCONFIG)
    cfg_in.guidInstance = di.GUID_DualShock4
    cfg_in.dwGain       = 7500
    utf16_from_ascii(cfg_in.wszType[:], "VID_054C&PID_09CC")
    testing.expect_value(t, jc.lpVtbl.SetConfig(jc, 2, &cfg_in, 0), di.DI_OK)

    cfg_out: di.DIJOYCONFIG
    cfg_out.dwSize = size_of(di.DIJOYCONFIG)
    testing.expect_value(t, jc.lpVtbl.GetConfig(jc, 2, &cfg_out, 0), di.DI_OK)
    testing.expect_value(t, cfg_out.guidInstance, di.GUID_DualShock4)
    testing.expect_value(t, cfg_out.dwGain, di.DWORD(7500))
    testing.expect(t, utf16_eq_ascii(cfg_out.wszType[:], "VID_054C&PID_09CC"))

    testing.expect_value(t, jc.lpVtbl.DeleteConfig(jc, 2), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.DeleteConfig(jc, 2), di.DIERR_NOTFOUND)

    // SetUserValues -> GetUserValues
    juv_in: di.DIJOYUSERVALUES
    juv_in.dwSize        = size_of(di.DIJOYUSERVALUES)
    juv_in.ruv.dwTimeOut = 1234
    utf16_from_ascii(juv_in.wszGlobalDriver[:], "dxinput_driver")
    testing.expect_value(t, jc.lpVtbl.SetUserValues(jc, &juv_in, 0), di.DI_OK)

    juv_out: di.DIJOYUSERVALUES
    juv_out.dwSize = size_of(di.DIJOYUSERVALUES)
    testing.expect_value(t, jc.lpVtbl.GetUserValues(jc, &juv_out, 0), di.DI_OK)
    testing.expect_value(t, juv_out.ruv.dwTimeOut, di.DWORD(1234))
    testing.expect(t, utf16_eq_ascii(juv_out.wszGlobalDriver[:], "dxinput_driver"))

    // OpenTypeKey & OpenAppStatusKey
    h_type, h_status: di.HANDLE
    testing.expect_value(t, jc.lpVtbl.OpenTypeKey(jc, &type_name[0], 0, &h_type), di.DI_OK)
    testing.expect(t, h_type != nil)
    testing.expect_value(t, jc.lpVtbl.OpenAppStatusKey(jc, &h_status), di.DI_OK)
    testing.expect(t, h_status != nil)

    testing.expect_value(t, jc.lpVtbl.Unacquire(jc), di.DI_OK)
    testing.expect_value(t, jc.lpVtbl.Release(jc), di.DWORD(1))
    testing.expect_value(t, di8.lpVtbl.Release(di8), di.DWORD(0))
    testing.expect_value(t, di.DllCanUnloadNow(), di.S_OK)
}
