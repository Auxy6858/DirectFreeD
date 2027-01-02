package dinput8

import "core:mem"
import b "../backend"

// ============================================================================
// Arbitrary `SetDataFormat` offset remapper.
//
// DirectInput 8 games can supply custom `DIDATAFORMAT` / `DIOBJECTDATAFORMAT`
// arrays that place axes, POV hats, buttons, or keys at arbitrary byte offsets
// inside a game-defined struct. This module compiles those descriptors once at
// `SetDataFormat` time and writes state directly to those offsets during
// `GetDeviceState`.
// ============================================================================

@(private)
DIMOFS_X       :: DWORD(offset_of(DIMOUSESTATE2, lX))
@(private)
DIMOFS_Y       :: DWORD(offset_of(DIMOUSESTATE2, lY))
@(private)
DIMOFS_Z       :: DWORD(offset_of(DIMOUSESTATE2, lZ))
@(private)
DIMOFS_BUTTON0 :: DWORD(offset_of(DIMOUSESTATE2, rgbButtons))

@(private)
DIJOFS_X       :: DWORD(offset_of(DIJOYSTATE2, lX))
@(private)
DIJOFS_Y       :: DWORD(offset_of(DIJOYSTATE2, lY))
@(private)
DIJOFS_Z       :: DWORD(offset_of(DIJOYSTATE2, lZ))
@(private)
DIJOFS_RX      :: DWORD(offset_of(DIJOYSTATE2, lRx))
@(private)
DIJOFS_RY      :: DWORD(offset_of(DIJOYSTATE2, lRy))
@(private)
DIJOFS_RZ      :: DWORD(offset_of(DIJOYSTATE2, lRz))
@(private)
DIJOFS_SLIDER0 :: DWORD(offset_of(DIJOYSTATE2, rglSlider))
@(private)
DIJOFS_SLIDER1 :: DWORD(offset_of(DIJOYSTATE2, rglSlider) + size_of(LONG))
@(private)
DIJOFS_POV0    :: DWORD(offset_of(DIJOYSTATE2, rgdwPOV))
@(private)
DIJOFS_POV1    :: DWORD(offset_of(DIJOYSTATE2, rgdwPOV) + size_of(DWORD))
@(private)
DIJOFS_POV2    :: DWORD(offset_of(DIJOYSTATE2, rgdwPOV) + 2 * size_of(DWORD))
@(private)
DIJOFS_POV3    :: DWORD(offset_of(DIJOYSTATE2, rgdwPOV) + 3 * size_of(DWORD))
@(private)
DIJOFS_BUTTON0 :: DWORD(offset_of(DIJOYSTATE2, rgbButtons))

Mapped_Field_Kind :: enum u8 {
    None,
    Axis_X,
    Axis_Y,
    Axis_Z,
    Axis_Rx,
    Axis_Ry,
    Axis_Rz,
    Slider_0,
    Slider_1,
    POV_0,
    POV_1,
    POV_2,
    POV_3,
    Button,
    Key,
}

Data_Format_Entry :: struct {
    kind:             Mapped_Field_Kind,
    index:            u16,
    offset:           u32,
    is_button_or_key: bool,
}

Compiled_Data_Format :: struct {
    data_size:      u32,
    is_custom:      bool,
    axis_mode_flag: DWORD,
    entries:        [dynamic]Data_Format_Entry,
}

destroy_compiled_data_format :: proc(fmt: ^Compiled_Data_Format) {
    if fmt == nil {
        return
    }
    delete(fmt.entries)
    fmt.entries = nil
    fmt.data_size = 0
    fmt.is_custom = false
    fmt.axis_mode_flag = 0
}

@(private="file")
is_entry_supported_on_kind :: proc "contextless" (kind: b.Device_Kind, entry: Data_Format_Entry) -> bool {
    switch kind {
    case .Keyboard:
        return (entry.kind == .Key || entry.kind == .Button) && entry.index < 256
    case .Mouse:
        #partial switch entry.kind {
        case .Axis_X, .Axis_Y, .Axis_Z:
            return true
        case .Button:
            return entry.index < 8
        case:
            return false
        }
    case .Gamepad:
        #partial switch entry.kind {
        case .Axis_X, .Axis_Y, .Axis_Z, .Axis_Rx, .Axis_Ry, .Axis_Rz, .Slider_0, .Slider_1:
            return true
        case .POV_0, .POV_1, .POV_2, .POV_3:
            return true
        case .Button:
            return entry.index < 128
        case:
            return false
        }
    case .Unknown:
        return false
    }
    return false
}

@(private)
canonical_offset_to_entry :: proc "contextless" (kind: b.Device_Kind, canonical_ofs: u32) -> (entry: Data_Format_Entry, ok: bool) {
    switch kind {
    case .Keyboard:
        if canonical_ofs < 256 {
            return Data_Format_Entry{kind = .Key, index = u16(canonical_ofs), offset = canonical_ofs, is_button_or_key = true}, true
        }
    case .Mouse:
        switch canonical_ofs {
        case DIMOFS_X: return Data_Format_Entry{kind = .Axis_X, offset = canonical_ofs}, true
        case DIMOFS_Y: return Data_Format_Entry{kind = .Axis_Y, offset = canonical_ofs}, true
        case DIMOFS_Z: return Data_Format_Entry{kind = .Axis_Z, offset = canonical_ofs}, true
        }
        if canonical_ofs >= DIMOFS_BUTTON0 && canonical_ofs < DIMOFS_BUTTON0 + 8 {
            return Data_Format_Entry{kind = .Button, index = u16(canonical_ofs - DIMOFS_BUTTON0), offset = canonical_ofs, is_button_or_key = true}, true
        }
    case .Gamepad:
        switch canonical_ofs {
        case DIJOFS_X:       return Data_Format_Entry{kind = .Axis_X,   offset = canonical_ofs}, true
        case DIJOFS_Y:       return Data_Format_Entry{kind = .Axis_Y,   offset = canonical_ofs}, true
        case DIJOFS_Z:       return Data_Format_Entry{kind = .Axis_Z,   offset = canonical_ofs}, true
        case DIJOFS_RX:      return Data_Format_Entry{kind = .Axis_Rx,  offset = canonical_ofs}, true
        case DIJOFS_RY:      return Data_Format_Entry{kind = .Axis_Ry,  offset = canonical_ofs}, true
        case DIJOFS_RZ:      return Data_Format_Entry{kind = .Axis_Rz,  offset = canonical_ofs}, true
        case DIJOFS_SLIDER0: return Data_Format_Entry{kind = .Slider_0, offset = canonical_ofs}, true
        case DIJOFS_SLIDER1: return Data_Format_Entry{kind = .Slider_1, offset = canonical_ofs}, true
        case DIJOFS_POV0:    return Data_Format_Entry{kind = .POV_0,    offset = canonical_ofs}, true
        case DIJOFS_POV1:    return Data_Format_Entry{kind = .POV_1,    offset = canonical_ofs}, true
        case DIJOFS_POV2:    return Data_Format_Entry{kind = .POV_2,    offset = canonical_ofs}, true
        case DIJOFS_POV3:    return Data_Format_Entry{kind = .POV_3,    offset = canonical_ofs}, true
        }
        if canonical_ofs >= DIJOFS_BUTTON0 && canonical_ofs < DIJOFS_BUTTON0 + 128 {
            return Data_Format_Entry{kind = .Button, index = u16(canonical_ofs - DIJOFS_BUTTON0), offset = canonical_ofs, is_button_or_key = true}, true
        }
    case .Unknown:
    }
    return {}, false
}

@(private)
entry_to_canonical_offset :: proc "contextless" (kind: b.Device_Kind, entry: Data_Format_Entry) -> (canonical_ofs: u32, ok: bool) {
    switch kind {
    case .Keyboard:
        if (entry.kind == .Key || entry.kind == .Button) && entry.index < 256 {
            return u32(entry.index), true
        }
    case .Mouse:
        #partial switch entry.kind {
        case .Axis_X: return DIMOFS_X, true
        case .Axis_Y: return DIMOFS_Y, true
        case .Axis_Z: return DIMOFS_Z, true
        case .Button:
            if entry.index < 8 {
                return DIMOFS_BUTTON0 + u32(entry.index), true
            }
        }
    case .Gamepad:
        #partial switch entry.kind {
        case .Axis_X:   return DIJOFS_X, true
        case .Axis_Y:   return DIJOFS_Y, true
        case .Axis_Z:   return DIJOFS_Z, true
        case .Axis_Rx:  return DIJOFS_RX, true
        case .Axis_Ry:  return DIJOFS_RY, true
        case .Axis_Rz:  return DIJOFS_RZ, true
        case .Slider_0: return DIJOFS_SLIDER0, true
        case .Slider_1: return DIJOFS_SLIDER1, true
        case .POV_0:    return DIJOFS_POV0, true
        case .POV_1:    return DIJOFS_POV1, true
        case .POV_2:    return DIJOFS_POV2, true
        case .POV_3:    return DIJOFS_POV3, true
        case .Button:
            if entry.index < 128 {
                return DIJOFS_BUTTON0 + u32(entry.index), true
            }
        }
    case .Unknown:
    }
    return 0, false
}

canonical_to_custom_offset :: proc "contextless" (fmt: ^Compiled_Data_Format, kind: b.Device_Kind, canonical_ofs: u32) -> (custom_ofs: u32, ok: bool) {
    target, target_ok := canonical_offset_to_entry(kind, canonical_ofs)
    if !target_ok {
        return 0, false
    }
    if fmt == nil || !fmt.is_custom {
        return canonical_ofs, true
    }
    for e in fmt.entries {
        if kind == .Keyboard {
            if (e.kind == .Key || e.kind == .Button) && e.index == target.index {
                return e.offset, true
            }
            continue
        }
        if e.kind == target.kind {
            if target.kind == .Button || target.kind == .Key {
                if e.index == target.index {
                    return e.offset, true
                }
            } else {
                return e.offset, true
            }
        }
    }
    return 0, false
}

custom_to_canonical_offset :: proc "contextless" (fmt: ^Compiled_Data_Format, kind: b.Device_Kind, custom_ofs: u32) -> (canonical_ofs: u32, entry: Data_Format_Entry, ok: bool) {
    if fmt == nil || !fmt.is_custom {
        e, e_ok := canonical_offset_to_entry(kind, custom_ofs)
        return custom_ofs, e, e_ok
    }
    for e in fmt.entries {
        if e.offset == custom_ofs {
            canon, canon_ok := entry_to_canonical_offset(kind, e)
            if canon_ok {
                return canon, e, true
            }
            return 0, {}, false
        }
    }
    return 0, {}, false
}

compile_data_format :: proc(kind: b.Device_Kind, df: ^DIDATAFORMAT, out: ^Compiled_Data_Format) -> HRESULT {
    if out == nil {
        return E_POINTER
    }
    if df == nil || df.dwSize != size_of(DIDATAFORMAT) {
        return DIERR_INVALIDPARAM
    }
    if df.dwNumObjs > 0 && (df.dwObjSize != size_of(DIOBJECTDATAFORMAT) || df.rgodf == nil) {
        return DIERR_INVALIDPARAM
    }

    axis_flag := df.dwFlags & (DIDF_ABSAXIS | DIDF_RELAXIS)

    if df.rgodf == nil || df.dwNumObjs == 0 {
        clear(&out.entries)
        out.data_size = df.dwDataSize
        out.is_custom = false
        out.axis_mode_flag = axis_flag
        return DI_OK
    }

    tmp_entries := make([dynamic]Data_Format_Entry, 0, int(df.dwNumObjs), context.temp_allocator)
    next_axis   := u32(0)
    next_slider := u32(0)
    next_pov    := u32(0)
    next_button := u32(0)
    next_key    := u32(0)

    for i in u32(0) ..< df.dwNumObjs {
        odf := df.rgodf[i]
        raw_type := DIDFT_GETTYPE(odf.dwType)
        inst := DIDFT_GETINSTANCE(odf.dwType)
        any_inst := (odf.dwType & DIDFT_ANYINSTANCE) == DIDFT_ANYINSTANCE
        is_optional := (odf.dwType & DIDFT_OPTIONAL) != 0

        entry := Data_Format_Entry{offset = odf.dwOfs}
        invalid_instance := false

        if odf.pguid != nil {
            g := odf.pguid^
            if g == GUID_XAxis {
                entry.kind = .Axis_X
            } else if g == GUID_YAxis {
                entry.kind = .Axis_Y
            } else if g == GUID_ZAxis {
                entry.kind = .Axis_Z
            } else if g == GUID_RxAxis {
                entry.kind = .Axis_Rx
            } else if g == GUID_RyAxis {
                entry.kind = .Axis_Ry
            } else if g == GUID_RzAxis {
                entry.kind = .Axis_Rz
            } else if g == GUID_Slider {
                idx := next_slider if any_inst else inst
                if any_inst { next_slider += 1 }
                switch idx {
                case 0: entry.kind = .Slider_0
                case 1: entry.kind = .Slider_1
                case:   invalid_instance = true
                }
            } else if g == GUID_POV {
                idx := next_pov if any_inst else inst
                if any_inst { next_pov += 1 }
                switch idx {
                case 0: entry.kind = .POV_0
                case 1: entry.kind = .POV_1
                case 2: entry.kind = .POV_2
                case 3: entry.kind = .POV_3
                case:   invalid_instance = true
                }
            } else if g == GUID_Button {
                idx := next_button if any_inst else inst
                if any_inst { next_button += 1 }
                if idx > 0xFFFF {
                    invalid_instance = true
                } else {
                    entry.kind = .Button
                    entry.is_button_or_key = true
                    entry.index = u16(idx)
                }
            } else if g == GUID_Key {
                idx := next_key if any_inst else inst
                if any_inst { next_key += 1 }
                if idx > 0xFFFF {
                    invalid_instance = true
                } else {
                    entry.kind = .Key
                    entry.is_button_or_key = true
                    entry.index = u16(idx)
                }
            }
        }

        // Fallback when pguid is nil or unrecognized: infer from dwType bits.
        if entry.kind == .None && !invalid_instance {
            if (raw_type & DIDFT_POV) != 0 {
                idx := next_pov if any_inst else inst
                if any_inst { next_pov += 1 }
                switch idx {
                case 0: entry.kind = .POV_0
                case 1: entry.kind = .POV_1
                case 2: entry.kind = .POV_2
                case 3: entry.kind = .POV_3
                case:   invalid_instance = true
                }
            } else if (raw_type & DIDFT_BUTTON) != 0 {
                if kind == .Keyboard {
                    idx := next_key if any_inst else inst
                    if any_inst { next_key += 1 }
                    if idx > 0xFFFF {
                        invalid_instance = true
                    } else {
                        entry.kind = .Key
                        entry.is_button_or_key = true
                        entry.index = u16(idx)
                    }
                } else {
                    idx := next_button if any_inst else inst
                    if any_inst { next_button += 1 }
                    if idx > 0xFFFF {
                        invalid_instance = true
                    } else {
                        entry.kind = .Button
                        entry.is_button_or_key = true
                        entry.index = u16(idx)
                    }
                }
            } else if (raw_type & DIDFT_AXIS) != 0 {
                idx := next_axis if any_inst else inst
                if any_inst { next_axis += 1 }
                switch idx {
                case 0: entry.kind = .Axis_X
                case 1: entry.kind = .Axis_Y
                case 2: entry.kind = .Axis_Z
                case 3: entry.kind = .Axis_Rx
                case 4: entry.kind = .Axis_Ry
                case 5: entry.kind = .Axis_Rz
                case 6: entry.kind = .Slider_0
                case 7: entry.kind = .Slider_1
                case:   invalid_instance = true
                }
            }
        }

        if invalid_instance || entry.kind == .None || !is_entry_supported_on_kind(kind, entry) {
            if is_optional {
                continue
            }
            return DIERR_INVALIDPARAM
        }

        elem_sz := u32(1) if entry.is_button_or_key else u32(4)
        if u64(entry.offset) + u64(elem_sz) > u64(df.dwDataSize) {
            return DIERR_INVALIDPARAM
        }
        append(&tmp_entries, entry)
    }

    // Commit only after full validation succeeds.
    clear(&out.entries)
    append(&out.entries, ..tmp_entries[:])
    out.data_size = df.dwDataSize
    out.is_custom = true
    out.axis_mode_flag = axis_flag
    return DI_OK
}

@(private)
write_u32_at :: #force_inline proc "contextless" (dst: []u8, ofs: u32, v: u32) {
    val := v
    mem.copy(&dst[ofs], &val, 4)
}

@(private)
write_i32_at :: #force_inline proc "contextless" (dst: []u8, ofs: u32, v: i32) {
    val := v
    mem.copy(&dst[ofs], &val, 4)
}

write_custom_gamepad_state :: proc "contextless" (fmt: ^Compiled_Data_Format, js2: ^DIJOYSTATE2, dst: []u8) {
    mem.zero(raw_data(dst), len(dst))
    for e in fmt.entries {
        switch e.kind {
        case .Axis_X:   write_i32_at(dst, e.offset, js2.lX)
        case .Axis_Y:   write_i32_at(dst, e.offset, js2.lY)
        case .Axis_Z:   write_i32_at(dst, e.offset, js2.lZ)
        case .Axis_Rx:  write_i32_at(dst, e.offset, js2.lRx)
        case .Axis_Ry:  write_i32_at(dst, e.offset, js2.lRy)
        case .Axis_Rz:  write_i32_at(dst, e.offset, js2.lRz)
        case .Slider_0: write_i32_at(dst, e.offset, js2.rglSlider[0])
        case .Slider_1: write_i32_at(dst, e.offset, js2.rglSlider[1])
        case .POV_0:    write_u32_at(dst, e.offset, js2.rgdwPOV[0])
        case .POV_1:    write_u32_at(dst, e.offset, js2.rgdwPOV[1])
        case .POV_2:    write_u32_at(dst, e.offset, js2.rgdwPOV[2])
        case .POV_3:    write_u32_at(dst, e.offset, js2.rgdwPOV[3])
        case .Button:
            if int(e.index) < len(js2.rgbButtons) {
                dst[e.offset] = js2.rgbButtons[e.index]
            }
        case .Key, .None:
        }
    }
}

write_custom_mouse_state :: proc "contextless" (fmt: ^Compiled_Data_Format, ms2: ^DIMOUSESTATE2, dst: []u8) {
    mem.zero(raw_data(dst), len(dst))
    for e in fmt.entries {
        switch e.kind {
        case .Axis_X: write_i32_at(dst, e.offset, ms2.lX)
        case .Axis_Y: write_i32_at(dst, e.offset, ms2.lY)
        case .Axis_Z: write_i32_at(dst, e.offset, ms2.lZ)
        case .Button:
            if int(e.index) < len(ms2.rgbButtons) {
                dst[e.offset] = ms2.rgbButtons[e.index]
            }
        case .Axis_Rx, .Axis_Ry, .Axis_Rz, .Slider_0, .Slider_1, .POV_0, .POV_1, .POV_2, .POV_3, .Key, .None:
        }
    }
}

write_custom_keyboard_state :: proc "contextless" (fmt: ^Compiled_Data_Format, keys: ^[256]u8, dst: []u8) {
    mem.zero(raw_data(dst), len(dst))
    for e in fmt.entries {
        if (e.kind == .Key || e.kind == .Button) && int(e.index) < len(keys) {
            dst[e.offset] = keys[e.index]
        }
    }
}
