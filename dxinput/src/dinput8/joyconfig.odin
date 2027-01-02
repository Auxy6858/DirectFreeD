package dinput8

import "core:mem"
import "core:sync"
import b "../backend"

// ============================================================================
// Thread-safe stateful `IDirectInputJoyConfig8` store (`dinputd.h`).
//
// Pre-seeded with Sony DualShock 4 (`VID_054C&PID_09CC`), DualSense
// (`VID_054C&PID_0CE6`), and Generic HID Gamepad (`GENERIC_HID_GAMEPAD`).
// Procs are prefixed `jc_store_*` to avoid colliding with legacy `jc_*` stubs
// in `impl.odin`.
// ============================================================================

MAX_JOY_CONFIG_SLOTS :: 16
MAX_JOY_TYPE_NAME    :: 256

@(private)
JoyConfig_Type_Record :: struct {
    name: [MAX_JOY_TYPE_NAME]WCHAR,
    info: DIJOYTYPEINFO,
}

@(private)
JoyConfig_Slot :: struct {
    valid: bool,
    cfg:   DIJOYCONFIG,
}

JoyConfig_Store :: struct {
    mu:           sync.Mutex,
    initialized:  bool,
    acquired:     bool,
    hwnd_locked:  bool,
    coop_hwnd:    HWND,
    coop_flags:   DWORD,
    notify_count: DWORD,
    types:        [dynamic]JoyConfig_Type_Record,
    slots:        [MAX_JOY_CONFIG_SLOTS]JoyConfig_Slot,
    user_values:  DIJOYUSERVALUES,
    next_synth_h: uintptr,
}

@(private="file")
g_jc_store: JoyConfig_Store

@(private="file")
jc_ascii_lower :: #force_inline proc "contextless" (c: WCHAR) -> WCHAR {
    if c >= 'A' && c <= 'Z' {
        return c + ('a' - 'A')
    }
    return c
}

@(private="file")
jc_wchar_eq_ci :: proc "contextless" (a: []WCHAR, b: []WCHAR) -> bool {
    i := 0
    for i < len(a) && i < len(b) {
        ca := a[i]
        cb := b[i]
        if jc_ascii_lower(ca) != jc_ascii_lower(cb) {
            return false
        }
        if ca == 0 {
            return true
        }
        i += 1
    }
    a_end := (i >= len(a) || a[i] == 0)
    b_end := (i >= len(b) || b[i] == 0)
    return a_end && b_end
}

@(private="file")
jc_copy_lpcwstr :: proc "contextless" (dst: []WCHAR, src: LPCWSTR) -> int {
    if len(dst) == 0 {
        return 0
    }
    if src == nil {
        dst[0] = 0
        return 0
    }
    n := 0
    for n < len(dst) - 1 && src[n] != 0 {
        dst[n] = src[n]
        n += 1
    }
    dst[n] = 0
    return n
}

@(private="file")
jc_wchar_empty :: proc "contextless" (src: LPCWSTR) -> bool {
    return src == nil || src[0] == 0
}

@(private="file")
jc_seed_defaults_locked :: proc() {
    clear(&g_jc_store.types)

    ds4 := JoyConfig_Type_Record{}
    copy_utf16_name(ds4.name[:], "VID_054C&PID_09CC")
    ds4.info.dwSize       = size_of(DIJOYTYPEINFO)
    ds4.info.hws.dwFlags  = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
    ds4.info.hws.dwNumButtons = 14
    copy_utf16_name(ds4.info.wszDisplayName[:], "Sony DualShock 4 Wireless Controller")
    copy_utf16_name(ds4.info.wszHardwareId[:], "HID\\VID_054C&PID_09CC")
    append(&g_jc_store.types, ds4)

    ds5 := JoyConfig_Type_Record{}
    copy_utf16_name(ds5.name[:], "VID_054C&PID_0CE6")
    ds5.info.dwSize       = size_of(DIJOYTYPEINFO)
    ds5.info.hws.dwFlags  = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
    ds5.info.hws.dwNumButtons = 14
    copy_utf16_name(ds5.info.wszDisplayName[:], "Sony DualSense Wireless Controller")
    copy_utf16_name(ds5.info.wszHardwareId[:], "HID\\VID_054C&PID_0CE6")
    append(&g_jc_store.types, ds5)

    gen := JoyConfig_Type_Record{}
    copy_utf16_name(gen.name[:], "GENERIC_HID_GAMEPAD")
    gen.info.dwSize       = size_of(DIJOYTYPEINFO)
    gen.info.hws.dwFlags  = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
    gen.info.hws.dwNumButtons = 16
    copy_utf16_name(gen.info.wszDisplayName[:], "Generic HID Gamepad")
    copy_utf16_name(gen.info.wszHardwareId[:], "HID\\GENERIC_GAMEPAD")
    append(&g_jc_store.types, gen)

    g_jc_store.slots = {}
    g_jc_store.user_values = {}
    g_jc_store.user_values.dwSize = size_of(DIJOYUSERVALUES)
    g_jc_store.next_synth_h = 0x4A43_0100
    g_jc_store.initialized = true
}

@(private="file")
jc_ensure_init_locked :: proc() {
    if !g_jc_store.initialized {
        jc_seed_defaults_locked()
    }
}

@(private="file")
jc_find_type_locked :: proc "contextless" (name_buf: []WCHAR) -> int {
    for i in 0 ..< len(g_jc_store.types) {
        if jc_wchar_eq_ci(g_jc_store.types[i].name[:], name_buf) {
            return i
        }
    }
    return -1
}

jc_store_reset_for_tests :: proc() {
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    delete(g_jc_store.types)
    g_jc_store.types = nil
    g_jc_store.acquired     = false
    g_jc_store.hwnd_locked  = false
    g_jc_store.coop_hwnd    = nil
    g_jc_store.coop_flags   = 0
    g_jc_store.notify_count = 0
    g_jc_store.initialized  = false
    jc_seed_defaults_locked()
}

jc_store_acquire :: proc(hwnd_lock: bool) -> HRESULT {
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()
    if g_jc_store.acquired {
        return S_FALSE
    }
    g_jc_store.acquired = true
    g_jc_store.hwnd_locked = hwnd_lock
    return DI_OK
}

jc_store_unacquire :: proc() -> HRESULT {
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()
    if !g_jc_store.acquired {
        return DI_NOEFFECT
    }
    g_jc_store.acquired = false
    g_jc_store.hwnd_locked = false
    return DI_OK
}

jc_store_set_cooperative_level :: proc(hwnd: HWND, flags: DWORD) -> HRESULT {
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()
    g_jc_store.coop_hwnd = hwnd
    g_jc_store.coop_flags = flags
    return DI_OK
}

jc_store_send_notify :: proc() -> HRESULT {
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()
    g_jc_store.notify_count += 1
    return DI_OK
}

jc_store_enum_types :: proc(cb: LPDIJOYTYPECALLBACK, ref: LPVOID) -> HRESULT {
    if cb == nil {
        return DI_OK
    }

    // Snapshot type names while holding the lock, then unlock before calling cb
    // so callbacks may safely re-enter jc_store_get_type_info.
    snapshot: [dynamic][MAX_JOY_TYPE_NAME]WCHAR
    snapshot.allocator = context.temp_allocator

    sync.mutex_lock(&g_jc_store.mu)
    jc_ensure_init_locked()
    reserve(&snapshot, len(g_jc_store.types))
    for i in 0 ..< len(g_jc_store.types) {
        append(&snapshot, g_jc_store.types[i].name)
    }
    sync.mutex_unlock(&g_jc_store.mu)

    for i in 0 ..< len(snapshot) {
        if cb(&snapshot[i][0], ref) == DIENUM_STOP {
            break
        }
    }
    return DI_OK
}

jc_store_get_type_info :: proc(name: LPCWSTR, pjti: ^DIJOYTYPEINFO, flags: DWORD) -> HRESULT {
    _ = flags
    if pjti == nil {
        return E_POINTER
    }
    if pjti.dwSize < size_of(DIJOYTYPEINFO_DX5) {
        return DIERR_INVALIDPARAM
    }

    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    idx := -1
    if jc_wchar_empty(name) {
        if len(g_jc_store.types) > 0 {
            idx = 0
        }
    } else {
        key: [MAX_JOY_TYPE_NAME]WCHAR
        _ = jc_copy_lpcwstr(key[:], name)
        idx = jc_find_type_locked(key[:])
    }
    if idx < 0 {
        return DIERR_NOTFOUND
    }

    sz := pjti.dwSize
    copy_sz := min(int(sz), size_of(DIJOYTYPEINFO))
    mem.zero(pjti, copy_sz)
    mem.copy(pjti, &g_jc_store.types[idx].info, copy_sz)
    pjti.dwSize = sz
    return DI_OK
}

jc_store_set_type_info :: proc(name: LPCWSTR, pjti: ^DIJOYTYPEINFO, flags: DWORD, new_name: LPCWSTR) -> HRESULT {
    if jc_wchar_empty(name) || pjti == nil || pjti.dwSize < size_of(DIJOYTYPEINFO_DX5) {
        return DIERR_INVALIDPARAM
    }

    key: [MAX_JOY_TYPE_NAME]WCHAR
    _ = jc_copy_lpcwstr(key[:], name)

    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    idx := jc_find_type_locked(key[:])
    if idx < 0 {
        rec := JoyConfig_Type_Record{name = key}
        rec.info.dwSize = size_of(DIJOYTYPEINFO)
        append(&g_jc_store.types, rec)
        idx = len(g_jc_store.types) - 1
    }

    dst := &g_jc_store.types[idx].info
    sz := pjti.dwSize
    all := flags == 0

    if all || (flags & DITC_REGHWSETTINGS) != 0 {
        dst.hws = pjti.hws
    }
    if all || (flags & DITC_CLSIDCONFIG) != 0 {
        dst.clsidConfig = pjti.clsidConfig
    }
    if all || (flags & DITC_DISPLAYNAME) != 0 {
        dst.wszDisplayName = pjti.wszDisplayName
        dst.wszDisplayName[len(dst.wszDisplayName) - 1] = 0
    }
    if all || (flags & DITC_CALLOUT) != 0 {
        dst.wszCallout = pjti.wszCallout
        dst.wszCallout[len(dst.wszCallout) - 1] = 0
    }
    if sz >= size_of(DIJOYTYPEINFO_DX6) {
        if all || (flags & DITC_HARDWAREID) != 0 {
            dst.wszHardwareId = pjti.wszHardwareId
            dst.wszHardwareId[len(dst.wszHardwareId) - 1] = 0
        }
        if all || (flags & DITC_FLAGS1) != 0 {
            dst.dwFlags1 = pjti.dwFlags1
        }
    }
    if sz >= size_of(DIJOYTYPEINFO) {
        if all || (flags & DITC_FLAGS2) != 0 {
            dst.dwFlags2 = pjti.dwFlags2
        }
        if all || (flags & DITC_MAPFILE) != 0 {
            dst.wszMapFile = pjti.wszMapFile
            dst.wszMapFile[len(dst.wszMapFile) - 1] = 0
        }
    }
    dst.dwSize = size_of(DIJOYTYPEINFO)

    if !jc_wchar_empty(new_name) {
        nkey: [MAX_JOY_TYPE_NAME]WCHAR
        _ = jc_copy_lpcwstr(nkey[:], new_name)
        other := jc_find_type_locked(nkey[:])
        if other >= 0 && other != idx {
            g_jc_store.types[other].info = g_jc_store.types[idx].info
            ordered_remove(&g_jc_store.types, idx)
        } else {
            g_jc_store.types[idx].name = nkey
        }
    }
    return DI_OK
}

jc_store_delete_type :: proc(name: LPCWSTR) -> HRESULT {
    if jc_wchar_empty(name) {
        return DIERR_INVALIDPARAM
    }
    key: [MAX_JOY_TYPE_NAME]WCHAR
    _ = jc_copy_lpcwstr(key[:], name)

    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    idx := jc_find_type_locked(key[:])
    if idx < 0 {
        return DIERR_NOTFOUND
    }
    ordered_remove(&g_jc_store.types, idx)
    return DI_OK
}

jc_store_get_config :: proc(idJoy: UINT, pjc: ^DIJOYCONFIG, flags: DWORD, pads: []b.Platform_Device_Desc) -> HRESULT {
    if pjc == nil {
        return E_POINTER
    }
    if pjc.dwSize < size_of(DIJOYCONFIG_DX5) {
        return DIERR_INVALIDPARAM
    }
    if idJoy >= MAX_JOY_CONFIG_SLOTS {
        return DIERR_NOMOREITEMS
    }

    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    src: DIJOYCONFIG
    if g_jc_store.slots[idJoy].valid {
        src = g_jc_store.slots[idJoy].cfg
    } else {
        if int(idJoy) >= len(pads) {
            return DIERR_NOMOREITEMS
        }
        pad := pads[idJoy]
        model_idx := u16(0)
        for i in 0 ..< int(idJoy) {
            if pads[i].model == pad.model {
                model_idx += 1
            }
        }
        src.dwSize = size_of(DIJOYCONFIG)
        src.guidInstance = gamepad_instance_guid(pad.model, model_idx)
        #partial switch pad.model {
        case .DualShock4:
            copy_utf16_name(src.wszType[:], "VID_054C&PID_09CC")
        case .DualSense:
            copy_utf16_name(src.wszType[:], "VID_054C&PID_0CE6")
        case:
            copy_utf16_name(src.wszType[:], "GENERIC_HID_GAMEPAD")
        }
        src.hwc.hws.dwFlags      = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
        src.hwc.hws.dwNumButtons = pad.num_buttons if pad.num_buttons > 0 else 14
        src.hwc.dwUsageSettings  = JOY_US_PRESENT
        src.hwc.dwType           = JOY_HW_CUSTOM
        src.dwGain               = 10000
    }

    sz := pjc.dwSize
    copy_sz := min(int(sz), size_of(DIJOYCONFIG))
    mem.zero(pjc, copy_sz)
    pjc.dwSize = sz

    all := flags == 0
    if all || (flags & DIJC_GUIDINSTANCE) != 0 {
        pjc.guidInstance = src.guidInstance
    }
    if all || (flags & DIJC_REGHWCONFIGTYPE) != 0 {
        pjc.hwc = src.hwc
        pjc.wszType = src.wszType
    }
    if all || (flags & DIJC_GAIN) != 0 {
        pjc.dwGain = src.dwGain
    }
    if all || (flags & DIJC_CALLOUT) != 0 {
        pjc.wszCallout = src.wszCallout
    }
    if sz >= size_of(DIJOYCONFIG) && (all || (flags & DIJC_WDMGAMEPORT) != 0) {
        pjc.guidGameport = src.guidGameport
    }
    return DI_OK
}

jc_store_set_config :: proc(idJoy: UINT, pjc: ^DIJOYCONFIG, flags: DWORD) -> HRESULT {
    if pjc == nil || pjc.dwSize < size_of(DIJOYCONFIG_DX5) || idJoy >= MAX_JOY_CONFIG_SLOTS {
        return DIERR_INVALIDPARAM
    }

    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    dst := &g_jc_store.slots[idJoy].cfg
    sz := pjc.dwSize
    all := flags == 0

    if all || (flags & DIJC_GUIDINSTANCE) != 0 {
        dst.guidInstance = pjc.guidInstance
    }
    if all || (flags & DIJC_REGHWCONFIGTYPE) != 0 {
        dst.hwc = pjc.hwc
        dst.wszType = pjc.wszType
        dst.wszType[len(dst.wszType) - 1] = 0
    }
    if all || (flags & DIJC_GAIN) != 0 {
        dst.dwGain = min(pjc.dwGain, 10000)
    }
    if all || (flags & DIJC_CALLOUT) != 0 {
        dst.wszCallout = pjc.wszCallout
        dst.wszCallout[len(dst.wszCallout) - 1] = 0
    }
    if sz >= size_of(DIJOYCONFIG) && (all || (flags & DIJC_WDMGAMEPORT) != 0) {
        dst.guidGameport = pjc.guidGameport
    }
    dst.dwSize = size_of(DIJOYCONFIG)
    g_jc_store.slots[idJoy].valid = true
    return DI_OK
}

jc_store_delete_config :: proc(idJoy: UINT) -> HRESULT {
    if idJoy >= MAX_JOY_CONFIG_SLOTS {
        return DIERR_INVALIDPARAM
    }
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()
    if !g_jc_store.slots[idJoy].valid {
        return DIERR_NOTFOUND
    }
    g_jc_store.slots[idJoy] = {}
    return DI_OK
}

jc_store_get_user_values :: proc(pjuv: ^DIJOYUSERVALUES, flags: DWORD) -> HRESULT {
    _ = flags
    if pjuv == nil {
        return E_POINTER
    }
    if pjuv.dwSize < size_of(DWORD) {
        return DIERR_INVALIDPARAM
    }
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    sz := pjuv.dwSize
    copy_sz := min(int(sz), size_of(DIJOYUSERVALUES))
    mem.zero(pjuv, copy_sz)
    mem.copy(pjuv, &g_jc_store.user_values, copy_sz)
    pjuv.dwSize = sz
    return DI_OK
}

jc_store_set_user_values :: proc(pjuv: ^DIJOYUSERVALUES, flags: DWORD) -> HRESULT {
    _ = flags
    if pjuv == nil {
        return E_POINTER
    }
    if pjuv.dwSize < size_of(DWORD) {
        return DIERR_INVALIDPARAM
    }
    sync.mutex_lock(&g_jc_store.mu)
    defer sync.mutex_unlock(&g_jc_store.mu)
    jc_ensure_init_locked()

    copy_sz := min(int(pjuv.dwSize), size_of(DIJOYUSERVALUES))
    mem.copy(&g_jc_store.user_values, pjuv, copy_sz)
    g_jc_store.user_values.dwSize = size_of(DIJOYUSERVALUES)
    return DI_OK
}

jc_store_add_new_hardware :: proc(hwnd: HWND, rguid: REFGUID) -> HRESULT {
    _ = rguid
    if b.platform_open_control_panel(hwnd) {
        return DI_OK
    }
    return S_FALSE
}

when ODIN_OS == .Windows {
    foreign import advapi32 "system:advapi32.lib"

    @(private="file")
    HKEY_CURRENT_USER :: HANDLE(~uintptr(0x7FFFFFFE)) // ((HKEY)(ULONG_PTR)(LONG)0x80000001)
    @(private="file")
    REG_OPTION_NON_VOLATILE :: DWORD(0)
    @(private="file")
    KEY_ALL_ACCESS_FALLBACK :: DWORD(0xF003F)
    @(private="file")
    WIN_ERROR_SUCCESS :: i32(0)

    @(default_calling_convention="stdcall")
    foreign advapi32 {
        RegCreateKeyExW :: proc(
            hKey:                 HANDLE,
            lpSubKey:             LPCWSTR,
            Reserved:             DWORD,
            lpClass:              LPCWSTR,
            dwOptions:            DWORD,
            samDesired:           DWORD,
            lpSecurityAttributes: LPVOID,
            phkResult:            ^HANDLE,
            lpdwDisposition:      ^DWORD,
        ) -> i32 ---
    }

    @(private="file")
    jc_win_append_ascii :: proc "contextless" (dst: []WCHAR, pos: ^int, s: string) {
        for i in 0 ..< len(s) {
            if pos^ >= len(dst) - 1 {
                break
            }
            dst[pos^] = WCHAR(s[i])
            pos^ += 1
        }
    }

    @(private="file")
    jc_win_append_wchar :: proc "contextless" (dst: []WCHAR, pos: ^int, s: LPCWSTR) {
        if s == nil {
            return
        }
        i := 0
        for s[i] != 0 && pos^ < len(dst) - 1 {
            dst[pos^] = s[i]
            pos^ += 1
            i += 1
        }
    }

    jc_store_open_type_key :: proc(name: LPCWSTR, sam: DWORD, phkey: ^HANDLE) -> HRESULT {
        if phkey == nil {
            return E_POINTER
        }
        phkey^ = nil
        if jc_wchar_empty(name) {
            return DIERR_INVALIDPARAM
        }
        subkey: [512]WCHAR
        pos := 0
        jc_win_append_ascii(subkey[:], &pos, "Software\\DirectFreeD\\dxinput\\JoyConfig\\Types\\")
        jc_win_append_wchar(subkey[:], &pos, name)
        subkey[pos] = 0
        access := sam if sam != 0 else KEY_ALL_ACCESS_FALLBACK
        disp: DWORD
        rc := RegCreateKeyExW(HKEY_CURRENT_USER, &subkey[0], 0, nil, REG_OPTION_NON_VOLATILE, access, nil, phkey, &disp)
        if rc != WIN_ERROR_SUCCESS || phkey^ == nil {
            return DIERR_GENERIC
        }
        return DI_OK
    }

    jc_store_open_app_status_key :: proc(phkey: ^HANDLE) -> HRESULT {
        if phkey == nil {
            return E_POINTER
        }
        phkey^ = nil
        subkey: [128]WCHAR
        pos := 0
        jc_win_append_ascii(subkey[:], &pos, "Software\\DirectFreeD\\dxinput\\JoyConfig\\AppStatus")
        subkey[pos] = 0
        disp: DWORD
        rc := RegCreateKeyExW(HKEY_CURRENT_USER, &subkey[0], 0, nil, REG_OPTION_NON_VOLATILE, KEY_ALL_ACCESS_FALLBACK, nil, phkey, &disp)
        if rc != WIN_ERROR_SUCCESS || phkey^ == nil {
            return DIERR_GENERIC
        }
        return DI_OK
    }
} else {
    jc_store_open_type_key :: proc(name: LPCWSTR, sam: DWORD, phkey: ^HANDLE) -> HRESULT {
        _ = sam
        if phkey == nil {
            return E_POINTER
        }
        phkey^ = nil
        if jc_wchar_empty(name) {
            return DIERR_INVALIDPARAM
        }
        sync.mutex_lock(&g_jc_store.mu)
        defer sync.mutex_unlock(&g_jc_store.mu)
        jc_ensure_init_locked()
        h := g_jc_store.next_synth_h
        g_jc_store.next_synth_h += 1
        phkey^ = HANDLE(h)
        return DI_OK
    }

    jc_store_open_app_status_key :: proc(phkey: ^HANDLE) -> HRESULT {
        if phkey == nil {
            return E_POINTER
        }
        phkey^ = HANDLE(uintptr(0x4A43_0001))
        return DI_OK
    }
}
