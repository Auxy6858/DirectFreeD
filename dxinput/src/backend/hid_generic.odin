package backend

// ============================================================================
// Generic USB / Bluetooth HID Report Descriptor parser & input report decoder.
//
// Parses standard HID short/long items to build a Generic_HID_Layout mapping
// axes (X/Y/Z/Rx/Ry/Rz/Slider0/Slider1), hat switches (up to 4 POVs), and
// buttons (up to 128) for arbitrary gamepads and joysticks.
//
// Zero external dependencies; completely contextless.
// ============================================================================

@(private)
HID_MAX_GLOBAL_STACK :: 8

@(private)
HID_MAX_LOCAL_USAGES :: 64

@(private)
HID_USAGE_PAGE_GENERIC_DESKTOP :: u16(0x01)

@(private)
HID_USAGE_PAGE_BUTTON :: u16(0x09)

@(private)
HID_USAGE_JOYSTICK :: u16(0x04)

@(private)
HID_USAGE_GAMEPAD :: u16(0x05)

@(private)
HID_COLLECTION_APPLICATION :: u32(0x01)

@(private)
HID_Global_State :: struct {
    usage_page:      u16,
    logical_min:     i32,
    logical_max:     i32,
    logical_max_raw: u32,
    report_size:     u32,
    report_count:    u32,
    report_id:       u8,
}

@(private)
HID_Local_State :: struct {
    usages:        [HID_MAX_LOCAL_USAGES]u32,
    usage_count:   int,
    usage_min:     u32,
    usage_max:     u32,
    has_usage_min: bool,
    has_usage_max: bool,
}

@(private)
hid_read_u32_le :: proc "contextless" (b: []u8) -> u32 {
    val := u32(0)
    for j in 0 ..< len(b) {
        val |= u32(b[j]) << u32(j * 8)
    }
    return val
}

@(private)
hid_read_i32_le :: proc "contextless" (b: []u8) -> i32 {
    switch len(b) {
    case 0: return 0
    case 1: return i32(i8(b[0]))
    case 2: return i32(i16(u16(b[0]) | (u16(b[1]) << 8)))
    case 4: return i32(u32(b[0]) | (u32(b[1]) << 8) | (u32(b[2]) << 16) | (u32(b[3]) << 24))
    case:   return 0
    }
}

@(private)
hid_extract_bits :: proc "contextless" (data: []u8, bit_offset, bit_size: u32) -> (u32, bool) {
    if bit_size == 0 || bit_size > 32 {
        return 0, false
    }
    if u64(bit_offset) + u64(bit_size) > u64(len(data)) * 8 {
        return 0, false
    }
    val := u32(0)
    for b in u32(0) ..< bit_size {
        abs_bit  := bit_offset + b
        byte_idx := abs_bit >> 3
        bit_idx  := abs_bit & 7
        if ((data[byte_idx] >> bit_idx) & 1) != 0 {
            val |= u32(1) << b
        }
    }
    return val, true
}

@(private)
hid_sign_extend :: proc "contextless" (raw: u32, bit_size: u32) -> i32 {
    if bit_size == 0 || bit_size >= 32 {
        return i32(raw)
    }
    sign_bit := u32(1) << (bit_size - 1)
    if (raw & sign_bit) != 0 {
        return i32(raw | ~((u32(1) << bit_size) - 1))
    }
    return i32(raw)
}

@(private)
hid_usage_to_axis_slot :: proc "contextless" (usage: u16) -> (slot: HID_Axis_Slot, ok: bool) {
    switch usage {
    case 0x30: return .X,       true
    case 0x31: return .Y,       true
    case 0x32: return .Z,       true
    case 0x33: return .Rx,      true
    case 0x34: return .Ry,      true
    case 0x35: return .Rz,      true
    case 0x36: return .Slider0, true
    case 0x37: return .Slider1, true
    case:      return .X,       false
    }
}

// Returns true if a HID report descriptor defines a top-level Generic Desktop (0x01)
// Application collection for Joystick (0x04) or Gamepad (0x05).
// Named generic_hid_descriptor_is_gamepad to avoid colliding with linux_evdev.odin.
generic_hid_descriptor_is_gamepad :: proc "contextless" (desc: []u8) -> bool {
    global: HID_Global_State
    stack:  [HID_MAX_GLOBAL_STACK]HID_Global_State
    sp := 0

    usage     := u32(0)
    has_usage := false
    depth     := 0

    i := 0
    for i < len(desc) {
        prefix := desc[i]
        if prefix == 0xFE {
            // Long item: [0xFE, data_size, tag, data...]
            if i + 2 >= len(desc) {
                break
            }
            data_len := int(desc[i + 1])
            next := i + 3 + data_len
            if next > len(desc) {
                break
            }
            i = next
            continue
        }

        size_code := prefix & 0x03
        data_len  := 4 if size_code == 3 else int(size_code)
        item_type := (prefix >> 2) & 0x03
        tag       := (prefix >> 4) & 0x0F

        if i + 1 + data_len > len(desc) {
            break
        }

        payload := desc[i + 1 : i + 1 + data_len]
        uval    := hid_read_u32_le(payload)

        switch item_type {
        case 1: // Global
            switch tag {
            case 0: // Usage Page
                global.usage_page = u16(uval & 0xFFFF)
            case 10: // Push
                if sp < HID_MAX_GLOBAL_STACK {
                    stack[sp] = global
                    sp += 1
                }
            case 11: // Pop
                if sp > 0 {
                    sp -= 1
                    global = stack[sp]
                }
            }
        case 2: // Local
            if tag == 0 && !has_usage {
                usage = uval
                has_usage = true
            }
        case 0: // Main
            if tag == 10 { // Collection
                if depth == 0 && uval == HID_COLLECTION_APPLICATION {
                    up := u16(usage >> 16) if usage > 0xFFFF else global.usage_page
                    u  := u16(usage & 0xFFFF)
                    if up == HID_USAGE_PAGE_GENERIC_DESKTOP && has_usage &&
                       (u == HID_USAGE_JOYSTICK || u == HID_USAGE_GAMEPAD) {
                        return true
                    }
                }
                depth += 1
            } else if tag == 12 { // End Collection
                if depth > 0 {
                    depth -= 1
                }
            }
            usage = 0
            has_usage = false
        }

        i += 1 + data_len
    }

    return false
}

// Parse a HID report descriptor into a Generic_HID_Layout describing all
// Generic Desktop axes, hat switches, and Button page inputs.
// Returns true if at least one axis, button, or hat was discovered.
parse_hid_report_descriptor :: proc "contextless" (desc: []u8, layout: ^Generic_HID_Layout) -> bool {
    if layout == nil || len(desc) == 0 {
        return false
    }

    layout^ = {}

    global:      HID_Global_State
    local:       HID_Local_State
    stack:       [HID_MAX_GLOBAL_STACK]HID_Global_State
    bit_offsets: [256]u32

    sp                     := 0
    depth                  := 0
    seen_app_collection    := false
    current_app_is_gamepad := false

    i := 0
    for i < len(desc) {
        prefix := desc[i]
        if prefix == 0xFE {
            // Long item: [0xFE, data_size, tag, data...]
            if i + 2 >= len(desc) {
                break
            }
            data_len := int(desc[i + 1])
            next := i + 3 + data_len
            if next > len(desc) {
                break
            }
            i = next
            continue
        }

        size_code := prefix & 0x03
        data_len  := 4 if size_code == 3 else int(size_code)
        item_type := (prefix >> 2) & 0x03
        tag       := (prefix >> 4) & 0x0F

        if i + 1 + data_len > len(desc) {
            break
        }

        payload := desc[i + 1 : i + 1 + data_len]
        uval    := hid_read_u32_le(payload)

        switch item_type {
        case 1: // Global
            switch tag {
            case 0: // Usage Page
                global.usage_page = u16(uval & 0xFFFF)
            case 1: // Logical Minimum
                global.logical_min = hid_read_i32_le(payload)
            case 2: // Logical Maximum
                global.logical_max     = hid_read_i32_le(payload)
                global.logical_max_raw = uval
            case 7: // Report Size
                global.report_size = uval
            case 8: // Report ID (0x85)
                global.report_id = u8(uval & 0xFF)
                if global.report_id != 0 {
                    layout.has_report_id = true
                }
            case 9: // Report Count (0x95)
                global.report_count = uval
            case 10: // Push
                if sp < HID_MAX_GLOBAL_STACK {
                    stack[sp] = global
                    sp += 1
                }
            case 11: // Pop
                if sp > 0 {
                    sp -= 1
                    global = stack[sp]
                }
            }

        case 2: // Local
            switch tag {
            case 0: // Usage
                if local.usage_count < HID_MAX_LOCAL_USAGES {
                    local.usages[local.usage_count] = uval
                    local.usage_count += 1
                }
            case 1: // Usage Minimum
                local.usage_min = uval
                local.has_usage_min = true
            case 2: // Usage Maximum
                local.usage_max = uval
                local.has_usage_max = true
            }

        case 0: // Main
            switch tag {
            case 8: // Input
                rid        := global.report_id
                base_bit   := bit_offsets[rid]
                total_bits := global.report_size * global.report_count
                is_const   := (uval & 0x01) != 0

                map_items := !is_const && (!seen_app_collection || current_app_is_gamepad)
                if map_items && global.report_size > 0 && global.report_count > 0 {
                    lmin := global.logical_min
                    lmax := global.logical_max
                    // Accommodate descriptors that encode unsigned max values like 0x25 0xFF (255).
                    if lmin >= 0 && lmax < lmin && global.logical_max_raw <= 0x7FFFFFFF {
                        lmax = i32(global.logical_max_raw)
                    }

                    for k in u32(0) ..< global.report_count {
                        cur_bit := base_bit + k * global.report_size

                        raw_usage := u32(0)
                        has_usage := false
                        if local.usage_count > 0 {
                            idx := int(k)
                            if idx >= local.usage_count {
                                idx = local.usage_count - 1
                            }
                            raw_usage = local.usages[idx]
                            has_usage = true
                        } else if local.has_usage_min && local.has_usage_max {
                            raw_usage = local.usage_min + k
                            if raw_usage > local.usage_max {
                                raw_usage = local.usage_max
                            }
                            has_usage = true
                        }

                        if !has_usage {
                            continue
                        }

                        up    := u16(raw_usage >> 16) if raw_usage > 0xFFFF else global.usage_page
                        usage := u16(raw_usage & 0xFFFF)

                        switch up {
                        case HID_USAGE_PAGE_GENERIC_DESKTOP:
                            if usage == 0x39 { // Hat Switch
                                if int(layout.hat_count) < len(layout.hats) {
                                    hat_idx := layout.hat_count
                                    layout.hats[hat_idx] = HID_Hat_Binding{
                                        pov_index   = hat_idx,
                                        report_id   = rid,
                                        bit_offset  = cur_bit,
                                        bit_size    = global.report_size,
                                        logical_min = lmin,
                                        logical_max = lmax,
                                    }
                                    layout.hat_count += 1
                                }
                            } else if slot, ok := hid_usage_to_axis_slot(usage); ok {
                                slot_idx := int(slot)
                                if !layout.axis_present[slot_idx] {
                                    layout.axes[slot_idx] = HID_Axis_Binding{
                                        slot        = slot,
                                        report_id   = rid,
                                        bit_offset  = cur_bit,
                                        bit_size    = global.report_size,
                                        logical_min = lmin,
                                        logical_max = lmax,
                                        usage_page  = up,
                                        usage       = usage,
                                    }
                                    layout.axis_present[slot_idx] = true
                                    layout.axis_count += 1
                                }
                            }

                        case HID_USAGE_PAGE_BUTTON:
                            if usage >= 1 && usage <= 128 && int(layout.button_count) < len(layout.buttons) {
                                btn_idx := u8(usage - 1)
                                layout.buttons[layout.button_count] = HID_Button_Binding{
                                    button_index = btn_idx,
                                    report_id    = rid,
                                    bit_offset   = cur_bit,
                                    bit_size     = global.report_size,
                                }
                                layout.button_count += 1
                            }
                        }
                    }
                }

                bit_offsets[rid] += total_bits

            case 10: // Collection
                if depth == 0 && uval == HID_COLLECTION_APPLICATION {
                    seen_app_collection = true
                    app_up := global.usage_page
                    app_u  := u16(0)
                    has_app_u := false
                    if local.usage_count > 0 {
                        first_u := local.usages[0]
                        if first_u > 0xFFFF {
                            app_up = u16(first_u >> 16)
                        }
                        app_u = u16(first_u & 0xFFFF)
                        has_app_u = true
                    }
                    current_app_is_gamepad =
                        app_up == HID_USAGE_PAGE_GENERIC_DESKTOP &&
                        has_app_u &&
                        (app_u == HID_USAGE_JOYSTICK || app_u == HID_USAGE_GAMEPAD)
                }
                depth += 1

            case 12: // End Collection
                if depth > 0 {
                    depth -= 1
                    if depth == 0 {
                        current_app_is_gamepad = false
                    }
                }
            }

            // Every Main item clears the Local state table per the HID specification.
            local = {}
        }

        i += 1 + data_len
    }

    return layout.axis_count > 0 || layout.button_count > 0 || layout.hat_count > 0
}

// Decode a raw HID input report into DualShock_State using a parsed Generic_HID_Layout.
// Returns true if at least one field matching the report ID was extracted.
parse_generic_hid_report :: proc "contextless" (layout: ^Generic_HID_Layout, report: []u8, out: ^DualShock_State) -> bool {
    if layout == nil || out == nil || len(report) == 0 {
        return false
    }

    report_id := u8(0)
    payload: []u8
    if layout.has_report_id {
        report_id = report[0]
        payload   = report[1:]
    } else {
        payload = report
    }

    if out.model != .GenericHID {
        out^ = {}
        out.left_x   = 128
        out.left_y   = 128
        out.right_x  = 128
        out.right_y  = 128
        out.dpad_hat = 8
        out.sliders  = {128, 128}
        out.povs     = {0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF}
    }

    matched := false

    // Axes
    for i in 0 ..< len(layout.axes) {
        if !layout.axis_present[i] {
            continue
        }
        axis := layout.axes[i]
        if axis.report_id != report_id {
            continue
        }
        raw, ok := hid_extract_bits(payload, axis.bit_offset, axis.bit_size)
        if !ok {
            continue
        }
        val := hid_sign_extend(raw, axis.bit_size) if axis.logical_min < 0 else i32(raw)
        if val < axis.logical_min {
            val = axis.logical_min
        } else if axis.logical_max > axis.logical_min && val > axis.logical_max {
            val = axis.logical_max
        }

        scaled := i32(32768)
        if axis.logical_max > axis.logical_min {
            span := i64(axis.logical_max) - i64(axis.logical_min)
            scaled = i32(((i64(val) - i64(axis.logical_min)) * 65535 + span / 2) / span)
            if scaled < 0 {
                scaled = 0
            } else if scaled > 65535 {
                scaled = 65535
            }
        }

        out.generic_axes[i]         = scaled
        out.generic_axis_present[i] = true

        u8_val := u8((scaled * 255 + 32767) / 65535)
        switch axis.slot {
        case .X:       out.left_x     = u8_val
        case .Y:       out.left_y     = u8_val
        case .Z:       out.l2_trigger = u8_val
        case .Rx:      out.right_x    = u8_val
        case .Ry:      out.right_y    = u8_val
        case .Rz:      out.r2_trigger = u8_val
        case .Slider0: out.sliders[0] = u8_val
        case .Slider1: out.sliders[1] = u8_val
        }

        matched = true
    }

    // Hat switches (POVs)
    for i in 0 ..< int(layout.hat_count) {
        hat := layout.hats[i]
        if hat.report_id != report_id || int(hat.pov_index) >= len(out.povs) {
            continue
        }
        raw, ok := hid_extract_bits(payload, hat.bit_offset, hat.bit_size)
        if !ok {
            continue
        }
        val := hid_sign_extend(raw, hat.bit_size) if hat.logical_min < 0 else i32(raw)

        pov := u32(0xFFFFFFFF)
        if val >= hat.logical_min && val <= hat.logical_max && hat.logical_max >= hat.logical_min {
            count := i64(hat.logical_max) - i64(hat.logical_min) + 1
            idx   := i64(val) - i64(hat.logical_min)
            if count > 0 {
                pov = u32((idx * 36000) / count)
            }
        }
        out.povs[hat.pov_index] = pov
        if hat.pov_index == 0 {
            if pov == 0xFFFFFFFF {
                out.dpad_hat = 8
            } else {
                out.dpad_hat = u8(((pov + 2250) / 4500) % 8)
            }
        }

        matched = true
    }

    // Buttons
    for i in 0 ..< int(layout.button_count) {
        btn := layout.buttons[i]
        if btn.report_id != report_id || int(btn.button_index) >= len(out.extra_buttons) {
            continue
        }
        raw, ok := hid_extract_bits(payload, btn.bit_offset, btn.bit_size)
        if !ok {
            continue
        }
        out.extra_buttons[btn.button_index] = 0x80 if raw != 0 else 0x00
        matched = true
    }

    if !matched {
        return false
    }

    for i in 0 ..< 14 {
        out.buttons[i] = out.extra_buttons[i]
    }
    out.num_buttons        = layout.button_count
    out.has_generic_layout = true
    out.model              = .GenericHID
    return true
}
