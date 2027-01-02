package dinput8

import b "../backend"

// ============================================================================
// DirectInput 8 per-device and per-object property store (`GetProperty` /
// `SetProperty`), offset/ID/usage resolution, and calibrated axis scaling.
// ============================================================================

Object_Property_Slot :: struct {
    ofs:            DWORD,
    id:             DWORD,
    has_range:      bool,
    range_min:      LONG,
    range_max:      LONG,
    has_deadzone:   bool,
    deadzone:       DWORD,
    has_saturation: bool,
    saturation:     DWORD,
    has_cal:        bool,
    cal_min:        LONG,
    cal_center:     LONG,
    cal_max:        LONG,
    app_data:       uintptr,
    cpoints:        [MAXCPOINTSNUM]CPOINT,
    cpoint_count:   DWORD,
}

Device_Properties :: struct {
    buffer_size:        DWORD,
    axis_mode:          DWORD,
    granularity:        DWORD,
    default_range_min:  LONG,
    default_range_max:  LONG,
    default_deadzone:   DWORD,
    default_saturation: DWORD,
    ff_gain:            DWORD,
    autocenter:         DWORD,
    calibration_mode:   DWORD,
    user_name:          [MAX_PATH]WCHAR,
    type_name:          [MAX_PATH]WCHAR,
    instance_name:      [MAX_PATH]WCHAR,
    product_name:       [MAX_PATH]WCHAR,
    port_display_name:  [MAX_PATH]WCHAR,
    objects:            [dynamic]Object_Property_Slot,
}

props_init :: proc(p: ^Device_Properties, kind: b.Device_Kind, inst_name, prod_name, type_name: string) {
    if p == nil {
        return
    }
    p^ = {}
    p.buffer_size        = DEFAULT_BUFFER_SIZE
    p.axis_mode          = DIPROPAXISMODE_REL if kind == .Mouse else DIPROPAXISMODE_ABS
    p.granularity        = 1
    p.default_range_min  = DEFAULT_RANGE_MIN
    p.default_range_max  = DEFAULT_RANGE_MAX
    p.default_deadzone   = DEFAULT_DEADZONE
    p.default_saturation = DEFAULT_SATURATION
    p.ff_gain            = 10000
    p.autocenter         = DIPROPAUTOCENTER_ON
    p.calibration_mode   = DIPROPCALIBRATIONMODE_COOKED
    copy_utf16_name(p.instance_name[:], inst_name)
    copy_utf16_name(p.product_name[:], prod_name)
    copy_utf16_name(p.type_name[:], type_name)
    switch kind {
    case .Keyboard: copy_utf16_name(p.port_display_name[:], "System Keyboard")
    case .Mouse:    copy_utf16_name(p.port_display_name[:], "System Mouse")
    case .Gamepad:  copy_utf16_name(p.port_display_name[:], "HID Game Controller")
    case .Unknown:  copy_utf16_name(p.port_display_name[:], "HID")
    }
}

props_destroy :: proc(p: ^Device_Properties) {
    if p == nil {
        return
    }
    delete(p.objects)
    p.objects = nil
}

@(private="file")
props_find_object :: proc "contextless" (p: ^Device_Properties, ofs: DWORD) -> ^Object_Property_Slot {
    if p == nil {
        return nil
    }
    for i in 0 ..< len(p.objects) {
        if p.objects[i].ofs == ofs {
            return &p.objects[i]
        }
    }
    return nil
}

props_find_or_create_object :: proc(p: ^Device_Properties, ofs: DWORD) -> ^Object_Property_Slot {
    if p == nil {
        return nil
    }
    if existing := props_find_object(p, ofs); existing != nil {
        return existing
    }
    append(&p.objects, Object_Property_Slot{ofs = ofs})
    return &p.objects[len(p.objects) - 1]
}

@(private="file")
copy_wchar_buf :: proc "contextless" (dst: []WCHAR, src: []WCHAR) {
    if len(dst) == 0 {
        return
    }
    limit := min(len(dst) - 1, len(src))
    n := 0
    for n < limit && src[n] != 0 {
        dst[n] = src[n]
        n += 1
    }
    dst[n] = 0
}

@(private="file")
hid_kbd_usage_to_dik :: proc "contextless" (usage: u16) -> (dik: u8, ok: bool) {
    switch usage {
    case 0x04: return DIK_A, true
    case 0x05: return DIK_B, true
    case 0x06: return DIK_C, true
    case 0x07: return DIK_D, true
    case 0x08: return DIK_E, true
    case 0x09: return DIK_F, true
    case 0x0A: return DIK_G, true
    case 0x0B: return DIK_H, true
    case 0x0C: return DIK_I, true
    case 0x0D: return DIK_J, true
    case 0x0E: return DIK_K, true
    case 0x0F: return DIK_L, true
    case 0x10: return DIK_M, true
    case 0x11: return DIK_N, true
    case 0x12: return DIK_O, true
    case 0x13: return DIK_P, true
    case 0x14: return DIK_Q, true
    case 0x15: return DIK_R, true
    case 0x16: return DIK_S, true
    case 0x17: return DIK_T, true
    case 0x18: return DIK_U, true
    case 0x19: return DIK_V, true
    case 0x1A: return DIK_W, true
    case 0x1B: return DIK_X, true
    case 0x1C: return DIK_Y, true
    case 0x1D: return DIK_Z, true
    case 0x1E: return DIK_1, true
    case 0x1F: return DIK_2, true
    case 0x20: return DIK_3, true
    case 0x21: return DIK_4, true
    case 0x22: return DIK_5, true
    case 0x23: return DIK_6, true
    case 0x24: return DIK_7, true
    case 0x25: return DIK_8, true
    case 0x26: return DIK_9, true
    case 0x27: return DIK_0, true
    case 0x28: return DIK_RETURN, true
    case 0x29: return DIK_ESCAPE, true
    case 0x2A: return DIK_BACK, true
    case 0x2B: return DIK_TAB, true
    case 0x2C: return DIK_SPACE, true
    case 0x2D: return DIK_MINUS, true
    case 0x2E: return DIK_EQUALS, true
    case 0x2F: return DIK_LBRACKET, true
    case 0x30: return DIK_RBRACKET, true
    case 0x31: return DIK_BACKSLASH, true
    case 0x33: return DIK_SEMICOLON, true
    case 0x34: return DIK_APOSTROPHE, true
    case 0x35: return DIK_GRAVE, true
    case 0x36: return DIK_COMMA, true
    case 0x37: return DIK_PERIOD, true
    case 0x38: return DIK_SLASH, true
    case 0x39: return DIK_CAPITAL, true
    case 0x3A: return DIK_F1, true
    case 0x3B: return DIK_F2, true
    case 0x3C: return DIK_F3, true
    case 0x3D: return DIK_F4, true
    case 0x3E: return DIK_F5, true
    case 0x3F: return DIK_F6, true
    case 0x40: return DIK_F7, true
    case 0x41: return DIK_F8, true
    case 0x42: return DIK_F9, true
    case 0x43: return DIK_F10, true
    case 0x44: return DIK_F11, true
    case 0x45: return DIK_F12, true
    case 0x46: return DIK_SYSRQ, true
    case 0x47: return DIK_SCROLL, true
    case 0x48: return DIK_PAUSE, true
    case 0x49: return DIK_INSERT, true
    case 0x4A: return DIK_HOME, true
    case 0x4B: return DIK_PRIOR, true
    case 0x4C: return DIK_DELETE, true
    case 0x4D: return DIK_END, true
    case 0x4E: return DIK_NEXT, true
    case 0x4F: return DIK_RIGHT, true
    case 0x50: return DIK_LEFT, true
    case 0x51: return DIK_DOWN, true
    case 0x52: return DIK_UP, true
    case 0x53: return DIK_NUMLOCK, true
    case 0x54: return DIK_DIVIDE, true
    case 0x55: return DIK_MULTIPLY, true
    case 0x56: return DIK_SUBTRACT, true
    case 0x57: return DIK_ADD, true
    case 0x58: return DIK_NUMPADENTER, true
    case 0x59: return DIK_NUMPAD1, true
    case 0x5A: return DIK_NUMPAD2, true
    case 0x5B: return DIK_NUMPAD3, true
    case 0x5C: return DIK_NUMPAD4, true
    case 0x5D: return DIK_NUMPAD5, true
    case 0x5E: return DIK_NUMPAD6, true
    case 0x5F: return DIK_NUMPAD7, true
    case 0x60: return DIK_NUMPAD8, true
    case 0x61: return DIK_NUMPAD9, true
    case 0x62: return DIK_NUMPAD0, true
    case 0x63: return DIK_DECIMAL, true
    case 0x65: return DIK_APPS, true
    case 0xE0: return DIK_LCONTROL, true
    case 0xE1: return DIK_LSHIFT, true
    case 0xE2: return DIK_LMENU, true
    case 0xE3: return DIK_LWIN, true
    case 0xE4: return DIK_RCONTROL, true
    case 0xE5: return DIK_RSHIFT, true
    case 0xE6: return DIK_RMENU, true
    case 0xE7: return DIK_RWIN, true
    }
    return 0, false
}

props_resolve_offset :: proc "contextless" (kind: b.Device_Kind, fmt: ^Compiled_Data_Format, dwObj: DWORD, dwHow: DWORD) -> (canonical_ofs: DWORD, ok: bool) {
    switch dwHow {
    case DIPH_DEVICE:
        if dwObj == 0 {
            return 0, true
        }
        return 0, false

    case DIPH_BYOFFSET:
        if fmt != nil && fmt.is_custom {
            if canon, _, found := custom_to_canonical_offset(fmt, kind, dwObj); found {
                return canon, true
            }
        }
        if _, found := canonical_offset_to_entry(kind, dwObj); found {
            return dwObj, true
        }
        return 0, false

    case DIPH_BYID:
        raw_type := DIDFT_GETTYPE(dwObj)
        inst := DIDFT_GETINSTANCE(dwObj)
        switch kind {
        case .Keyboard:
            if ((raw_type & DIDFT_BUTTON) != 0 || raw_type == DIDFT_ALL) && inst < 256 {
                return inst, true
            }
        case .Mouse:
            if (raw_type & DIDFT_AXIS) != 0 {
                switch inst {
                case 0: return DIMOFS_X, true
                case 1: return DIMOFS_Y, true
                case 2: return DIMOFS_Z, true
                }
            }
            if (raw_type & DIDFT_BUTTON) != 0 && inst < 8 {
                return DIMOFS_BUTTON0 + inst, true
            }
        case .Gamepad:
            if (raw_type & DIDFT_AXIS) != 0 {
                switch inst {
                case 0: return DIJOFS_X, true
                case 1: return DIJOFS_Y, true
                case 2: return DIJOFS_Z, true
                case 3: return DIJOFS_RX, true
                case 4: return DIJOFS_RY, true
                case 5: return DIJOFS_RZ, true
                case 6: return DIJOFS_SLIDER0, true
                case 7: return DIJOFS_SLIDER1, true
                }
            }
            if (raw_type & DIDFT_POV) != 0 && inst < 4 {
                return DIJOFS_POV0 + inst * 4, true
            }
            if (raw_type & DIDFT_BUTTON) != 0 && inst < 128 {
                return DIJOFS_BUTTON0 + inst, true
            }
        case .Unknown:
        }
        return 0, false

    case DIPH_BYUSAGE:
        usage_page := u16((dwObj >> 16) & 0xFFFF)
        usage := u16(dwObj & 0xFFFF)
        switch usage_page {
        case 0x01: // Generic Desktop
            switch kind {
            case .Mouse:
                switch usage {
                case 0x30: return DIMOFS_X, true
                case 0x31: return DIMOFS_Y, true
                case 0x32, 0x38: return DIMOFS_Z, true
                }
            case .Gamepad:
                switch usage {
                case 0x30: return DIJOFS_X, true
                case 0x31: return DIJOFS_Y, true
                case 0x32: return DIJOFS_Z, true
                case 0x33: return DIJOFS_RX, true
                case 0x34: return DIJOFS_RY, true
                case 0x35: return DIJOFS_RZ, true
                case 0x36: return DIJOFS_SLIDER0, true
                case 0x37: return DIJOFS_SLIDER1, true
                case 0x39: return DIJOFS_POV0, true
                }
            case .Keyboard, .Unknown:
            }
        case 0x09: // Button
            if usage >= 1 && usage <= 128 {
                idx := DWORD(usage - 1)
                if kind == .Mouse && idx < 8 {
                    return DIMOFS_BUTTON0 + idx, true
                }
                if kind == .Gamepad {
                    return DIJOFS_BUTTON0 + idx, true
                }
            }
        case 0x07: // Keyboard / Keypad
            if kind == .Keyboard {
                if dik, dik_ok := hid_kbd_usage_to_dik(usage); dik_ok {
                    return DWORD(dik), true
                }
            }
        }
        return 0, false
    }
    return 0, false
}

@(private="file")
fallback_object_name :: proc "contextless" (kind: b.Device_Kind, canonical_ofs: DWORD) -> string {
    switch kind {
    case .Mouse:
        switch canonical_ofs {
        case DIMOFS_X: return "X Axis"
        case DIMOFS_Y: return "Y Axis"
        case DIMOFS_Z: return "Wheel"
        case:          return "Mouse Button"
        }
    case .Gamepad:
        switch canonical_ofs {
        case DIJOFS_X:       return "X Axis"
        case DIJOFS_Y:       return "Y Axis"
        case DIJOFS_Z:       return "Z Axis"
        case DIJOFS_RX:      return "Rx Axis"
        case DIJOFS_RY:      return "Ry Axis"
        case DIJOFS_RZ:      return "Rz Axis"
        case DIJOFS_SLIDER0: return "Slider 0"
        case DIJOFS_SLIDER1: return "Slider 1"
        case DIJOFS_POV0:    return "POV 0"
        case DIJOFS_POV1:    return "POV 1"
        case DIJOFS_POV2:    return "POV 2"
        case DIJOFS_POV3:    return "POV 3"
        case:                return "Button"
        }
    case .Keyboard, .Unknown:
    }
    return ""
}

props_get :: proc(
    p:           ^Device_Properties,
    kind:        b.Device_Kind,
    guid:        GUID,
    vid, pid:    u16,
    joystick_id: DWORD,
    device_path: string,
    ff_load:     DWORD,
    fmt:         ^Compiled_Data_Format,
    prop:        uintptr,
    pdiph:       ^DIPROPHEADER,
) -> HRESULT {
    if p == nil || pdiph == nil {
        return E_POINTER
    }
    if pdiph.dwHeaderSize != size_of(DIPROPHEADER) {
        return DIERR_INVALIDPARAM
    }

    switch prop {
    case DIPROP_BUFFERSIZE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = p.buffer_size
        return DI_OK

    case DIPROP_AXISMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = p.axis_mode
        return DI_OK

    case DIPROP_GRANULARITY:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE {
            if _, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow); !ok {
                return DIERR_OBJECTNOTFOUND
            }
        }
        (cast(^DIPROPDWORD)pdiph).dwData = p.granularity if p.granularity > 0 else 1
        return DI_OK

    case DIPROP_RANGE, DIPROP_LOGICALRANGE:
        if pdiph.dwSize < size_of(DIPROPRANGE) { return DIERR_INVALIDPARAM }
        pr := cast(^DIPROPRANGE)pdiph
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            pr.lMin = p.default_range_min
            pr.lMax = p.default_range_max
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        if slot := props_find_object(p, ofs); slot != nil && slot.has_range {
            pr.lMin = slot.range_min
            pr.lMax = slot.range_max
        } else {
            pr.lMin = p.default_range_min
            pr.lMax = p.default_range_max
        }
        return DI_OK

    case DIPROP_PHYSICALRANGE:
        if pdiph.dwSize < size_of(DIPROPRANGE) { return DIERR_INVALIDPARAM }
        pr := cast(^DIPROPRANGE)pdiph
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            pr.lMin = DEFAULT_RANGE_MIN
            pr.lMax = DEFAULT_RANGE_MAX
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        if slot := props_find_object(p, ofs); slot != nil && slot.has_cal {
            pr.lMin = slot.cal_min
            pr.lMax = slot.cal_max
        } else {
            pr.lMin = DEFAULT_RANGE_MIN
            pr.lMax = DEFAULT_RANGE_MAX
        }
        return DI_OK

    case DIPROP_DEADZONE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        pdw := cast(^DIPROPDWORD)pdiph
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            pdw.dwData = p.default_deadzone
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        if slot := props_find_object(p, ofs); slot != nil && slot.has_deadzone {
            pdw.dwData = slot.deadzone
        } else {
            pdw.dwData = p.default_deadzone
        }
        return DI_OK

    case DIPROP_SATURATION:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        pdw := cast(^DIPROPDWORD)pdiph
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            pdw.dwData = p.default_saturation
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        if slot := props_find_object(p, ofs); slot != nil && slot.has_saturation {
            pdw.dwData = slot.saturation
        } else {
            pdw.dwData = p.default_saturation
        }
        return DI_OK

    case DIPROP_FFGAIN:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = p.ff_gain
        return DI_OK

    case DIPROP_FFLOAD:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = min(ff_load, 100)
        return DI_OK

    case DIPROP_AUTOCENTER:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = p.autocenter
        return DI_OK

    case DIPROP_CALIBRATIONMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = p.calibration_mode
        return DI_OK

    case DIPROP_CALIBRATION:
        if pdiph.dwSize < size_of(DIPROPCAL) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        pc := cast(^DIPROPCAL)pdiph
        if slot := props_find_object(p, ofs); slot != nil && slot.has_cal {
            pc.lMin    = slot.cal_min
            pc.lCenter = slot.cal_center
            pc.lMax    = slot.cal_max
        } else {
            pc.lMin    = 0
            pc.lCenter = 32767
            pc.lMax    = 65535
        }
        return DI_OK

    case DIPROP_CPOINTS:
        if pdiph.dwSize < size_of(DIPROPCPOINTS) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        pcp := cast(^DIPROPCPOINTS)pdiph
        pcp.dwCPointsNum = 0
        pcp.cp = {}
        if slot := props_find_object(p, ofs); slot != nil && slot.cpoint_count > 0 {
            cnt := min(slot.cpoint_count, DWORD(MAXCPOINTSNUM))
            pcp.dwCPointsNum = cnt
            for i in u32(0) ..< cnt {
                pcp.cp[i] = slot.cpoints[i]
            }
        }
        return DI_OK

    case DIPROP_KEYNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        ps := cast(^DIPROPSTRING)pdiph
        ps.wsz = {}
        if kind == .Keyboard {
            n := b.platform_get_key_name(u8(ofs & 0xFF), ps.wsz[:])
            if n >= 0 && n < len(ps.wsz) {
                ps.wsz[n] = 0
            } else {
                ps.wsz[len(ps.wsz) - 1] = 0
            }
        } else {
            copy_utf16_name(ps.wsz[:], fallback_object_name(kind, ofs))
        }
        return DI_OK

    case DIPROP_SCANCODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        if kind != .Keyboard { return DIERR_UNSUPPORTED }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        (cast(^DIPROPDWORD)pdiph).dwData = b.platform_get_key_scancode(u8(ofs & 0xFF))
        return DI_OK

    case DIPROP_APPDATA:
        if pdiph.dwSize < size_of(DIPROPPOINTER) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        pp := cast(^DIPROPPOINTER)pdiph
        if slot := props_find_object(p, ofs); slot != nil {
            pp.uData = slot.app_data
        } else {
            pp.uData = 0
        }
        return DI_OK

    case DIPROP_USERNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf((cast(^DIPROPSTRING)pdiph).wsz[:], p.user_name[:])
        return DI_OK

    case DIPROP_TYPENAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf((cast(^DIPROPSTRING)pdiph).wsz[:], p.type_name[:])
        return DI_OK

    case DIPROP_INSTANCENAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf((cast(^DIPROPSTRING)pdiph).wsz[:], p.instance_name[:])
        return DI_OK

    case DIPROP_PRODUCTNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf((cast(^DIPROPSTRING)pdiph).wsz[:], p.product_name[:])
        return DI_OK

    case DIPROP_VIDPID:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = DWORD(vid) | (DWORD(pid) << 16)
        return DI_OK

    case DIPROP_JOYSTICKID:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = joystick_id
        return DI_OK

    case DIPROP_GUIDANDPATH:
        if pdiph.dwSize < size_of(DIPROPGUIDANDPATH) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        pg := cast(^DIPROPGUIDANDPATH)pdiph
        pg.guidClass = guid
        copy_utf16_name(pg.wszPath[:], device_path)
        return DI_OK

    case DIPROP_GETPORTDISPLAYNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf((cast(^DIPROPSTRING)pdiph).wsz[:], p.port_display_name[:])
        return DI_OK
    }
    return DIERR_UNSUPPORTED
}

props_set :: proc(
    p:        ^Device_Properties,
    kind:     b.Device_Kind,
    acquired: bool,
    fmt:      ^Compiled_Data_Format,
    prop:     uintptr,
    pdiph:    ^DIPROPHEADER,
) -> HRESULT {
    if p == nil || pdiph == nil {
        return E_POINTER
    }
    if pdiph.dwHeaderSize != size_of(DIPROPHEADER) {
        return DIERR_INVALIDPARAM
    }
    if acquired && prop != DIPROP_FFGAIN && prop != DIPROP_AUTOCENTER {
        return DIERR_OTHERAPPHASPRIO
    }

    switch prop {
    case DIPROP_BUFFERSIZE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        p.buffer_size = (cast(^DIPROPDWORD)pdiph).dwData
        return DI_OK

    case DIPROP_AXISMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        mode := (cast(^DIPROPDWORD)pdiph).dwData
        if mode != DIPROPAXISMODE_ABS && mode != DIPROPAXISMODE_REL {
            return DIERR_INVALIDPARAM
        }
        p.axis_mode = mode
        return DI_OK

    case DIPROP_RANGE:
        if pdiph.dwSize < size_of(DIPROPRANGE) { return DIERR_INVALIDPARAM }
        pr := cast(^DIPROPRANGE)pdiph
        if pr.lMin >= pr.lMax {
            return DIERR_INVALIDPARAM
        }
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            p.default_range_min = pr.lMin
            p.default_range_max = pr.lMax
            for i in 0 ..< len(p.objects) {
                p.objects[i].has_range = false
            }
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.has_range = true
        slot.range_min = pr.lMin
        slot.range_max = pr.lMax
        return DI_OK

    case DIPROP_DEADZONE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        val := min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            p.default_deadzone = val
            for i in 0 ..< len(p.objects) {
                p.objects[i].has_deadzone = false
            }
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.has_deadzone = true
        slot.deadzone = val
        return DI_OK

    case DIPROP_SATURATION:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        val := min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        if pdiph.dwHow == DIPH_DEVICE {
            if pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
            p.default_saturation = val
            for i in 0 ..< len(p.objects) {
                p.objects[i].has_saturation = false
            }
            return DI_OK
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.has_saturation = true
        slot.saturation = val
        return DI_OK

    case DIPROP_FFGAIN:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        p.ff_gain = min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        return DI_OK

    case DIPROP_AUTOCENTER:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        val := (cast(^DIPROPDWORD)pdiph).dwData
        if val != DIPROPAUTOCENTER_OFF && val != DIPROPAUTOCENTER_ON {
            return DIERR_INVALIDPARAM
        }
        p.autocenter = val
        return DI_OK

    case DIPROP_CALIBRATIONMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        mode := (cast(^DIPROPDWORD)pdiph).dwData
        if mode != DIPROPCALIBRATIONMODE_COOKED && mode != DIPROPCALIBRATIONMODE_RAW {
            return DIERR_INVALIDPARAM
        }
        p.calibration_mode = mode
        return DI_OK

    case DIPROP_CALIBRATION:
        if pdiph.dwSize < size_of(DIPROPCAL) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        pc := cast(^DIPROPCAL)pdiph
        if pc.lMin >= pc.lMax {
            return DIERR_INVALIDPARAM
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.has_cal    = true
        slot.cal_min    = pc.lMin
        slot.cal_center = pc.lCenter
        slot.cal_max    = pc.lMax
        return DI_OK

    case DIPROP_CPOINTS:
        if pdiph.dwSize < size_of(DIPROPCPOINTS) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        pcp := cast(^DIPROPCPOINTS)pdiph
        if pcp.dwCPointsNum > MAXCPOINTSNUM {
            return DIERR_INVALIDPARAM
        }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.cpoint_count = pcp.dwCPointsNum
        slot.cpoints = {}
        for i in u32(0) ..< pcp.dwCPointsNum {
            slot.cpoints[i] = pcp.cp[i]
        }
        return DI_OK

    case DIPROP_APPDATA:
        if pdiph.dwSize < size_of(DIPROPPOINTER) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow == DIPH_DEVICE { return DIERR_INVALIDPARAM }
        ofs, ok := props_resolve_offset(kind, fmt, pdiph.dwObj, pdiph.dwHow)
        if !ok { return DIERR_OBJECTNOTFOUND }
        slot := props_find_or_create_object(p, ofs)
        slot.app_data = (cast(^DIPROPPOINTER)pdiph).uData
        return DI_OK

    case DIPROP_USERNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf(p.user_name[:], (cast(^DIPROPSTRING)pdiph).wsz[:])
        return DI_OK

    case DIPROP_TYPENAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf(p.type_name[:], (cast(^DIPROPSTRING)pdiph).wsz[:])
        return DI_OK

    case DIPROP_INSTANCENAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf(p.instance_name[:], (cast(^DIPROPSTRING)pdiph).wsz[:])
        return DI_OK

    case DIPROP_PRODUCTNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        if pdiph.dwHow != DIPH_DEVICE || pdiph.dwObj != 0 { return DIERR_INVALIDPARAM }
        copy_wchar_buf(p.product_name[:], (cast(^DIPROPSTRING)pdiph).wsz[:])
        return DI_OK

    case DIPROP_GRANULARITY, DIPROP_FFLOAD, DIPROP_VIDPID, DIPROP_JOYSTICKID,
         DIPROP_GUIDANDPATH, DIPROP_GETPORTDISPLAYNAME, DIPROP_KEYNAME,
         DIPROP_SCANCODE, DIPROP_LOGICALRANGE, DIPROP_PHYSICALRANGE:
        return DIERR_READONLY
    }
    return DIERR_UNSUPPORTED
}

@(private="file")
apply_dz_sat_and_range :: proc "contextless" (norm_in: f64, lmin, lmax: i32, deadzone, saturation: u32) -> i32 {
    norm := clamp(norm_in, -1.0, 1.0)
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

    center := f64(i64(lmin) + i64(lmax)) * 0.5
    half := f64(i64(lmax) - i64(lmin)) * 0.5
    res := center + adjusted * half
    if res < f64(lmin) { return lmin }
    if res > f64(lmax) { return lmax }
    return i32(res + (0.5 if res >= 0 else -0.5))
}

@(private="file")
apply_cpoints :: proc "contextless" (raw: f64, cpoints: []CPOINT, lmin, lmax: i32) -> i32 {
    if len(cpoints) < 2 {
        return lmin
    }
    log_val := f64(cpoints[len(cpoints) - 1].dwLog)
    if raw <= f64(cpoints[0].lP) {
        log_val = f64(cpoints[0].dwLog)
    } else {
        for i in 1 ..< len(cpoints) {
            p0 := cpoints[i - 1]
            p1 := cpoints[i]
            if raw <= f64(p1.lP) {
                span := f64(p1.lP - p0.lP)
                if span <= 0 {
                    log_val = f64(p1.dwLog)
                } else {
                    t := (raw - f64(p0.lP)) / span
                    log_val = f64(p0.dwLog) + t * (f64(p1.dwLog) - f64(p0.dwLog))
                }
                break
            }
        }
    }
    t := clamp(log_val / 10000.0, 0.0, 1.0)
    res := f64(lmin) + t * f64(i64(lmax) - i64(lmin))
    if res < f64(lmin) { return lmin }
    if res > f64(lmax) { return lmax }
    return i32(res + (0.5 if res >= 0 else -0.5))
}

@(private="file")
normalize_calibrated :: proc "contextless" (raw: f64, cal_min, cal_center, cal_max: LONG) -> f64 {
    cmin := f64(cal_min)
    cmax := f64(cal_max)
    ccen := f64(cal_center)
    if cmax <= cmin {
        return 0.0
    }
    if ccen <= cmin || ccen >= cmax {
        ccen = (cmin + cmax) * 0.5
    }
    if raw <= cmin { return -1.0 }
    if raw >= cmax { return  1.0 }
    if raw >= ccen {
        return (raw - ccen) / (cmax - ccen)
    }
    return (raw - ccen) / (ccen - cmin)
}

props_scale_axis :: proc "contextless" (p: ^Device_Properties, canonical_ofs: DWORD, raw_u8: u8) -> i32 {
    if p == nil {
        return b.scale_axis_u8(raw_u8, DEFAULT_RANGE_MIN, DEFAULT_RANGE_MAX, DEFAULT_DEADZONE, DEFAULT_SATURATION)
    }
    if p.calibration_mode == DIPROPCALIBRATIONMODE_RAW {
        return i32(raw_u8)
    }
    lmin := p.default_range_min
    lmax := p.default_range_max
    dz   := p.default_deadzone
    sat  := p.default_saturation

    if slot := props_find_object(p, canonical_ofs); slot != nil {
        if slot.has_range      { lmin = slot.range_min; lmax = slot.range_max }
        if slot.has_deadzone   { dz   = slot.deadzone }
        if slot.has_saturation { sat  = slot.saturation }

        if slot.cpoint_count >= 2 {
            cnt := min(int(slot.cpoint_count), MAXCPOINTSNUM)
            max_lp := slot.cpoints[cnt - 1].lP
            raw_val := f64(raw_u8) if max_lp <= 255 else f64(raw_u8) * (65535.0 / 255.0)
            return apply_cpoints(raw_val, slot.cpoints[:cnt], lmin, lmax)
        }
        if slot.has_cal && slot.cal_max > slot.cal_min {
            raw_val := f64(raw_u8) if slot.cal_max <= 255 else f64(raw_u8) * (65535.0 / 255.0)
            norm := normalize_calibrated(raw_val, slot.cal_min, slot.cal_center, slot.cal_max)
            return apply_dz_sat_and_range(norm, lmin, lmax, dz, sat)
        }
    }
    return b.scale_axis_u8(raw_u8, lmin, lmax, dz, sat)
}

props_scale_axis_u16 :: proc "contextless" (p: ^Device_Properties, canonical_ofs: DWORD, raw_0_65535: i32) -> i32 {
    raw := clamp(raw_0_65535, 0, 65535)
    if p == nil {
        return apply_dz_sat_and_range((f64(raw) - 32767.5) / 32767.5, DEFAULT_RANGE_MIN, DEFAULT_RANGE_MAX, DEFAULT_DEADZONE, DEFAULT_SATURATION)
    }
    if p.calibration_mode == DIPROPCALIBRATIONMODE_RAW {
        return raw
    }
    lmin := p.default_range_min
    lmax := p.default_range_max
    dz   := p.default_deadzone
    sat  := p.default_saturation

    if slot := props_find_object(p, canonical_ofs); slot != nil {
        if slot.has_range      { lmin = slot.range_min; lmax = slot.range_max }
        if slot.has_deadzone   { dz   = slot.deadzone }
        if slot.has_saturation { sat  = slot.saturation }

        if slot.cpoint_count >= 2 {
            cnt := min(int(slot.cpoint_count), MAXCPOINTSNUM)
            return apply_cpoints(f64(raw), slot.cpoints[:cnt], lmin, lmax)
        }
        if slot.has_cal && slot.cal_max > slot.cal_min {
            norm := normalize_calibrated(f64(raw), slot.cal_min, slot.cal_center, slot.cal_max)
            return apply_dz_sat_and_range(norm, lmin, lmax, dz, sat)
        }
    }
    norm := (f64(raw) - 32767.5) / 32767.5
    return apply_dz_sat_and_range(norm, lmin, lmax, dz, sat)
}

props_get_app_data :: proc "contextless" (p: ^Device_Properties, canonical_ofs: DWORD) -> uintptr {
    if slot := props_find_object(p, canonical_ofs); slot != nil {
        return slot.app_data
    }
    return 0
}
