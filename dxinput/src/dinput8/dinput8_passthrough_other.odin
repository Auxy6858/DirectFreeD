#+build !windows
package dinput8

// ============================================================================
// Real-system dinput8.dll passthrough stub for non-Windows targets
// ============================================================================

sys_di8_available :: proc() -> bool {
    return false
}

sys_di8_create_instance :: proc(hinst: HINSTANCE, dwVersion: DWORD, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT {
    return E_FAIL
}
