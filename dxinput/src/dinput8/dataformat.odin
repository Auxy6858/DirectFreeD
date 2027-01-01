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
    data_size: u32,
    is_custom: bool,
    entries:   [dynamic]Data_Format_Entry,
}

destroy_compiled_data_format :: proc(fmt: ^Compiled_Data_Format) {
    if fmt == nil {
        return
    }
    delete(fmt.entries)
    fmt.entries = nil
    fmt.data_size = 0
    fmt.is_custom = false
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

    if df.rgodf == nil || df.dwNumObjs == 0 {
        clear(&out.entries)
        out.data_size = df.dwDataSize
        out.is_custom = false
        return DI_OK
    }

    tmp_entries := make([dynamic]Data_Format_Entry, 0, int(df.dwNumObjs), context.temp_allocator)
    next_axis   := u16(0)
    next_slider := u16(0)
    next_pov    := u16(0)
    next_button := u16(0)
    next_key    := u16(0)

    for i in u32(0) ..< df.dwNumObjs {
        odf := df.rgodf[i]
        raw_type := DIDFT_GETTYPE(odf.dwType)
        inst := DIDFT_GETINSTANCE(odf.dwType)
        any_inst := (odf.dwType & DIDFT_ANYINSTANCE) == DIDFT_ANYINSTANCE

        entry := Data_Format_Entry{offset = odf.dwOfs}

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
                idx := next_slider if any_inst else u16(inst)
                next_slider += 1
                entry.kind = .Slider_0 if (idx % 2) == 0 else .Slider_1
            } else if g == GUID_POV {
                idx := next_pov if any_inst else u16(inst)
                next_pov += 1
                switch idx % 4 {
                case 0: entry.kind = .POV_0
                case 1: entry.kind = .POV_1
                case 2: entry.kind = .POV_2
                case 3: entry.kind = .POV_3
                }
            } else if g == GUID_Button {
                entry.kind = .Button
                entry.is_button_or_key = true
                entry.index = next_button if any_inst else u16(inst)
                next_button += 1
            } else if g == GUID_Key {
                entry.kind = .Key
                entry.is_button_or_key = true
                entry.index = next_key if any_inst else u16(inst)
                next_key += 1
            }
        }

        // Fallback when pguid is nil: infer from dwType bits.
        if entry.kind == .None {
            if (raw_type & DIDFT_POV) != 0 {
                idx := next_pov if any_inst else u16(inst)
                next_pov += 1
                switch idx % 4 {
                case 0: entry.kind = .POV_0
                case 1: entry.kind = .POV_1
                case 2: entry.kind = .POV_2
                case 3: entry.kind = .POV_3
                }
            } else if (raw_type & DIDFT_BUTTON) != 0 {
                if kind == .Keyboard {
                    entry.kind = .Key
                    entry.is_button_or_key = true
                    entry.index = next_key if any_inst else u16(inst)
                    next_key += 1
                } else {
                    entry.kind = .Button
                    entry.is_button_or_key = true
                    entry.index = next_button if any_inst else u16(inst)
                    next_button += 1
                }
            } else if (raw_type & DIDFT_AXIS) != 0 {
                idx := next_axis if any_inst else u16(inst)
                next_axis += 1
                switch idx {
                case 0: entry.kind = .Axis_X
                case 1: entry.kind = .Axis_Y
                case 2: entry.kind = .Axis_Z
                case 3: entry.kind = .Axis_Rx
                case 4: entry.kind = .Axis_Ry
                case 5: entry.kind = .Axis_Rz
                case 6: entry.kind = .Slider_0
                case:   entry.kind = .Slider_1
                }
            }
        }

        if entry.kind == .None {
            continue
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
