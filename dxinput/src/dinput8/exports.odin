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

@(export)
DirectInput8Create :: proc "stdcall" (
    hinst:     HINSTANCE,
    dwVersion: DWORD,
    riidltf:   REFIID,
    ppvOut:    ^LPVOID,
    punkOuter: ^IUnknown,
) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("DirectInput8Create called")
    if ppvOut == nil || riidltf == nil {
        return E_POINTER
    }
    ppvOut^ = nil

    if punkOuter != nil {
        return CLASS_E_NOAGGREGATION
    }
    if dwVersion != DIRECTINPUT_VERSION {
        return DIERR_OLDDIRECTINPUTVERSION
    }
    if riidltf^ == IID_IDirectInput8A {
        ppvOut^ = &new_direct_input_8(dwVersion).iface_a
        return DI_OK
    }
    if riidltf^ == IID_IDirectInput8W {
        ppvOut^ = &new_direct_input_8(dwVersion).iface_w
        return DI_OK
    }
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
    return S_OK
}

@(export)
DllUnregisterServer :: proc "stdcall" () -> HRESULT {
    return S_OK
}
