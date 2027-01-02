#+build windows
package dinput8

import "core:sync"
import win "core:sys/windows"

// ============================================================================
// Lazy real-system XInput passthrough (Windows)
//
// Loads Microsoft's real `xinput1_4.dll` (falling back to `xinput1_3.dll`)
// strictly from the Windows System directory returned by GetSystemDirectoryW
// so a game-directory drop-in DLL can never recursively load itself.
// Also resolves undocumented/extended ordinals (@100..@104, @108).
// ============================================================================

@(private)
PFN_XInputGetState :: #type proc "stdcall" (dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD
@(private)
PFN_XInputSetState :: #type proc "stdcall" (dwUserIndex: DWORD, pVibration: ^XINPUT_VIBRATION) -> DWORD
@(private)
PFN_XInputGetCapabilities :: #type proc "stdcall" (dwUserIndex: DWORD, dwFlags: DWORD, pCapabilities: ^XINPUT_CAPABILITIES) -> DWORD
@(private)
PFN_XInputGetBatteryInformation :: #type proc "stdcall" (dwUserIndex: DWORD, devType: BYTE, pBatteryInformation: ^XINPUT_BATTERY_INFORMATION) -> DWORD
@(private)
PFN_XInputGetKeystroke :: #type proc "stdcall" (dwUserIndex: DWORD, dwReserved: DWORD, pKeystroke: ^XINPUT_KEYSTROKE) -> DWORD
@(private)
PFN_XInputGetAudioDeviceIds :: #type proc "stdcall" (
    dwUserIndex:   DWORD,
    pRenderId:     [^]WCHAR,
    pRenderCount:  ^UINT,
    pCaptureId:    [^]WCHAR,
    pCaptureCount: ^UINT,
) -> DWORD
@(private)
PFN_XInputGetDSoundAudioDeviceGuids :: #type proc "stdcall" (dwUserIndex: DWORD, pDSoundRenderGuid: ^GUID, pDSoundCaptureGuid: ^GUID) -> DWORD
@(private)
PFN_XInputEnable :: #type proc "stdcall" (enable: BOOL)

// Undocumented / extended ordinals
@(private)
PFN_XInputGetStateEx :: #type proc "stdcall" (dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD
@(private)
PFN_XInputWaitForGuideButton :: #type proc "stdcall" (dwUserIndex: DWORD, dwFlag: DWORD, pUnKnown: LPVOID) -> DWORD
@(private)
PFN_XInputCancelGuideButtonWait :: #type proc "stdcall" (dwUserIndex: DWORD) -> DWORD
@(private)
PFN_XInputPowerOffController :: #type proc "stdcall" (dwUserIndex: DWORD) -> DWORD
@(private)
PFN_XInputGetBaseBusInformation :: #type proc "stdcall" (dwUserIndex: DWORD, pBusInfo: ^XINPUT_BUSINFO) -> DWORD
@(private)
PFN_XInputGetCapabilitiesEx :: #type proc "stdcall" (
    dwReserved:    DWORD,
    dwUserIndex:   DWORD,
    dwFlags:       DWORD,
    pCapabilities: ^XINPUT_CAPABILITIES_EX,
) -> DWORD

@(private)
XInput_Sys_API :: struct {
    module:                      win.HMODULE,
    get_state:                   PFN_XInputGetState,
    set_state:                   PFN_XInputSetState,
    get_capabilities:            PFN_XInputGetCapabilities,
    get_battery_information:     PFN_XInputGetBatteryInformation,
    get_keystroke:               PFN_XInputGetKeystroke,
    get_audio_device_ids:        PFN_XInputGetAudioDeviceIds,
    get_dsound_audio_guids:      PFN_XInputGetDSoundAudioDeviceGuids,
    enable:                      PFN_XInputEnable,
    get_state_ex:                PFN_XInputGetStateEx,
    wait_for_guide_button:       PFN_XInputWaitForGuideButton,
    cancel_guide_button_wait:    PFN_XInputCancelGuideButtonWait,
    power_off_controller:        PFN_XInputPowerOffController,
    get_base_bus_information:    PFN_XInputGetBaseBusInformation,
    get_capabilities_ex:         PFN_XInputGetCapabilitiesEx,
}

@(private)
g_xinput_sys_mutex: sync.Mutex
@(private)
g_xinput_sys_init_done: bool = false
@(private)
g_xinput_sys: XInput_Sys_API

@(private)
get_proc_by_ordinal :: proc(mod: win.HMODULE, ordinal: u16) -> rawptr {
    return win.GetProcAddress(mod, cstring(rawptr(uintptr(ordinal))))
}

@(private)
xinput_sys_try_load_dll :: proc(sys_dir: []win.WCHAR, dll_name: string) -> win.HMODULE {
    path_buf: [MAX_PATH + 32]win.WCHAR
    pos := 0
    for ch in sys_dir {
        if pos >= len(path_buf) - 1 {
            return nil
        }
        path_buf[pos] = ch
        pos += 1
    }
    if pos > 0 && path_buf[pos - 1] != '\\' && path_buf[pos - 1] != '/' {
        if pos >= len(path_buf) - 1 {
            return nil
        }
        path_buf[pos] = '\\'
        pos += 1
    }
    for i in 0 ..< len(dll_name) {
        if pos >= len(path_buf) - 1 {
            return nil
        }
        path_buf[pos] = win.WCHAR(dll_name[i])
        pos += 1
    }
    path_buf[pos] = 0
    return win.LoadLibraryW(win.LPCWSTR(raw_data(path_buf[:])))
}

@(private)
xinput_sys_ensure_init :: proc() {
    if sync.atomic_load(&g_xinput_sys_init_done) {
        return
    }
    sync.mutex_lock(&g_xinput_sys_mutex)
    defer sync.mutex_unlock(&g_xinput_sys_mutex)

    if g_xinput_sys_init_done {
        return
    }
    defer sync.atomic_store(&g_xinput_sys_init_done, true)

    sys_buf: [MAX_PATH]win.WCHAR
    sys_len := win.GetSystemDirectoryW(raw_data(sys_buf[:]), u32(len(sys_buf)))
    if sys_len == 0 || sys_len >= u32(len(sys_buf)) {
        return
    }
    sys_dir := sys_buf[:sys_len]

    mod := xinput_sys_try_load_dll(sys_dir, "xinput1_4.dll")
    if mod == nil {
        mod = xinput_sys_try_load_dll(sys_dir, "xinput1_3.dll")
    }
    if mod == nil {
        return
    }

    g_xinput_sys.module                  = mod
    g_xinput_sys.get_state               = cast(PFN_XInputGetState)win.GetProcAddress(mod, "XInputGetState")
    g_xinput_sys.set_state               = cast(PFN_XInputSetState)win.GetProcAddress(mod, "XInputSetState")
    g_xinput_sys.get_capabilities        = cast(PFN_XInputGetCapabilities)win.GetProcAddress(mod, "XInputGetCapabilities")
    g_xinput_sys.get_battery_information = cast(PFN_XInputGetBatteryInformation)win.GetProcAddress(mod, "XInputGetBatteryInformation")
    g_xinput_sys.get_keystroke           = cast(PFN_XInputGetKeystroke)win.GetProcAddress(mod, "XInputGetKeystroke")
    g_xinput_sys.get_audio_device_ids    = cast(PFN_XInputGetAudioDeviceIds)win.GetProcAddress(mod, "XInputGetAudioDeviceIds")
    g_xinput_sys.get_dsound_audio_guids  = cast(PFN_XInputGetDSoundAudioDeviceGuids)win.GetProcAddress(mod, "XInputGetDSoundAudioDeviceGuids")
    g_xinput_sys.enable                  = cast(PFN_XInputEnable)win.GetProcAddress(mod, "XInputEnable")

    // Resolve undocumented / extended ordinals from real system XInput.
    g_xinput_sys.get_state_ex             = cast(PFN_XInputGetStateEx)get_proc_by_ordinal(mod, 100)
    g_xinput_sys.wait_for_guide_button    = cast(PFN_XInputWaitForGuideButton)get_proc_by_ordinal(mod, 101)
    g_xinput_sys.cancel_guide_button_wait = cast(PFN_XInputCancelGuideButtonWait)get_proc_by_ordinal(mod, 102)
    g_xinput_sys.power_off_controller     = cast(PFN_XInputPowerOffController)get_proc_by_ordinal(mod, 103)
    g_xinput_sys.get_base_bus_information = cast(PFN_XInputGetBaseBusInformation)get_proc_by_ordinal(mod, 104)
    g_xinput_sys.get_capabilities_ex      = cast(PFN_XInputGetCapabilitiesEx)get_proc_by_ordinal(mod, 108)

    // If xinput1_4 didn't have XInputGetDSoundAudioDeviceGuids, try xinput1_3 for it.
    if g_xinput_sys.get_dsound_audio_guids == nil {
        if mod13 := xinput_sys_try_load_dll(sys_dir, "xinput1_3.dll"); mod13 != nil {
            g_xinput_sys.get_dsound_audio_guids = cast(PFN_XInputGetDSoundAudioDeviceGuids)win.GetProcAddress(mod13, "XInputGetDSoundAudioDeviceGuids")
        }
    }
}

xinput_sys_available :: proc() -> bool {
    xinput_sys_ensure_init()
    return g_xinput_sys.module != nil && g_xinput_sys.get_state != nil
}

xinput_sys_get_state :: proc(dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_state == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_state(dwUserIndex, pState)
}

xinput_sys_get_state_ex :: proc(dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_state_ex != nil {
        return g_xinput_sys.get_state_ex(dwUserIndex, pState)
    }
    if g_xinput_sys.get_state != nil {
        return g_xinput_sys.get_state(dwUserIndex, pState)
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_set_state :: proc(dwUserIndex: DWORD, pVibration: ^XINPUT_VIBRATION) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.set_state == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.set_state(dwUserIndex, pVibration)
}

xinput_sys_get_capabilities :: proc(dwUserIndex: DWORD, dwFlags: DWORD, pCapabilities: ^XINPUT_CAPABILITIES) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_capabilities == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_capabilities(dwUserIndex, dwFlags, pCapabilities)
}

xinput_sys_get_capabilities_ex :: proc(
    dwReserved:    DWORD,
    dwUserIndex:   DWORD,
    dwFlags:       DWORD,
    pCapabilities: ^XINPUT_CAPABILITIES_EX,
) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_capabilities_ex != nil {
        return g_xinput_sys.get_capabilities_ex(dwReserved, dwUserIndex, dwFlags, pCapabilities)
    }
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_battery_info :: proc(dwUserIndex: DWORD, devType: BYTE, pBatteryInformation: ^XINPUT_BATTERY_INFORMATION) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_battery_information == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_battery_information(dwUserIndex, devType, pBatteryInformation)
}

xinput_sys_get_keystroke :: proc(dwUserIndex: DWORD, dwReserved: DWORD, pKeystroke: ^XINPUT_KEYSTROKE) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_keystroke == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_keystroke(dwUserIndex, dwReserved, pKeystroke)
}

xinput_sys_get_audio_device_ids :: proc(
    dwUserIndex:   DWORD,
    pRenderId:     [^]WCHAR,
    pRenderCount:  ^UINT,
    pCaptureId:    [^]WCHAR,
    pCaptureCount: ^UINT,
) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_audio_device_ids == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_audio_device_ids(dwUserIndex, pRenderId, pRenderCount, pCaptureId, pCaptureCount)
}

xinput_sys_get_dsound_audio_guids :: proc(dwUserIndex: DWORD, pDSoundRenderGuid: ^GUID, pDSoundCaptureGuid: ^GUID) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_dsound_audio_guids == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_dsound_audio_guids(dwUserIndex, pDSoundRenderGuid, pDSoundCaptureGuid)
}

xinput_sys_wait_for_guide_button :: proc(dwUserIndex: DWORD, dwFlag: DWORD, pUnKnown: LPVOID) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.wait_for_guide_button == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.wait_for_guide_button(dwUserIndex, dwFlag, pUnKnown)
}

xinput_sys_cancel_guide_button_wait :: proc(dwUserIndex: DWORD) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.cancel_guide_button_wait == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.cancel_guide_button_wait(dwUserIndex)
}

xinput_sys_power_off_controller :: proc(dwUserIndex: DWORD) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.power_off_controller == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.power_off_controller(dwUserIndex)
}

xinput_sys_get_base_bus_information :: proc(dwUserIndex: DWORD, pBusInfo: ^XINPUT_BUSINFO) -> DWORD {
    xinput_sys_ensure_init()
    if g_xinput_sys.get_base_bus_information == nil {
        return ERROR_DEVICE_NOT_CONNECTED
    }
    return g_xinput_sys.get_base_bus_information(dwUserIndex, pBusInfo)
}

xinput_sys_enable :: proc(enable: BOOL) {
    xinput_sys_ensure_init()
    if g_xinput_sys.enable == nil {
        return
    }
    g_xinput_sys.enable(enable)
}
