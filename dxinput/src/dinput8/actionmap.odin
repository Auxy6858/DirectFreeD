package dinput8

import b "../backend"

// ============================================================================
// DirectInput 8 Action Mapping (`BuildActionMap`, `SetActionMap`,
// `GetImageInfo`, `ConfigureDevices`) for both ANSI (A) and Unicode (W).
// ============================================================================

@(private="file")
copy_cstr_to_wchar :: proc "contextless" (dst: []WCHAR, src: LPCSTR) {
    if len(dst) == 0 {
        return
    }
    if src == nil {
        dst[0] = 0
        return
    }
    bytes := ([^]u8)(src)
    n := 0
    for n < len(dst) - 1 && bytes[n] != 0 {
        dst[n] = WCHAR(bytes[n])
        n += 1
    }
    dst[n] = 0
}

@(private="file")
copy_lpcwstr_to_wchar :: proc "contextless" (dst: []WCHAR, src: LPCWSTR) {
    if len(dst) == 0 {
        return
    }
    if src == nil {
        dst[0] = 0
        return
    }
    n := 0
    for n < len(dst) - 1 && src[n] != 0 {
        dst[n] = src[n]
        n += 1
    }
    dst[n] = 0
}

@(private="file")
am_gamepad_axis_id_ofs :: proc "contextless" (slot: DWORD) -> (obj_id: DWORD, canonical_ofs: DWORD, ok: bool) {
    switch slot {
    case 0: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(0), DIJOFS_X, true
    case 1: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(1), DIJOFS_Y, true
    case 2: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(2), DIJOFS_Z, true
    case 3: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(3), DIJOFS_RX, true
    case 4: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(4), DIJOFS_RY, true
    case 5: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(5), DIJOFS_RZ, true
    case 6: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(6), DIJOFS_SLIDER0, true
    case 7: return DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(7), DIJOFS_SLIDER1, true
    }
    return 0, 0, false
}

@(private="file")
am_map_semantic :: proc "contextless" (kind: b.Device_Kind, semantic: DWORD) -> (obj_id: DWORD, canonical_ofs: DWORD, ok: bool) {
    // Keyboard explicit semantics (DIKEYBOARD_BASE | DIK_*)
    if (semantic & 0xFFFFFF00) == DIKEYBOARD_BASE {
        if kind != .Keyboard {
            return 0, 0, false
        }
        dik := semantic & 0xFF
        return DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(dik), dik, true
    }

    // Mouse explicit semantics (DIMOUSE_*)
    if (semantic & 0xFF000000) == DIMOUSE_BASE {
        if kind != .Mouse {
            return 0, 0, false
        }
        switch semantic {
        case DIMOUSE_XAXIS: return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(0), DIMOFS_X, true
        case DIMOUSE_YAXIS: return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(1), DIMOFS_Y, true
        case DIMOUSE_WHEEL: return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(2), DIMOFS_Z, true
        }
        if (semantic & 0xFFFFFF00) == 0x82000400 {
            ofs := semantic & 0xFF
            if ofs >= DIMOFS_BUTTON0 && ofs < DIMOFS_BUTTON0 + 8 {
                btn := ofs - DIMOFS_BUTTON0
                return DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(btn), ofs, true
            }
        }
        return 0, 0, false
    }

    // Universal button semantics: DIBUTTON_ANY(instance)
    if (semantic & 0xFFFFFF00) == 0xFF004400 {
        raw_inst := semantic & 0xFF
        idx := raw_inst - 1 if raw_inst > 0 else 0
        #partial switch kind {
        case .Gamepad:
            if idx < 128 {
                return DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(idx), DIJOFS_BUTTON0 + idx, true
            }
        case .Mouse:
            if idx < 8 {
                return DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(idx), DIMOFS_BUTTON0 + idx, true
            }
        }
        return 0, 0, false
    }

    // Universal POV / hat switch semantics: DIHATSWITCH_ANY / DIPOV_ANY_1..4
    if (semantic & 0xFFFFFF00) == 0xFF004600 {
        if kind != .Gamepad {
            return 0, 0, false
        }
        raw_inst := semantic & 0xFF
        idx := raw_inst - 1 if raw_inst > 0 else 0
        if idx < 4 {
            return DIDFT_POV | DIDFT_MAKEINSTANCE(idx), DIJOFS_POV0 + idx * 4, true
        }
        return 0, 0, false
    }

    // Exact DIAXIS_ANY_* constants
    switch semantic {
    case DIAXIS_ANY_X_1, DIAXIS_ANY_1:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(0) }
        if kind == .Mouse   { return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(0), DIMOFS_X, true }
    case DIAXIS_ANY_Y_1, DIAXIS_ANY_2:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(1) }
        if kind == .Mouse   { return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(1), DIMOFS_Y, true }
    case DIAXIS_ANY_Z_1, DIAXIS_ANY_3:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(2) }
        if kind == .Mouse   { return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(2), DIMOFS_Z, true }
    case DIAXIS_ANY_R_1, DIAXIS_ANY_4:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(5) }
    case DIAXIS_ANY_U_1:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(3) }
    case DIAXIS_ANY_V_1:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(4) }
    case DIAXIS_ANY_X_2:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(2) }
    case DIAXIS_ANY_Y_2:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(5) }
    case DIAXIS_ANY_Z_2, DIAXIS_ANY_U_2:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(6) }
    case DIAXIS_ANY_R_2, DIAXIS_ANY_V_2:
        if kind == .Gamepad { return am_gamepad_axis_id_ofs(7) }
    }

    // Genre-specific DIAXIS_* fallback: axis class nibble (0x0200).
    if (semantic & 0x00000F00) == 0x00000200 {
        slot := ((semantic & 0xFF) - 1) if (semantic & 0xFF) > 0 else 0
        if kind == .Gamepad && slot < 8 {
            return am_gamepad_axis_id_ofs(slot)
        }
        if kind == .Mouse && slot < 3 {
            return DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(slot), slot * 4, true
        }
    }

    return 0, 0, false
}

@(private="file")
am_build_one_action :: proc "contextless" (
    kind:         b.Device_Kind,
    guid:         GUID,
    fmt:          ^Compiled_Data_Format,
    flags:        DWORD,
    dwSemantic:   DWORD,
    act_flags:    DWORD,
    guidInstance: ^GUID,
    dwObjID:      ^DWORD,
    dwHow:        ^DWORD,
) {
    preserve := (flags & DIDBAM_PRESERVE) != 0
    init_all := (flags & DIDBAM_INITIALIZE) != 0

    if init_all {
        guidInstance^ = {}
        dwObjID^ = 0
        dwHow^ = DIAH_UNMAPPED
    }

    if preserve && !init_all && dwHow^ != DIAH_UNMAPPED && dwObjID^ != 0 {
        return
    }

    if (act_flags & DIA_APPNOMAP) != 0 {
        guidInstance^ = {}
        dwObjID^ = 0
        dwHow^ = DIAH_UNMAPPED
        return
    }

    if (act_flags & DIA_APPMAPPED) != 0 && dwObjID^ != 0 {
        if _, ok := props_resolve_offset(kind, fmt, dwObjID^, DIPH_BYID); ok {
            guidInstance^ = guid
            dwHow^ = DIAH_APPREQUESTED
            return
        }
    }

    if obj_id, _, ok := am_map_semantic(kind, dwSemantic); ok {
        guidInstance^ = guid
        dwObjID^ = obj_id
        dwHow^ = DIAH_DEFAULT
        return
    }

    guidInstance^ = {}
    dwObjID^ = 0
    dwHow^ = DIAH_UNMAPPED
}

am_build_action_map_a :: proc(
    kind:  b.Device_Kind,
    guid:  GUID,
    props: ^Device_Properties,
    fmt:   ^Compiled_Data_Format,
    lpaf:  ^DIACTIONFORMATA,
    user:  LPCSTR,
    flags: DWORD,
) -> HRESULT {
    if lpaf == nil {
        return E_POINTER
    }
    if lpaf.dwSize != size_of(DIACTIONFORMATA) {
        return DIERR_INVALIDPARAM
    }
    if lpaf.dwNumActions > 0 && (lpaf.dwActionSize != size_of(DIACTIONA) || lpaf.rgoAction == nil) {
        return DIERR_INVALIDPARAM
    }
    _ = props
    _ = user
    for i in u32(0) ..< lpaf.dwNumActions {
        a := &lpaf.rgoAction[i]
        am_build_one_action(kind, guid, fmt, flags, a.dwSemantic, a.dwFlags, &a.guidInstance, &a.dwObjID, &a.dwHow)
    }
    return DI_OK
}

am_build_action_map_w :: proc(
    kind:  b.Device_Kind,
    guid:  GUID,
    props: ^Device_Properties,
    fmt:   ^Compiled_Data_Format,
    lpaf:  ^DIACTIONFORMATW,
    user:  LPCWSTR,
    flags: DWORD,
) -> HRESULT {
    if lpaf == nil {
        return E_POINTER
    }
    if lpaf.dwSize != size_of(DIACTIONFORMATW) {
        return DIERR_INVALIDPARAM
    }
    if lpaf.dwNumActions > 0 && (lpaf.dwActionSize != size_of(DIACTIONW) || lpaf.rgoAction == nil) {
        return DIERR_INVALIDPARAM
    }
    _ = props
    _ = user
    for i in u32(0) ..< lpaf.dwNumActions {
        a := &lpaf.rgoAction[i]
        am_build_one_action(kind, guid, fmt, flags, a.dwSemantic, a.dwFlags, &a.guidInstance, &a.dwObjID, &a.dwHow)
    }
    return DI_OK
}

am_set_action_map_a :: proc(
    kind:  b.Device_Kind,
    props: ^Device_Properties,
    fmt:   ^Compiled_Data_Format,
    lpaf:  ^DIACTIONFORMATA,
    user:  LPCSTR,
    flags: DWORD,
) -> HRESULT {
    if props == nil || lpaf == nil {
        return E_POINTER
    }
    if lpaf.dwSize != size_of(DIACTIONFORMATA) {
        return DIERR_INVALIDPARAM
    }
    if lpaf.dwNumActions > 0 && (lpaf.dwActionSize != size_of(DIACTIONA) || lpaf.rgoAction == nil) {
        return DIERR_INVALIDPARAM
    }

    if lpaf.dwBufferSize > 0 {
        props.buffer_size = lpaf.dwBufferSize
    }
    if lpaf.lAxisMin < lpaf.lAxisMax {
        props.default_range_min = lpaf.lAxisMin
        props.default_range_max = lpaf.lAxisMax
    }
    if (flags & DIDSAM_NOUSER) == 0 && user != nil {
        copy_cstr_to_wchar(props.user_name[:], user)
    }

    for i in u32(0) ..< lpaf.dwNumActions {
        a := &lpaf.rgoAction[i]
        if a.dwHow == DIAH_UNMAPPED || a.dwObjID == 0 {
            continue
        }
        if ofs, ok := props_resolve_offset(kind, fmt, a.dwObjID, DIPH_BYID); ok {
            slot := props_find_or_create_object(props, ofs)
            slot.id = a.dwObjID
            slot.app_data = a.uAppData
        }
    }
    return DI_OK
}

am_set_action_map_w :: proc(
    kind:  b.Device_Kind,
    props: ^Device_Properties,
    fmt:   ^Compiled_Data_Format,
    lpaf:  ^DIACTIONFORMATW,
    user:  LPCWSTR,
    flags: DWORD,
) -> HRESULT {
    if props == nil || lpaf == nil {
        return E_POINTER
    }
    if lpaf.dwSize != size_of(DIACTIONFORMATW) {
        return DIERR_INVALIDPARAM
    }
    if lpaf.dwNumActions > 0 && (lpaf.dwActionSize != size_of(DIACTIONW) || lpaf.rgoAction == nil) {
        return DIERR_INVALIDPARAM
    }

    if lpaf.dwBufferSize > 0 {
        props.buffer_size = lpaf.dwBufferSize
    }
    if lpaf.lAxisMin < lpaf.lAxisMax {
        props.default_range_min = lpaf.lAxisMin
        props.default_range_max = lpaf.lAxisMax
    }
    if (flags & DIDSAM_NOUSER) == 0 && user != nil {
        copy_lpcwstr_to_wchar(props.user_name[:], user)
    }

    for i in u32(0) ..< lpaf.dwNumActions {
        a := &lpaf.rgoAction[i]
        if a.dwHow == DIAH_UNMAPPED || a.dwObjID == 0 {
            continue
        }
        if ofs, ok := props_resolve_offset(kind, fmt, a.dwObjID, DIPH_BYID); ok {
            slot := props_find_or_create_object(props, ofs)
            slot.id = a.dwObjID
            slot.app_data = a.uAppData
        }
    }
    return DI_OK
}

@(private="file")
am_image_counts :: proc "contextless" (kind: b.Device_Kind) -> (views, axes, buttons, povs: DWORD, img_path: string) {
    switch kind {
    case .Keyboard: return 1, 0, 128, 0, "keyboard.png"
    case .Mouse:    return 1, 3, 8,   0, "mouse.png"
    case .Gamepad:  return 1, 6, 14,  1, "gamepad.png"
    case .Unknown:  return 1, 0, 0,   0, "device.png"
    }
    return 1, 0, 0, 0, "device.png"
}

am_get_image_info_a :: proc(kind: b.Device_Kind, hdr: ^DIDEVICEIMAGEINFOHEADERA) -> HRESULT {
    if hdr == nil {
        return E_POINTER
    }
    if hdr.dwSize != size_of(DIDEVICEIMAGEINFOHEADERA) || hdr.dwSizeImageInfo != size_of(DIDEVICEIMAGEINFOA) {
        return DIERR_INVALIDPARAM
    }
    views, axes, buttons, povs, img_path := am_image_counts(kind)
    needed := views * DWORD(size_of(DIDEVICEIMAGEINFOA))
    hdr.dwcViews     = views
    hdr.dwcAxes      = axes
    hdr.dwcButtons   = buttons
    hdr.dwcPOVs      = povs
    hdr.dwBufferUsed = needed

    if hdr.dwBufferSize == 0 {
        return DI_OK
    }
    if hdr.dwBufferSize < needed {
        return DIERR_MOREDATA
    }
    if hdr.lprgImageInfoArray == nil {
        return DIERR_INVALIDPARAM
    }

    entry := &hdr.lprgImageInfoArray[0]
    entry^ = {}
    copy_ascii_name(entry.tszImagePath[:], img_path)
    entry.dwFlags   = DIDIFT_CONFIGURATION
    entry.dwViewID  = 0
    entry.rcOverlay = DI_RECT{0, 0, 512, 320}
    return DI_OK
}

am_get_image_info_w :: proc(kind: b.Device_Kind, hdr: ^DIDEVICEIMAGEINFOHEADERW) -> HRESULT {
    if hdr == nil {
        return E_POINTER
    }
    if hdr.dwSize != size_of(DIDEVICEIMAGEINFOHEADERW) || hdr.dwSizeImageInfo != size_of(DIDEVICEIMAGEINFOW) {
        return DIERR_INVALIDPARAM
    }
    views, axes, buttons, povs, img_path := am_image_counts(kind)
    needed := views * DWORD(size_of(DIDEVICEIMAGEINFOW))
    hdr.dwcViews     = views
    hdr.dwcAxes      = axes
    hdr.dwcButtons   = buttons
    hdr.dwcPOVs      = povs
    hdr.dwBufferUsed = needed

    if hdr.dwBufferSize == 0 {
        return DI_OK
    }
    if hdr.dwBufferSize < needed {
        return DIERR_MOREDATA
    }
    if hdr.lprgImageInfoArray == nil {
        return DIERR_INVALIDPARAM
    }

    entry := &hdr.lprgImageInfoArray[0]
    entry^ = {}
    copy_utf16_name(entry.tszImagePath[:], img_path)
    entry.dwFlags   = DIDIFT_CONFIGURATION
    entry.dwViewID  = 0
    entry.rcOverlay = DI_RECT{0, 0, 512, 320}
    return DI_OK
}

@(private="file")
am_infer_kind_from_semantic :: proc "contextless" (semantic: DWORD) -> b.Device_Kind {
    if (semantic & 0xFFFFFF00) == DIKEYBOARD_BASE {
        return .Keyboard
    }
    if (semantic & 0xFF000000) == DIMOUSE_BASE {
        return .Mouse
    }
    return .Gamepad
}

am_configure_devices_a :: proc(
    cb:     DICONFIGUREDEVICESCALLBACK,
    params: ^DICONFIGUREDEVICESPARAMSA,
    flags:  DWORD,
    ref:    LPVOID,
) -> HRESULT {
    _ = flags
    if params == nil {
        return E_POINTER
    }
    if params.dwSize != size_of(DICONFIGUREDEVICESPARAMSA) {
        return DIERR_INVALIDPARAM
    }
    if params.dwcFormats > 0 && params.lprgFormats == nil {
        return DIERR_INVALIDPARAM
    }
    for i in u32(0) ..< params.dwcFormats {
        fmt := &params.lprgFormats[i]
        if fmt.dwSize != size_of(DIACTIONFORMATA) {
            return DIERR_INVALIDPARAM
        }
        if fmt.dwNumActions > 0 && (fmt.dwActionSize != size_of(DIACTIONA) || fmt.rgoAction == nil) {
            return DIERR_INVALIDPARAM
        }
    }
    if cb != nil {
        _ = cb(params.lpUnkDDSTarget, ref)
    }
    for i in u32(0) ..< params.dwcFormats {
        fmt := &params.lprgFormats[i]
        for j in u32(0) ..< fmt.dwNumActions {
            a := &fmt.rgoAction[j]
            if a.dwHow == DIAH_UNMAPPED && a.dwSemantic != 0 && (a.dwFlags & DIA_APPNOMAP) == 0 {
                kind := am_infer_kind_from_semantic(a.dwSemantic)
                if obj_id, _, ok := am_map_semantic(kind, a.dwSemantic); ok {
                    a.dwObjID = obj_id
                    a.dwHow = DIAH_DEFAULT
                }
            }
        }
    }
    return DI_OK
}

am_configure_devices_w :: proc(
    cb:     DICONFIGUREDEVICESCALLBACK,
    params: ^DICONFIGUREDEVICESPARAMSW,
    flags:  DWORD,
    ref:    LPVOID,
) -> HRESULT {
    _ = flags
    if params == nil {
        return E_POINTER
    }
    if params.dwSize != size_of(DICONFIGUREDEVICESPARAMSW) {
        return DIERR_INVALIDPARAM
    }
    if params.dwcFormats > 0 && params.lprgFormats == nil {
        return DIERR_INVALIDPARAM
    }
    for i in u32(0) ..< params.dwcFormats {
        fmt := &params.lprgFormats[i]
        if fmt.dwSize != size_of(DIACTIONFORMATW) {
            return DIERR_INVALIDPARAM
        }
        if fmt.dwNumActions > 0 && (fmt.dwActionSize != size_of(DIACTIONW) || fmt.rgoAction == nil) {
            return DIERR_INVALIDPARAM
        }
    }
    if cb != nil {
        _ = cb(params.lpUnkDDSTarget, ref)
    }
    for i in u32(0) ..< params.dwcFormats {
        fmt := &params.lprgFormats[i]
        for j in u32(0) ..< fmt.dwNumActions {
            a := &fmt.rgoAction[j]
            if a.dwHow == DIAH_UNMAPPED && a.dwSemantic != 0 && (a.dwFlags & DIA_APPNOMAP) == 0 {
                kind := am_infer_kind_from_semantic(a.dwSemantic)
                if obj_id, _, ok := am_map_semantic(kind, a.dwSemantic); ok {
                    a.dwObjID = obj_id
                    a.dwHow = DIAH_DEFAULT
                }
            }
        }
    }
    return DI_OK
}
