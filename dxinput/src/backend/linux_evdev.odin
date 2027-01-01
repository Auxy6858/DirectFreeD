#+build linux
package backend

import "core:os"
import "core:strings"
import "core:sys/linux"

// Linux input event struct matching <linux/input.h> on 64-bit Linux.
Input_Event :: struct {
    time_sec:  i64,
    time_usec: i64,
    type:      u16,
    code:      u16,
    value:     i32,
}

EV_KEY :: u16(0x01)
EV_REL :: u16(0x02)
EV_ABS :: u16(0x03)

REL_X     :: u16(0x00)
REL_Y     :: u16(0x01)
REL_WHEEL :: u16(0x08)

BTN_LEFT   :: u16(0x110)
BTN_RIGHT  :: u16(0x111)
BTN_MIDDLE :: u16(0x112)

// EVIOCGNAME(len) = _IOC(_IOC_READ, 'E', 0x06, len)
EVIOCGNAME_256 :: u32((2 << 30) | (256 << 16) | ('E' << 8) | 0x06)

// EVIOCGBIT(ev, len) = _IOC(_IOC_READ, 'E', 0x20 + ev, len)
EVIOCGBIT_EV  :: u32((2 << 30) | (4 << 16) | ('E' << 8) | 0x20)
EVIOCGBIT_KEY :: u32((2 << 30) | (96 << 16) | ('E' << 8) | 0x21)
EVIOCGBIT_REL :: u32((2 << 30) | (4 << 16) | ('E' << 8) | 0x22)

// Linux hidraw ioctls & struct matching <linux/hidraw.h>
BUS_BLUETOOTH :: u32(0x05)

Hidraw_Devinfo :: struct {
    bustype: u32,
    vendor:  i16,
    product: i16,
}

HIDIOCGRAWINFO     :: u32((2 << 30) | (size_of(Hidraw_Devinfo) << 16) | ('H' << 8) | 0x03)
HIDIOCGRAWNAME_256 :: u32((2 << 30) | (256 << 16) | ('H' << 8) | 0x04)
HIDIOCGFEATURE_41  :: u32((3 << 30) | (41 << 16) | ('H' << 8) | 0x07)

HID_MAX_DESCRIPTOR_SIZE :: 4096

Hidraw_Report_Descriptor :: struct {
    size:  u32,
    value: [HID_MAX_DESCRIPTOR_SIZE]u8,
}

HIDIOCGRDESCSIZE :: u32((2 << 30) | (4 << 16) | ('H' << 8) | 0x01)
HIDIOCGRDESC     :: u32((2 << 30) | (size_of(Hidraw_Report_Descriptor) << 16) | ('H' << 8) | 0x02)

// Returns true if a HID report descriptor defines a top-level Generic Desktop
// Application collection for Joystick (0x04) or Gamepad (0x05).
hid_descriptor_is_gamepad :: proc "contextless" (desc: []u8) -> bool {
    usage_page := u32(0)
    usage      := u32(0)
    has_usage  := false
    depth      := 0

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

        val := u32(0)
        for j in 0 ..< data_len {
            val |= u32(desc[i + 1 + j]) << u32(j * 8)
        }

        switch item_type {
        case 1: // Global
            if tag == 0 {
                usage_page = val
            }
        case 2: // Local
            if tag == 0 && !has_usage {
                usage = val
                has_usage = true
            }
        case 0: // Main
            if tag == 0x0A { // Collection
                if depth == 0 && val == 0x01 { // Application Collection
                    if usage_page == 0x01 && has_usage && (usage == 0x04 || usage == 0x05) {
                        return true
                    }
                }
                depth += 1
            } else if tag == 0x0C { // End Collection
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

@(private)
evdev_bit_set :: #force_inline proc "contextless" (bits: []u8, bit: u32) -> bool {
    byte_idx := int(bit / 8)
    if byte_idx >= len(bits) {
        return false
    }
    return (bits[byte_idx] & (u8(1) << (bit % 8))) != 0
}

classify_evdev_caps :: proc "contextless" (ev_bits, key_bits, rel_bits: []u8) -> Device_Kind {
    has_rel_axes := evdev_bit_set(ev_bits, u32(EV_REL)) &&
                    evdev_bit_set(rel_bits, u32(REL_X)) &&
                    evdev_bit_set(rel_bits, u32(REL_Y)) &&
                    evdev_bit_set(key_bits, u32(BTN_LEFT))
    if has_rel_axes {
        return .Mouse
    }
    has_kbd_keys := evdev_bit_set(ev_bits, u32(EV_KEY)) &&
                    evdev_bit_set(key_bits, 1) &&  // KEY_ESC
                    evdev_bit_set(key_bits, 30) && // KEY_A
                    evdev_bit_set(key_bits, 57)    // KEY_SPACE
    if has_kbd_keys {
        return .Keyboard
    }
    return .Unknown
}

// Minimal Linux KEY_* -> DirectInput DIK_* scancode mapping.
linux_key_to_dik :: proc "contextless" (code: u16) -> u8 {
    switch code {
    case 1:       return 0x01 // ESC
    case 2..=11:  return u8(code) // 1..0
    case 16..=25: return u8(code) // Q..P
    case 28:      return 0x1C // ENTER
    case 29:      return 0x1D // LCTRL
    case 30..=38: return u8(code) // A..L
    case 42:      return 0x2A // LSHIFT
    case 44..=50: return u8(code) // Z..M
    case 57:      return 0x39 // SPACE
    case 103:     return 0xC8 // UP
    case 105:     return 0xCB // LEFT
    case 106:     return 0xCD // RIGHT
    case 108:     return 0xD0 // DOWN
    case:         return 0
    }
}

Linux_Evdev_Device :: struct {
    fd:   linux.Fd,
    kind: Device_Kind,
    path: string,
    name: string,
}

open_evdev_device :: proc(path: string, kind: Device_Kind) -> (dev: Linux_Evdev_Device, ok: bool) {
    cpath := strings.clone_to_cstring(path, context.temp_allocator)
    fd, err := linux.open(cpath, {.NONBLOCK})
    if err != .NONE {
        return {}, false
    }

    name_buf: [256]u8
    ioctl_res := linux.ioctl(fd, EVIOCGNAME_256, uintptr(&name_buf[0]))
    name := strings.clone(string(cstring(&name_buf[0]))) if ioctl_res >= 0 else strings.clone(path)

    return Linux_Evdev_Device{
        fd   = fd,
        kind = kind,
        path = strings.clone(path),
        name = name,
    }, true
}

open_hidraw_device :: proc(path: string, model: Controller_Model) -> (dev: Linux_Evdev_Device, ok: bool) {
    cpath := strings.clone_to_cstring(path, context.temp_allocator)
    fd, err := linux.open(cpath, {.RDWR, .NONBLOCK})
    if err != .NONE {
        fd, err = linux.open(cpath, {.NONBLOCK})
        if err != .NONE {
            return {}, false
        }
    }

    info: Hidraw_Devinfo
    if linux.ioctl(fd, HIDIOCGRAWINFO, uintptr(&info)) >= 0 {
        if model == .DualShock4 && info.bustype == BUS_BLUETOOTH {
            // Requesting BT calibration feature report 0x05 switches DS4 into full 0x11 reports.
            bt_cal: [41]u8
            bt_cal[0] = DS4_REPORT_ID_BT_CALIB
            _ = linux.ioctl(fd, HIDIOCGFEATURE_41, uintptr(&bt_cal[0]))
        }
    }

    name_buf: [256]u8
    ioctl_res := linux.ioctl(fd, HIDIOCGRAWNAME_256, uintptr(&name_buf[0]))
    name := strings.clone(string(cstring(&name_buf[0]))) if ioctl_res >= 0 else strings.clone(path)

    return Linux_Evdev_Device{
        fd   = fd,
        kind = .Gamepad,
        path = strings.clone(path),
        name = name,
    }, true
}

close_evdev_device :: proc(dev: ^Linux_Evdev_Device) {
    if dev.fd >= 0 {
        linux.close(dev.fd)
        dev.fd = -1
    }
    delete(dev.path)
    delete(dev.name)
    dev.path = ""
    dev.name = ""
}

enumerate_evdev_paths :: proc(allocator := context.allocator) -> []string {
    dir_fd, err := os.open("/dev/input")
    if err != nil {
        return nil
    }
    defer os.close(dir_fd)

    entries, read_err := os.read_dir(dir_fd, -1, context.temp_allocator)
    if read_err != nil {
        return nil
    }

    out := make([dynamic]string, 0, len(entries), allocator)
    for e in entries {
        if strings.has_prefix(e.name, "event") {
            append(&out, strings.concatenate({"/dev/input/", e.name}, allocator))
        }
    }
    return out[:]
}

discover_evdev_path :: proc(kind: Device_Kind, allocator := context.temp_allocator) -> (path: string, ok: bool) {
    if kind != .Keyboard && kind != .Mouse {
        return "", false
    }
    paths := enumerate_evdev_paths(context.temp_allocator)
    for p in paths {
        cpath := strings.clone_to_cstring(p, context.temp_allocator)
        fd, err := linux.open(cpath, {.NONBLOCK})
        if err != .NONE {
            continue
        }
        ev_bits:  [4]u8
        key_bits: [96]u8
        rel_bits: [4]u8
        _ = linux.ioctl(fd, EVIOCGBIT_EV,  uintptr(&ev_bits[0]))
        _ = linux.ioctl(fd, EVIOCGBIT_KEY, uintptr(&key_bits[0]))
        _ = linux.ioctl(fd, EVIOCGBIT_REL, uintptr(&rel_bits[0]))
        linux.close(fd)

        if classify_evdev_caps(ev_bits[:], key_bits[:], rel_bits[:]) == kind {
            return strings.clone(p, allocator), true
        }
    }
    return "", false
}

poll_keyboard :: proc(dev: ^Linux_Evdev_Device, state: ^Raw_Keyboard_State, events: ^[dynamic]Raw_Event) {
    if dev == nil || dev.fd < 0 {
        return
    }
    buf: [32]Input_Event
    for {
        n, err := linux.read(dev.fd, ([^]u8)(&buf[0])[:size_of(buf)])
        if err != .NONE || n <= 0 {
            break
        }
        count := n / size_of(Input_Event)
        for i in 0 ..< count {
            ev := buf[i]
            if ev.type == EV_KEY {
                dik := linux_key_to_dik(ev.code)
                if dik != 0 {
                    pressed := ev.value != 0
                    state.keys[dik] = 0x80 if pressed else 0x00
                    if events != nil {
                        append(events, Raw_Event{
                            offset    = u32(dik),
                            data      = 0x80 if pressed else 0x00,
                            timestamp = u32(ev.time_sec*1000 + ev.time_usec/1000),
                        })
                    }
                }
            }
        }
    }
}

poll_mouse :: proc(dev: ^Linux_Evdev_Device, state: ^Raw_Mouse_State, events: ^[dynamic]Raw_Event) {
    if dev == nil || dev.fd < 0 {
        return
    }
    state.dx = 0
    state.dy = 0
    state.dz = 0
    buf: [32]Input_Event
    for {
        n, err := linux.read(dev.fd, ([^]u8)(&buf[0])[:size_of(buf)])
        if err != .NONE || n <= 0 {
            break
        }
        count := n / size_of(Input_Event)
        for i in 0 ..< count {
            ev := buf[i]
            ts := u32(ev.time_sec*1000 + ev.time_usec/1000)
            switch ev.type {
            case EV_REL:
                switch ev.code {
                case REL_X:
                    state.dx += ev.value
                    if events != nil { append(events, Raw_Event{offset = 0, data = u32(ev.value), timestamp = ts}) }
                case REL_Y:
                    state.dy += ev.value
                    if events != nil { append(events, Raw_Event{offset = 4, data = u32(ev.value), timestamp = ts}) }
                case REL_WHEEL:
                    state.dz += ev.value
                    if events != nil { append(events, Raw_Event{offset = 8, data = u32(ev.value), timestamp = ts}) }
                }
            case EV_KEY:
                btn_idx := -1
                switch ev.code {
                case BTN_LEFT:   btn_idx = 0
                case BTN_RIGHT:  btn_idx = 1
                case BTN_MIDDLE: btn_idx = 2
                }
                if btn_idx >= 0 {
                    val := u8(0x80) if ev.value != 0 else u8(0x00)
                    state.buttons[btn_idx] = val
                    if events != nil { append(events, Raw_Event{offset = u32(12 + btn_idx), data = u32(val), timestamp = ts}) }
                }
            }
        }
    }
}

// ----------------------------------------------------------------------------
// Platform-unified backend API matching windows_rawinput.odin
// ----------------------------------------------------------------------------

Linux_Handle :: struct {
    kind:  Device_Kind,
    model: Controller_Model,
    evdev: Linux_Evdev_Device,
    open:  bool,
}

platform_enumerate_gamepads :: proc(allocator := context.allocator) -> []Platform_Device_Desc {
    dir_fd, err := os.open("/dev")
    if err != nil {
        return nil
    }
    defer os.close(dir_fd)

    entries, read_err := os.read_dir(dir_fd, -1, context.temp_allocator)
    if read_err != nil {
        return nil
    }

    out := make([dynamic]Platform_Device_Desc, 0, 4, allocator)
    for e in entries {
        if !strings.has_prefix(e.name, "hidraw") {
            continue
        }
        path := strings.concatenate({"/dev/", e.name}, context.temp_allocator)
        cpath := strings.clone_to_cstring(path, context.temp_allocator)
        fd, open_err := linux.open(cpath, {.NONBLOCK})
        if open_err != .NONE {
            continue
        }
        info: Hidraw_Devinfo
        info_rc := linux.ioctl(fd, HIDIOCGRAWINFO, uintptr(&info))
        if info_rc < 0 {
            linux.close(fd)
            continue
        }
        vid := u16(info.vendor)
        pid := u16(info.product)
        model, ok := is_dualshock_device(vid, pid)
        if !ok {
            linux.close(fd)
            continue
        }

        desc_size: i32
        rdesc: Hidraw_Report_Descriptor
        size_rc := linux.ioctl(fd, HIDIOCGRDESCSIZE, uintptr(&desc_size))
        if size_rc < 0 || desc_size <= 0 || desc_size > HID_MAX_DESCRIPTOR_SIZE {
            linux.close(fd)
            continue
        }
        rdesc.size = u32(desc_size)
        desc_rc := linux.ioctl(fd, HIDIOCGRDESC, uintptr(&rdesc))
        name_buf: [256]u8
        name_rc := linux.ioctl(fd, HIDIOCGRAWNAME_256, uintptr(&name_buf[0]))
        linux.close(fd)

        if desc_rc < 0 || rdesc.size == 0 || rdesc.size > HID_MAX_DESCRIPTOR_SIZE {
            continue
        }
        if !hid_descriptor_is_gamepad(rdesc.value[:rdesc.size]) {
            continue
        }

        default_name := "Sony DualShock 4 Wireless Controller" if model == .DualShock4 else "Sony DualSense Wireless Controller"
        disp_name := string(cstring(&name_buf[0])) if (name_rc >= 0 && name_buf[0] != 0) else default_name
        transport := DS4_Transport.Bluetooth if info.bustype == BUS_BLUETOOTH else DS4_Transport.USB

        append(&out, Platform_Device_Desc{
            kind      = .Gamepad,
            model     = model,
            vid       = vid,
            pid       = pid,
            transport = transport,
            name      = strings.clone(disp_name, allocator),
            path      = strings.clone(path, allocator),
        })
    }

    return out[:]
}

platform_open_device :: proc(kind: Device_Kind, model: Controller_Model, path: string) -> Platform_Device_Handle {
    h := new(Linux_Handle)
    h.kind = kind
    h.model = model
    h.evdev.fd = -1

    target_path := path
    if len(target_path) == 0 {
        switch kind {
        case .Keyboard, .Mouse:
            if discovered, ok := discover_evdev_path(kind, context.temp_allocator); ok {
                target_path = discovered
            }
        case .Gamepad:
            pads := platform_enumerate_gamepads(context.temp_allocator)
            for p in pads {
                if p.model == model {
                    target_path = p.path
                    break
                }
            }
        case .Unknown:
        }
    }

    if len(target_path) > 0 {
        if kind == .Gamepad {
            if dev, ok := open_hidraw_device(target_path, model); ok {
                h.evdev = dev
                h.open = true
            }
        } else {
            if dev, ok := open_evdev_device(target_path, kind); ok {
                h.evdev = dev
                h.open = true
            }
        }
    }
    return Platform_Device_Handle(h)
}

platform_close_device :: proc(handle: Platform_Device_Handle) {
    if handle == nil {
        return
    }
    h := cast(^Linux_Handle)handle
    if h.open {
        close_evdev_device(&h.evdev)
        h.open = false
    }
    free(h)
}

platform_poll_keyboard :: proc(handle: Platform_Device_Handle, state: ^Raw_Keyboard_State, events: ^[dynamic]Raw_Event) {
    if handle == nil || state == nil { return }
    h := cast(^Linux_Handle)handle
    if h.open {
        poll_keyboard(&h.evdev, state, events)
    }
}

platform_poll_mouse :: proc(handle: Platform_Device_Handle, state: ^Raw_Mouse_State, events: ^[dynamic]Raw_Event) {
    if handle == nil || state == nil { return }
    h := cast(^Linux_Handle)handle
    if h.open {
        poll_mouse(&h.evdev, state, events)
    }
}

platform_poll_gamepad :: proc(handle: Platform_Device_Handle, state: ^DualShock_State) {
    if handle == nil || state == nil { return }
    h := cast(^Linux_Handle)handle
    if !h.open { return }
    buf: [128]u8
    for {
        n, err := linux.read(h.evdev.fd, buf[:])
        if err != .NONE || n <= 0 { break }
        switch h.model {
        case .DualShock4: _ = parse_ds4_report(buf[:n], state)
        case .DualSense:  _ = parse_dualsense_usb_report(buf[:n], state)
        case .Unknown:
        }
    }
}

platform_write_hid_output :: proc(handle: Platform_Device_Handle, data: []u8) -> bool {
    if handle == nil || len(data) == 0 { return false }
    h := cast(^Linux_Handle)handle
    if !h.open || h.evdev.fd < 0 { return false }
    n, err := linux.write(h.evdev.fd, data)
    return err == .NONE && n == len(data)
}

platform_is_window_foreground :: proc(hwnd: rawptr) -> bool {
    return true
}

platform_is_device_connected :: proc(handle: Platform_Device_Handle) -> bool {
    return handle != nil
}

platform_debug_log :: proc(msg: string) {}

platform_set_event_notification :: proc(handle: Platform_Device_Handle, event_handle: rawptr) {}

platform_signal_event :: proc(event_handle: rawptr) {}
