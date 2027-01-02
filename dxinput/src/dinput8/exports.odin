package dinput8

import "base:runtime"
import "core:sync"
import b "../backend"

// ============================================================================
// DLL Entry Point & Exports for ABI-compatible `dinput8.dll`
// ============================================================================

DLL_PROCESS_ATTACH :: DWORD(1)
DLL_PROCESS_DETACH :: DWORD(0)

@(export)
DllMain :: proc "stdcall" (hinstDLL: HINSTANCE, fdwReason: DWORD, lpvReserved: LPVOID) -> BOOL {
    if fdwReason == DLL_PROCESS_ATTACH {
        context = runtime.default_context()
        b.platform_debug_log("DllMain: PROCESS_ATTACH")
    } else if fdwReason == DLL_PROCESS_DETACH && lpvReserved == nil {
        context = runtime.default_context()
        xinput_shutdown()
    }
    return 1 // TRUE
}

@(private)
dbg_append_str :: proc "contextless" (dst: []u8, pos: ^int, s: string) {
    for i in 0 ..< len(s) {
        if pos^ >= len(dst) { return }
        dst[pos^] = s[i]
        pos^ += 1
    }
}

@(private)
dbg_append_hex32 :: proc "contextless" (dst: []u8, pos: ^int, v: u32) {
    hex := "0123456789ABCDEF"
    for i := 7; i >= 0; i -= 1 {
        if pos^ >= len(dst) { return }
        dst[pos^] = hex[(v >> u32(i * 4)) & 0xF]
        pos^ += 1
    }
}

@(private)
dbg_log_hex :: proc(label: string, v: u32) {
    buf: [160]u8
    pos := 0
    dbg_append_str(buf[:], &pos, label)
    dbg_append_str(buf[:], &pos, "0x")
    dbg_append_hex32(buf[:], &pos, v)
    b.platform_debug_log(string(buf[:pos]))
}

@(private)
dbg_log_hex2 :: proc(l1: string, v1: u32, l2: string, v2: u32) {
    buf: [192]u8
    pos := 0
    dbg_append_str(buf[:], &pos, l1)
    dbg_append_str(buf[:], &pos, "0x")
    dbg_append_hex32(buf[:], &pos, v1)
    dbg_append_str(buf[:], &pos, l2)
    dbg_append_str(buf[:], &pos, "0x")
    dbg_append_hex32(buf[:], &pos, v2)
    b.platform_debug_log(string(buf[:pos]))
}

@(export)
DirectInput8Create :: proc "stdcall" (
    hinst:     HINSTANCE,
    dwVersion: DWORD,
    riidltf:   REFIID,
    ppvOut:    ^LPVOID,
    punkOuter: ^IUnknown,
) -> HRESULT {
    context = runtime.default_context()
    {
        buf: [192]u8
        pos := 0
        dbg_append_str(buf[:], &pos, "DirectInput8Create ver=0x")
        dbg_append_hex32(buf[:], &pos, dwVersion)
        dbg_append_str(buf[:], &pos, " riid=")
        if riidltf != nil {
            dbg_append_str(buf[:], &pos, "0x")
            dbg_append_hex32(buf[:], &pos, riidltf.Data1)
        } else {
            dbg_append_str(buf[:], &pos, "nil")
        }
        dbg_append_str(buf[:], &pos, " outer=")
        dbg_append_str(buf[:], &pos, "non-nil" if punkOuter != nil else "nil")
        b.platform_debug_log(string(buf[:pos]))
    }

    if ppvOut == nil || riidltf == nil {
        b.platform_debug_log("DirectInput8Create -> E_POINTER")
        return E_POINTER
    }
    ppvOut^ = nil

    if punkOuter != nil {
        b.platform_debug_log("DirectInput8Create -> CLASS_E_NOAGGREGATION")
        return CLASS_E_NOAGGREGATION
    }
    if dwVersion != DIRECTINPUT_VERSION {
        b.platform_debug_log("DirectInput8Create -> DIERR_OLDDIRECTINPUTVERSION")
        return DIERR_OLDDIRECTINPUTVERSION
    }
    if riidltf^ == IID_IUnknown {
        ppvOut^ = &new_direct_input_8(dwVersion).iface_a
        b.platform_debug_log("DirectInput8Create -> DI_OK (IUnknown)")
        return DI_OK
    }
    if riidltf^ == IID_IDirectInput8A {
        ppvOut^ = &new_direct_input_8(dwVersion).iface_a
        b.platform_debug_log("DirectInput8Create -> DI_OK (A)")
        return DI_OK
    }
    if riidltf^ == IID_IDirectInput8W {
        ppvOut^ = &new_direct_input_8(dwVersion).iface_w
        b.platform_debug_log("DirectInput8Create -> DI_OK (W)")
        return DI_OK
    }
    b.platform_debug_log("DirectInput8Create -> E_NOINTERFACE")
    return E_NOINTERFACE
}

@(export)
DllCanUnloadNow :: proc "stdcall" () -> HRESULT {
    live  := sync.atomic_load(&g_live_objects)
    locks := sync.atomic_load(&g_server_locks)
    return S_OK if (live == 0 && locks == 0) else S_FALSE
}

@(export)
DllGetClassObject :: proc "stdcall" (rclsid: REFCLSID, riid: REFIID, ppv: ^LPVOID) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("DllGetClassObject called")
    if ppv == nil {
        return E_POINTER
    }
    ppv^ = nil
    if rclsid == nil || riid == nil {
        return E_INVALIDARG
    }
    if rclsid^ != CLSID_DirectInput8 {
        return CLASS_E_CLASSNOTAVAILABLE
    }
    if riid^ == IID_IUnknown || riid^ == IID_IClassFactory {
        ppv^ = new_class_factory()
        return S_OK
    }
    return E_NOINTERFACE
}

@(export)
DllRegisterServer :: proc "stdcall" () -> HRESULT {
    context = runtime.default_context()
    return HRESULT(b.platform_register_com_server())
}

@(export)
DllUnregisterServer :: proc "stdcall" () -> HRESULT {
    context = runtime.default_context()
    return HRESULT(b.platform_unregister_com_server())
}
