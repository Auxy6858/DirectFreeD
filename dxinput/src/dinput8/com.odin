package dinput8

// ============================================================================
// COM VTable definitions matching DirectInput 8 (`dinput.h`) slot-for-slot.
//
// Calling convention:
//   - On Windows x86, COM uses `stdcall`.
//   - On Windows x64, `stdcall` maps to the Microsoft x64 ABI.
// ============================================================================

IUnknown_VTable :: struct {
    QueryInterface: proc "stdcall" (this: ^IUnknown, riid: REFIID, ppvObject: ^LPVOID) -> HRESULT, // 0
    AddRef:         proc "stdcall" (this: ^IUnknown) -> DWORD,                                    // 1
    Release:        proc "stdcall" (this: ^IUnknown) -> DWORD,                                    // 2
}

IUnknown :: struct {
    lpVtbl: ^IUnknown_VTable,
}

// ----------------------------------------------------------------------------
// IClassFactory (5 vtable slots: 0..4)
// ----------------------------------------------------------------------------
IClassFactory_VTable :: struct {
    QueryInterface: proc "stdcall" (this: ^IClassFactory, riid: REFIID, ppvObject: ^LPVOID) -> HRESULT,               // 0
    AddRef:         proc "stdcall" (this: ^IClassFactory) -> DWORD,                                                   // 1
    Release:        proc "stdcall" (this: ^IClassFactory) -> DWORD,                                                   // 2
    CreateInstance: proc "stdcall" (this: ^IClassFactory, pUnkOuter: ^IUnknown, riid: REFIID, ppvObject: ^LPVOID) -> HRESULT, // 3
    LockServer:     proc "stdcall" (this: ^IClassFactory, fLock: BOOL) -> HRESULT,                                    // 4
}

IClassFactory :: struct {
    lpVtbl: ^IClassFactory_VTable,
}

DIENUMDEVICESCALLBACKA       :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEA, pvRef: LPVOID) -> BOOL
DIENUMDEVICESCALLBACKW       :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEW, pvRef: LPVOID) -> BOOL
DIENUMDEVICEOBJECTSCALLBACKA :: proc "stdcall" (lpddoi: ^DIDEVICEOBJECTINSTANCEA, pvRef: LPVOID) -> BOOL
DIENUMDEVICEOBJECTSCALLBACKW :: proc "stdcall" (lpddoi: ^DIDEVICEOBJECTINSTANCEW, pvRef: LPVOID) -> BOOL
DIENUMEFFECTSCALLBACKA       :: proc "stdcall" (pdei: ^DIEFFECTINFOA, pvRef: LPVOID) -> BOOL
DIENUMEFFECTSCALLBACKW       :: proc "stdcall" (pdei: ^DIEFFECTINFOW, pvRef: LPVOID) -> BOOL

// ----------------------------------------------------------------------------
// IDirectInput8A (11 vtable slots: 0..10)
// ----------------------------------------------------------------------------
IDirectInput8A_VTable :: struct {
    QueryInterface:         proc "stdcall" (this: ^IDirectInput8A, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,
    AddRef:                 proc "stdcall" (this: ^IDirectInput8A) -> DWORD,
    Release:                proc "stdcall" (this: ^IDirectInput8A) -> DWORD,
    CreateDevice:           proc "stdcall" (this: ^IDirectInput8A, rguid: REFGUID, lplpDirectInputDevice: ^^IDirectInputDevice8A, pUnkOuter: ^IUnknown) -> HRESULT,
    EnumDevices:            proc "stdcall" (this: ^IDirectInput8A, dwDevType: DWORD, lpCallback: DIENUMDEVICESCALLBACKA, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    GetDeviceStatus:        proc "stdcall" (this: ^IDirectInput8A, rguidInstance: REFGUID) -> HRESULT,
    RunControlPanel:        proc "stdcall" (this: ^IDirectInput8A, hwndOwner: HWND, dwFlags: DWORD) -> HRESULT,
    Initialize:             proc "stdcall" (this: ^IDirectInput8A, hinst: HINSTANCE, dwVersion: DWORD) -> HRESULT,
    FindDevice:             proc "stdcall" (this: ^IDirectInput8A, rguidClass: REFGUID, ptszName: LPCSTR, pguidInstance: ^GUID) -> HRESULT,
    EnumDevicesBySemantics: proc "stdcall" (this: ^IDirectInput8A, ptszUserName: LPCSTR, lpdiActionFormat: LPVOID, lpCallback: LPVOID, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    ConfigureDevices:       proc "stdcall" (this: ^IDirectInput8A, lpdiCallback: LPVOID, lpdiCDParams: LPVOID, dwFlags: DWORD, pvRefData: LPVOID) -> HRESULT,
}

IDirectInput8A :: struct {
    lpVtbl: ^IDirectInput8A_VTable,
}

// ----------------------------------------------------------------------------
// IDirectInput8W (11 vtable slots: 0..10)
// ----------------------------------------------------------------------------
IDirectInput8W_VTable :: struct {
    QueryInterface:         proc "stdcall" (this: ^IDirectInput8W, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,
    AddRef:                 proc "stdcall" (this: ^IDirectInput8W) -> DWORD,
    Release:                proc "stdcall" (this: ^IDirectInput8W) -> DWORD,
    CreateDevice:           proc "stdcall" (this: ^IDirectInput8W, rguid: REFGUID, lplpDirectInputDevice: ^^IDirectInputDevice8W, pUnkOuter: ^IUnknown) -> HRESULT,
    EnumDevices:            proc "stdcall" (this: ^IDirectInput8W, dwDevType: DWORD, lpCallback: DIENUMDEVICESCALLBACKW, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    GetDeviceStatus:        proc "stdcall" (this: ^IDirectInput8W, rguidInstance: REFGUID) -> HRESULT,
    RunControlPanel:        proc "stdcall" (this: ^IDirectInput8W, hwndOwner: HWND, dwFlags: DWORD) -> HRESULT,
    Initialize:             proc "stdcall" (this: ^IDirectInput8W, hinst: HINSTANCE, dwVersion: DWORD) -> HRESULT,
    FindDevice:             proc "stdcall" (this: ^IDirectInput8W, rguidClass: REFGUID, ptszName: LPCWSTR, pguidInstance: ^GUID) -> HRESULT,
    EnumDevicesBySemantics: proc "stdcall" (this: ^IDirectInput8W, ptszUserName: LPCWSTR, lpdiActionFormat: LPVOID, lpCallback: LPVOID, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    ConfigureDevices:       proc "stdcall" (this: ^IDirectInput8W, lpdiCallback: LPVOID, lpdiCDParams: LPVOID, dwFlags: DWORD, pvRefData: LPVOID) -> HRESULT,
}

IDirectInput8W :: struct {
    lpVtbl: ^IDirectInput8W_VTable,
}

// ----------------------------------------------------------------------------
// IDirectInputDevice8A (32 vtable slots: 0..31)
// ----------------------------------------------------------------------------
IDirectInputDevice8A_VTable :: struct {
    QueryInterface:           proc "stdcall" (this: ^IDirectInputDevice8A, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,
    AddRef:                   proc "stdcall" (this: ^IDirectInputDevice8A) -> DWORD,
    Release:                  proc "stdcall" (this: ^IDirectInputDevice8A) -> DWORD,
    GetCapabilities:          proc "stdcall" (this: ^IDirectInputDevice8A, lpDIDevCaps: ^DIDEVCAPS) -> HRESULT,
    EnumObjects:              proc "stdcall" (this: ^IDirectInputDevice8A, lpCallback: DIENUMDEVICEOBJECTSCALLBACKA, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    GetProperty:              proc "stdcall" (this: ^IDirectInputDevice8A, rguidProp: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT,
    SetProperty:              proc "stdcall" (this: ^IDirectInputDevice8A, rguidProp: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT,
    Acquire:                  proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT,
    Unacquire:                proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT,
    GetDeviceState:           proc "stdcall" (this: ^IDirectInputDevice8A, cbData: DWORD, lpvData: LPVOID) -> HRESULT,
    GetDeviceData:            proc "stdcall" (this: ^IDirectInputDevice8A, cbObjectData: DWORD, rgdod: [^]DIDEVICEOBJECTDATA, pdwInOut: ^DWORD, dwFlags: DWORD) -> HRESULT,
    SetDataFormat:            proc "stdcall" (this: ^IDirectInputDevice8A, lpdf: ^DIDATAFORMAT) -> HRESULT,
    SetEventNotification:     proc "stdcall" (this: ^IDirectInputDevice8A, hEvent: HANDLE) -> HRESULT,
    SetCooperativeLevel:      proc "stdcall" (this: ^IDirectInputDevice8A, hwnd: HWND, dwFlags: DWORD) -> HRESULT,
    GetObjectInfo:            proc "stdcall" (this: ^IDirectInputDevice8A, pdidoi: ^DIDEVICEOBJECTINSTANCEA, dwObj: DWORD, dwHow: DWORD) -> HRESULT,
    GetDeviceInfo:            proc "stdcall" (this: ^IDirectInputDevice8A, pdidi: ^DIDEVICEINSTANCEA) -> HRESULT,
    RunControlPanel:          proc "stdcall" (this: ^IDirectInputDevice8A, hwndOwner: HWND, dwFlags: DWORD) -> HRESULT,
    Initialize:               proc "stdcall" (this: ^IDirectInputDevice8A, hinst: HINSTANCE, dwVersion: DWORD, rguid: REFGUID) -> HRESULT,
    CreateEffect:             proc "stdcall" (this: ^IDirectInputDevice8A, rguid: REFGUID, lpeff: LPVOID, ppdeff: ^^IDirectInputEffect, punkOuter: ^IUnknown) -> HRESULT,
    EnumEffects:              proc "stdcall" (this: ^IDirectInputDevice8A, lpCallback: DIENUMEFFECTSCALLBACKA, pvRef: LPVOID, dwEffType: DWORD) -> HRESULT,
    GetEffectInfo:            proc "stdcall" (this: ^IDirectInputDevice8A, pdei: ^DIEFFECTINFOA, rguid: REFGUID) -> HRESULT,
    GetForceFeedbackState:    proc "stdcall" (this: ^IDirectInputDevice8A, pdwOut: ^DWORD) -> HRESULT,
    SendForceFeedbackCommand: proc "stdcall" (this: ^IDirectInputDevice8A, dwFlags: DWORD) -> HRESULT,
    EnumCreatedEffectObjects: proc "stdcall" (this: ^IDirectInputDevice8A, lpCallback: LPVOID, pvRef: LPVOID, fl: DWORD) -> HRESULT,
    Escape:                   proc "stdcall" (this: ^IDirectInputDevice8A, pesc: LPVOID) -> HRESULT,
    Poll:                     proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT,
    SendDeviceData:           proc "stdcall" (this: ^IDirectInputDevice8A, cbObjectData: DWORD, rgdod: LPVOID, pdwInOut: ^DWORD, fl: DWORD) -> HRESULT,
    EnumEffectsInFile:        proc "stdcall" (this: ^IDirectInputDevice8A, lpszFileName: LPCSTR, pec: LPVOID, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    WriteEffectToFile:        proc "stdcall" (this: ^IDirectInputDevice8A, lpszFileName: LPCSTR, dwEntries: DWORD, rgDiFileEft: LPVOID, dwFlags: DWORD) -> HRESULT,
    BuildActionMap:           proc "stdcall" (this: ^IDirectInputDevice8A, lpdiaf: LPVOID, lpszUserName: LPCSTR, dwFlags: DWORD) -> HRESULT,
    SetActionMap:             proc "stdcall" (this: ^IDirectInputDevice8A, lpdiActionFormat: LPVOID, lptszUserName: LPCSTR, dwFlags: DWORD) -> HRESULT,
    GetImageInfo:             proc "stdcall" (this: ^IDirectInputDevice8A, lpdiDevImageInfoHeader: LPVOID) -> HRESULT,
}

IDirectInputDevice8A :: struct {
    lpVtbl: ^IDirectInputDevice8A_VTable,
}

// ----------------------------------------------------------------------------
// IDirectInputDevice8W (32 vtable slots: 0..31)
// ----------------------------------------------------------------------------
IDirectInputDevice8W_VTable :: struct {
    QueryInterface:           proc "stdcall" (this: ^IDirectInputDevice8W, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,
    AddRef:                   proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD,
    Release:                  proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD,
    GetCapabilities:          proc "stdcall" (this: ^IDirectInputDevice8W, lpDIDevCaps: ^DIDEVCAPS) -> HRESULT,
    EnumObjects:              proc "stdcall" (this: ^IDirectInputDevice8W, lpCallback: DIENUMDEVICEOBJECTSCALLBACKW, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    GetProperty:              proc "stdcall" (this: ^IDirectInputDevice8W, rguidProp: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT,
    SetProperty:              proc "stdcall" (this: ^IDirectInputDevice8W, rguidProp: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT,
    Acquire:                  proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT,
    Unacquire:                proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT,
    GetDeviceState:           proc "stdcall" (this: ^IDirectInputDevice8W, cbData: DWORD, lpvData: LPVOID) -> HRESULT,
    GetDeviceData:            proc "stdcall" (this: ^IDirectInputDevice8W, cbObjectData: DWORD, rgdod: [^]DIDEVICEOBJECTDATA, pdwInOut: ^DWORD, dwFlags: DWORD) -> HRESULT,
    SetDataFormat:            proc "stdcall" (this: ^IDirectInputDevice8W, lpdf: ^DIDATAFORMAT) -> HRESULT,
    SetEventNotification:     proc "stdcall" (this: ^IDirectInputDevice8W, hEvent: HANDLE) -> HRESULT,
    SetCooperativeLevel:      proc "stdcall" (this: ^IDirectInputDevice8W, hwnd: HWND, dwFlags: DWORD) -> HRESULT,
    GetObjectInfo:            proc "stdcall" (this: ^IDirectInputDevice8W, pdidoi: ^DIDEVICEOBJECTINSTANCEW, dwObj: DWORD, dwHow: DWORD) -> HRESULT,
    GetDeviceInfo:            proc "stdcall" (this: ^IDirectInputDevice8W, pdidi: ^DIDEVICEINSTANCEW) -> HRESULT,
    RunControlPanel:          proc "stdcall" (this: ^IDirectInputDevice8W, hwndOwner: HWND, dwFlags: DWORD) -> HRESULT,
    Initialize:               proc "stdcall" (this: ^IDirectInputDevice8W, hinst: HINSTANCE, dwVersion: DWORD, rguid: REFGUID) -> HRESULT,
    CreateEffect:             proc "stdcall" (this: ^IDirectInputDevice8W, rguid: REFGUID, lpeff: LPVOID, ppdeff: ^^IDirectInputEffect, punkOuter: ^IUnknown) -> HRESULT,
    EnumEffects:              proc "stdcall" (this: ^IDirectInputDevice8W, lpCallback: DIENUMEFFECTSCALLBACKW, pvRef: LPVOID, dwEffType: DWORD) -> HRESULT,
    GetEffectInfo:            proc "stdcall" (this: ^IDirectInputDevice8W, pdei: ^DIEFFECTINFOW, rguid: REFGUID) -> HRESULT,
    GetForceFeedbackState:    proc "stdcall" (this: ^IDirectInputDevice8W, pdwOut: ^DWORD) -> HRESULT,
    SendForceFeedbackCommand: proc "stdcall" (this: ^IDirectInputDevice8W, dwFlags: DWORD) -> HRESULT,
    EnumCreatedEffectObjects: proc "stdcall" (this: ^IDirectInputDevice8W, lpCallback: LPVOID, pvRef: LPVOID, fl: DWORD) -> HRESULT,
    Escape:                   proc "stdcall" (this: ^IDirectInputDevice8W, pesc: LPVOID) -> HRESULT,
    Poll:                     proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT,
    SendDeviceData:           proc "stdcall" (this: ^IDirectInputDevice8W, cbObjectData: DWORD, rgdod: LPVOID, pdwInOut: ^DWORD, fl: DWORD) -> HRESULT,
    EnumEffectsInFile:        proc "stdcall" (this: ^IDirectInputDevice8W, lpszFileName: LPCWSTR, pec: LPVOID, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT,
    WriteEffectToFile:        proc "stdcall" (this: ^IDirectInputDevice8W, lpszFileName: LPCWSTR, dwEntries: DWORD, rgDiFileEft: LPVOID, dwFlags: DWORD) -> HRESULT,
    BuildActionMap:           proc "stdcall" (this: ^IDirectInputDevice8W, lpdiaf: LPVOID, lpszUserName: LPCWSTR, dwFlags: DWORD) -> HRESULT,
    SetActionMap:             proc "stdcall" (this: ^IDirectInputDevice8W, lpdiActionFormat: LPVOID, lptszUserName: LPCWSTR, dwFlags: DWORD) -> HRESULT,
    GetImageInfo:             proc "stdcall" (this: ^IDirectInputDevice8W, lpdiDevImageInfoHeader: LPVOID) -> HRESULT,
}

IDirectInputDevice8W :: struct {
    lpVtbl: ^IDirectInputDevice8W_VTable,
}

// ----------------------------------------------------------------------------
// IDirectInputEffect (13 vtable slots: 0..12)
// ----------------------------------------------------------------------------
IDirectInputEffect_VTable :: struct {
    QueryInterface:   proc "stdcall" (this: ^IDirectInputEffect, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,        // 0
    AddRef:           proc "stdcall" (this: ^IDirectInputEffect) -> DWORD,                                        // 1
    Release:          proc "stdcall" (this: ^IDirectInputEffect) -> DWORD,                                        // 2
    Initialize:       proc "stdcall" (this: ^IDirectInputEffect, hinst: HINSTANCE, dwVersion: DWORD, rguid: REFGUID) -> HRESULT, // 3
    GetEffectGuid:    proc "stdcall" (this: ^IDirectInputEffect, pguid: ^GUID) -> HRESULT,                        // 4
    GetParameters:    proc "stdcall" (this: ^IDirectInputEffect, peff: LPVOID, dwFlags: DWORD) -> HRESULT,        // 5
    SetParameters:    proc "stdcall" (this: ^IDirectInputEffect, peff: LPVOID, dwFlags: DWORD) -> HRESULT,        // 6
    Start:            proc "stdcall" (this: ^IDirectInputEffect, dwIterations: DWORD, dwFlags: DWORD) -> HRESULT, // 7
    Stop:             proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT,                                      // 8
    GetEffectStatus:  proc "stdcall" (this: ^IDirectInputEffect, pdwFlags: ^DWORD) -> HRESULT,                    // 9
    Download:         proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT,                                      // 10
    Unload:           proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT,                                      // 11
    Escape:           proc "stdcall" (this: ^IDirectInputEffect, pesc: LPVOID) -> HRESULT,                        // 12
}

IDirectInputEffect :: struct {
    lpVtbl: ^IDirectInputEffect_VTable,
}

// ----------------------------------------------------------------------------
// IDirectInputJoyConfig8 (19 vtable slots: 0..18, from `dinputd.h`)
// ----------------------------------------------------------------------------
LPDIJOYTYPECALLBACK :: proc "stdcall" (pwszType: LPCWSTR, pvRef: LPVOID) -> BOOL

IDirectInputJoyConfig8_VTable :: struct {
    QueryInterface:      proc "stdcall" (this: ^IDirectInputJoyConfig8, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT,                                    // 0
    AddRef:              proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD,                                                                     // 1
    Release:             proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD,                                                                     // 2
    Acquire:             proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT,                                                                   // 3
    Unacquire:           proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT,                                                                   // 4
    SetCooperativeLevel: proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, dwFlags: DWORD) -> HRESULT,                                       // 5
    SendNotify:          proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT,                                                                   // 6
    EnumTypes:           proc "stdcall" (this: ^IDirectInputJoyConfig8, cb: LPDIJOYTYPECALLBACK, pvRef: LPVOID) -> HRESULT,                           // 7
    GetTypeInfo:         proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD) -> HRESULT,          // 8
    SetTypeInfo:         proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD, pwszNewName: LPCWSTR) -> HRESULT, // 9
    DeleteType:          proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR) -> HRESULT,                                                // 10
    GetConfig:           proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT,                   // 11
    SetConfig:           proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT,                   // 12
    DeleteConfig:        proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT) -> HRESULT,                                                      // 13
    GetUserValues:       proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT,                           // 14
    SetUserValues:       proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT,                           // 15
    AddNewHardware:      proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, rguid: REFGUID) -> HRESULT,                                       // 16
    OpenTypeKey:         proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, sam: DWORD, phkey: ^HANDLE) -> HRESULT,                    // 17
    OpenAppStatusKey:    proc "stdcall" (this: ^IDirectInputJoyConfig8, phkey: ^HANDLE) -> HRESULT,                                                   // 18
}

IDirectInputJoyConfig8 :: struct {
    lpVtbl: ^IDirectInputJoyConfig8_VTable,
}

