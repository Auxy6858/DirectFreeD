#+build !windows
package dinput8

// ============================================================================
// Non-Windows no-op stubs for system XInput passthrough.
// ============================================================================

xinput_sys_available :: proc() -> bool {
    return false
}

xinput_sys_get_state :: proc(dwUserIndex: DWORD, pState: ^XINPUT_STATE) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_set_state :: proc(dwUserIndex: DWORD, pVibration: ^XINPUT_VIBRATION) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_capabilities :: proc(dwUserIndex: DWORD, dwFlags: DWORD, pCapabilities: ^XINPUT_CAPABILITIES) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_battery_info :: proc(dwUserIndex: DWORD, devType: BYTE, pBatteryInformation: ^XINPUT_BATTERY_INFORMATION) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_keystroke :: proc(dwUserIndex: DWORD, dwReserved: DWORD, pKeystroke: ^XINPUT_KEYSTROKE) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_audio_device_ids :: proc(
    dwUserIndex:   DWORD,
    pRenderId:     [^]WCHAR,
    pRenderCount:  ^UINT,
    pCaptureId:    [^]WCHAR,
    pCaptureCount: ^UINT,
) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_get_dsound_audio_guids :: proc(dwUserIndex: DWORD, pDSoundRenderGuid: ^GUID, pDSoundCaptureGuid: ^GUID) -> DWORD {
    return ERROR_DEVICE_NOT_CONNECTED
}

xinput_sys_enable :: proc(enable: BOOL) {
}
