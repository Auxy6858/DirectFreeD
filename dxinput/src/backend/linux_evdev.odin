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
    return nil
}

platform_open_device :: proc(kind: Device_Kind, model: Controller_Model, path: string) -> Platform_Device_Handle {
    h := new(Linux_Handle)
    h.kind = kind
    h.model = model
    h.evdev.fd = -1
    if len(path) > 0 {
        if dev, ok := open_evdev_device(path, kind); ok {
            h.evdev = dev
            h.open = true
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
