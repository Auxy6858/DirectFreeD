#+build windows
package dinput8

import "core:sync"
import win "core:sys/windows"

// ============================================================================
// Lazy real-system dinput8.dll passthrough (Windows)
//
// Loads Microsoft's real `dinput8.dll` strictly from the Windows System
// directory returned by GetSystemDirectoryW so a game-directory drop-in DLL
// can never recursively load itself. Used to delegate non-Sony DirectInput
// devices (racing wheels with vendor force feedback, flight sticks, HOTAS).
// ============================================================================

@(private)
PFN_DirectInput8Create :: #type proc "stdcall" (
    hinst:     HINSTANCE,
    dwVersion: DWORD,
    riidltf:   REFIID,
    ppvOut:    ^LPVOID,
    punkOuter: ^IUnknown,
) -> HRESULT

@(private)
g_sys_di8_mutex: sync.Mutex
@(private)
g_sys_di8_init_done: bool = false
@(private)
g_sys_di8_module: win.HMODULE
@(private)
g_sys_di8_create: PFN_DirectInput8Create

@(private)
sys_di8_ensure_init :: proc() {
    if sync.atomic_load(&g_sys_di8_init_done) {
        return
    }
    sync.mutex_lock(&g_sys_di8_mutex)
    defer sync.mutex_unlock(&g_sys_di8_mutex)

    if g_sys_di8_init_done {
        return
    }
    defer sync.atomic_store(&g_sys_di8_init_done, true)

    sys_buf: [MAX_PATH]win.WCHAR
    sys_len := win.GetSystemDirectoryW(raw_data(sys_buf[:]), u32(len(sys_buf)))
    if sys_len == 0 || sys_len >= u32(len(sys_buf)) {
        return
    }

    mod := xinput_sys_try_load_dll(sys_buf[:sys_len], "dinput8.dll")
    if mod == nil {
        return
    }
    g_sys_di8_module = mod
    g_sys_di8_create = cast(PFN_DirectInput8Create)win.GetProcAddress(mod, "DirectInput8Create")
}

sys_di8_available :: proc() -> bool {
    sys_di8_ensure_init()
    return g_sys_di8_create != nil
}

sys_di8_create_instance :: proc(hinst: HINSTANCE, dwVersion: DWORD, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT {
    sys_di8_ensure_init()
    if g_sys_di8_create == nil {
        return E_FAIL
    }
    return g_sys_di8_create(hinst, dwVersion, riid, ppvOut, nil)
}
