package dinput8

// ============================================================================
// DirectInput 8 ABI types, GUIDs, constants, data formats, and C-layout structs.
// Matches Microsoft `dinput.h` layout for ABI-compatible `dinput8.dll`.
// ============================================================================

HRESULT   :: distinct i32
DWORD     :: u32
UINT      :: u32
LONG      :: i32
BOOL      :: i32
WORD      :: u16
BYTE      :: u8
WCHAR     :: u16
HWND      :: rawptr
HANDLE    :: rawptr
HINSTANCE :: rawptr
LPVOID    :: rawptr
LPCSTR    :: cstring
LPCWSTR   :: [^]WCHAR

DIRECTINPUT_VERSION :: DWORD(0x0800)
MAX_PATH            :: 260

// Standard HRESULTs
S_OK                      :: HRESULT(0x00000000)
S_FALSE                   :: HRESULT(0x00000001)
DI_OK                     :: S_OK
DI_NOTATTACHED            :: HRESULT(0x00000001)
DI_BUFFEROVERFLOW         :: HRESULT(0x00000001)
DI_PROPNOEFFECT           :: HRESULT(0x00000001)
DI_NOEFFECT               :: HRESULT(0x00000001)
DI_POLLEDDEVICE           :: HRESULT(0x00000002)

E_NOTIMPL                 :: HRESULT(-2147467263) // 0x80004001
E_NOINTERFACE             :: HRESULT(-2147467262) // 0x80004002
E_POINTER                 :: HRESULT(-2147467261) // 0x80004003
E_FAIL                    :: HRESULT(-2147467259) // 0x80004005
E_OUTOFMEMORY             :: HRESULT(-2147024882) // 0x8007000E
E_INVALIDARG              :: HRESULT(-2147024809) // 0x80070057
CLASS_E_NOAGGREGATION     :: HRESULT(-2147221232) // 0x80040110
CLASS_E_CLASSNOTAVAILABLE :: HRESULT(-2147221231) // 0x80040111

// DirectInput error codes
DIERR_OLDDIRECTINPUTVERSION :: HRESULT(-2147023746) // 0x8007047E
DIERR_INVALIDPARAM          :: E_INVALIDARG
DIERR_OUTOFMEMORY           :: E_OUTOFMEMORY
DIERR_UNSUPPORTED           :: E_NOTIMPL
DIERR_NOTINITIALIZED        :: HRESULT(-2147024875) // 0x80070015
DIERR_ALREADYINITIALIZED    :: HRESULT(-2147023649) // 0x800704DF
DIERR_DEVICENOTREG          :: HRESULT(-2147221164) // 0x80040154
DIERR_NOTACQUIRED           :: HRESULT(-2147024884) // 0x8007000C
DIERR_ACQUIRED              :: HRESULT(-2147024726) // 0x800700AA
DIERR_OTHERAPPHASPRIO       :: HRESULT(-2147024891) // 0x80070005
DIERR_INPUTLOST             :: HRESULT(-2147024866) // 0x8007001E
DIERR_OBJECTNOTFOUND        :: HRESULT(-2147024894) // 0x80070002
DIERR_DEVICEFULL            :: HRESULT(-2005532672)
DIERR_MOREDATA              :: HRESULT(-2005532671)
DIERR_NOTEXCLUSIVEACQUIRED  :: HRESULT(-2147024891)
DIERR_NOINTERFACE           :: E_NOINTERFACE
DIERR_GENERIC               :: E_FAIL

DI_SUCCEEDED :: #force_inline proc "contextless" (hr: HRESULT) -> bool {
    return hr >= 0
}

DI_FAILED :: #force_inline proc "contextless" (hr: HRESULT) -> bool {
    return hr < 0
}

// ============================================================================
// GUIDs (exact values from dinput.h / dxguid.lib)
// ============================================================================

GUID :: struct {
    Data1: u32,
    Data2: u16,
    Data3: u16,
    Data4: [8]u8,
}

REFGUID  :: ^GUID
REFIID   :: ^GUID
REFCLSID :: ^GUID

IID_IUnknown            :: GUID{0x00000000, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}
IID_IClassFactory       :: GUID{0x00000001, 0x0000, 0x0000, {0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46}}
CLSID_DirectInput8      :: GUID{0x25E609E4, 0xB259, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
IID_IDirectInput8A      :: GUID{0xBF798030, 0x483A, 0x4DA2, {0xAA, 0x99, 0x5D, 0x64, 0xED, 0x36, 0x97, 0x00}}
IID_IDirectInput8W      :: GUID{0xBF798031, 0x483A, 0x4DA2, {0xAA, 0x99, 0x5D, 0x64, 0xED, 0x36, 0x97, 0x00}}
IID_IDirectInputDevice8A :: GUID{0x54D41080, 0xDC15, 0x4833, {0xA4, 0x1B, 0x74, 0x8F, 0x73, 0xA3, 0x81, 0x79}}
IID_IDirectInputDevice8W :: GUID{0x54D41081, 0xDC15, 0x4833, {0xA4, 0x1B, 0x74, 0x8F, 0x73, 0xA3, 0x81, 0x79}}
IID_IDirectInputEffect   :: GUID{0xE7E1F7C0, 0x88D2, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}

// Predefined device instance GUIDs
GUID_SysMouse    :: GUID{0x6F1D2B60, 0xD5A0, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_SysKeyboard :: GUID{0x6F1D2B61, 0xD5A0, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}

// Custom deterministic instance GUIDs for Sony DualShock controllers
GUID_DualShock4  :: GUID{0x05C4054C, 0x0000, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x04}}
GUID_DualSense   :: GUID{0x0CE6054C, 0x0000, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x05}}

// Axis / object type GUIDs
GUID_XAxis   :: GUID{0xA36D02E0, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_YAxis   :: GUID{0xA36D02E1, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_ZAxis   :: GUID{0xA36D02E2, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_RxAxis  :: GUID{0xA36D02F4, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_RyAxis  :: GUID{0xA36D02F5, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_RzAxis  :: GUID{0xA36D02E3, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_Slider  :: GUID{0xA36D02E4, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_Button  :: GUID{0xA36D02F0, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_Key     :: GUID{0x55728220, 0xD33C, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}
GUID_POV     :: GUID{0xA36D02F2, 0xC9F3, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x00}}

// Force feedback effect GUIDs
GUID_ConstantForce :: GUID{0x13541C20, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Sine          :: GUID{0x13541C23, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}

// ============================================================================
// Device type / enumeration constants
// ============================================================================

DI8DEVCLASS_ALL      :: DWORD(0)
DI8DEVCLASS_DEVICE   :: DWORD(1)
DI8DEVCLASS_POINTER  :: DWORD(2)
DI8DEVCLASS_KEYBOARD :: DWORD(3)
DI8DEVCLASS_GAMECTRL :: DWORD(4)

DI8DEVTYPE_DEVICE    :: DWORD(0x11)
DI8DEVTYPE_MOUSE     :: DWORD(0x12)
DI8DEVTYPE_KEYBOARD  :: DWORD(0x13)
DI8DEVTYPE_JOYSTICK  :: DWORD(0x14)
DI8DEVTYPE_GAMEPAD   :: DWORD(0x15)

DI8DEVTYPEMOUSE_TRADITIONAL :: DWORD(2)
DI8DEVTYPEKEYBOARD_PCENH    :: DWORD(4)
DI8DEVTYPEGAMEPAD_STANDARD  :: DWORD(2)

DIEDFL_ALLDEVICES    :: DWORD(0x00000000)
DIEDFL_ATTACHEDONLY  :: DWORD(0x00000001)
DIEDFL_FORCEFEEDBACK :: DWORD(0x00000100)

DIENUM_STOP     :: BOOL(0)
DIENUM_CONTINUE :: BOOL(1)

// Device capabilities flags
DIDC_ATTACHED         :: DWORD(0x00000001)
DIDC_POLLEDDEVICE     :: DWORD(0x00000002)
DIDC_EMULATED         :: DWORD(0x00000004)
DIDC_POLLEDDATAFORMAT :: DWORD(0x00000008)
DIDC_FORCEFEEDBACK    :: DWORD(0x00000100)

// Object instance flags (DIDFT_*)
DIDFT_ALL        :: DWORD(0x00000000)
DIDFT_RELAXIS    :: DWORD(0x00000001)
DIDFT_ABSAXIS    :: DWORD(0x00000002)
DIDFT_AXIS       :: DWORD(0x00000003)
DIDFT_PSHBUTTON  :: DWORD(0x00000004)
DIDFT_TGLBUTTON  :: DWORD(0x00000008)
DIDFT_BUTTON     :: DWORD(0x0000000C)
DIDFT_POV        :: DWORD(0x00000010)
DIDFT_COLLECTION :: DWORD(0x00000040)
DIDFT_NODATA     :: DWORD(0x00000080)
DIDFT_OPTIONAL   :: DWORD(0x80000000)

DIDFT_MAKEINSTANCE :: #force_inline proc "contextless" (n: u32) -> DWORD {
    return DWORD((n & 0xFFFF) << 8)
}

DIDFT_GETTYPE :: #force_inline proc "contextless" (t: DWORD) -> DWORD {
    return t & 0xFF
}

DIDFT_GETINSTANCE :: #force_inline proc "contextless" (t: DWORD) -> DWORD {
    return (t >> 8) & 0xFFFF
}

DIDFT_ANYINSTANCE :: DWORD(0x00FFFF00)

DIDF_ABSAXIS :: DWORD(0x00000001)
DIDF_RELAXIS :: DWORD(0x00000002)

// Cooperative level flags
DISCL_EXCLUSIVE    :: DWORD(0x00000001)
DISCL_NONEXCLUSIVE :: DWORD(0x00000002)
DISCL_FOREGROUND   :: DWORD(0x00000004)
DISCL_BACKGROUND   :: DWORD(0x00000008)
DISCL_NOWINKEY     :: DWORD(0x00000010)

// GetDeviceData flags
DIGDD_PEEK :: DWORD(0x00000001)

// Force feedback commands
DISFFC_RESET           :: DWORD(0x00000001)
DISFFC_STOPALL         :: DWORD(0x00000002)
DISFFC_PAUSE           :: DWORD(0x00000004)
DISFFC_CONTINUE        :: DWORD(0x00000008)
DISFFC_SETACTUATORSON  :: DWORD(0x00000010)
DISFFC_SETACTUATORSOFF :: DWORD(0x00000020)

// Force feedback state flags
DIGFFS_EMPTY         :: DWORD(0x00000001)
DIGFFS_STOPPED       :: DWORD(0x00000002)
DIGFFS_PAUSED        :: DWORD(0x00000004)
DIGFFS_ACTUATORSON   :: DWORD(0x00000010)
DIGFFS_ACTUATORSOFF  :: DWORD(0x00000020)

// Property IDs (MAKEDIPROP(n) is a pointer-sized integer cast to REFGUID)
DIPROP_BUFFERSIZE    :: uintptr(1)
DIPROP_AXISMODE      :: uintptr(2)
DIPROP_GRANULARITY   :: uintptr(3)
DIPROP_RANGE         :: uintptr(4)
DIPROP_DEADZONE      :: uintptr(5)
DIPROP_SATURATION    :: uintptr(6)
DIPROP_FFGAIN        :: uintptr(7)
DIPROP_LOGICALRANGE  :: uintptr(10)
DIPROP_PHYSICALRANGE :: uintptr(11)
DIPROP_GUIDANDPATH   :: uintptr(12)
DIPROP_JOYSTICKID    :: uintptr(15)
DIPROP_INSTANCENAME  :: uintptr(20)
DIPROP_PRODUCTNAME   :: uintptr(21)
DIPROP_VIDPID        :: uintptr(24)

// Force feedback effect parameter flags & types
DIEP_GAIN               :: DWORD(0x00000004)
DIEP_TYPESPECIFICPARAMS :: DWORD(0x00000100)

DIEFT_CONSTANTFORCE :: DWORD(0x00000002)
DIEFT_PERIODIC      :: DWORD(0x00000003)

DIPH_DEVICE   :: DWORD(0)
DIPH_BYOFFSET :: DWORD(1)
DIPH_BYID     :: DWORD(2)
DIPH_BYUSAGE  :: DWORD(3)

DIPROPAXISMODE_ABS :: DWORD(0)
DIPROPAXISMODE_REL :: DWORD(1)

DIPROPRANGE_NOMIN :: LONG(-2147483648)
DIPROPRANGE_NOMAX :: LONG(2147483647)

// Standard DirectInput keyboard scancodes (PS/2 Set 1 / DIK_*)
DIK_ESCAPE      :: BYTE(0x01)
DIK_1           :: BYTE(0x02)
DIK_2           :: BYTE(0x03)
DIK_3           :: BYTE(0x04)
DIK_4           :: BYTE(0x05)
DIK_5           :: BYTE(0x06)
DIK_6           :: BYTE(0x07)
DIK_7           :: BYTE(0x08)
DIK_8           :: BYTE(0x09)
DIK_9           :: BYTE(0x0A)
DIK_0           :: BYTE(0x0B)
DIK_MINUS       :: BYTE(0x0C)
DIK_EQUALS      :: BYTE(0x0D)
DIK_BACK        :: BYTE(0x0E)
DIK_TAB         :: BYTE(0x0F)
DIK_Q           :: BYTE(0x10)
DIK_W           :: BYTE(0x11)
DIK_E           :: BYTE(0x12)
DIK_R           :: BYTE(0x13)
DIK_T           :: BYTE(0x14)
DIK_Y           :: BYTE(0x15)
DIK_U           :: BYTE(0x16)
DIK_I           :: BYTE(0x17)
DIK_O           :: BYTE(0x18)
DIK_P           :: BYTE(0x19)
DIK_LBRACKET    :: BYTE(0x1A)
DIK_RBRACKET    :: BYTE(0x1B)
DIK_RETURN      :: BYTE(0x1C)
DIK_LCONTROL    :: BYTE(0x1D)
DIK_A           :: BYTE(0x1E)
DIK_S           :: BYTE(0x1F)
DIK_D           :: BYTE(0x20)
DIK_F           :: BYTE(0x21)
DIK_G           :: BYTE(0x22)
DIK_H           :: BYTE(0x23)
DIK_J           :: BYTE(0x24)
DIK_K           :: BYTE(0x25)
DIK_L           :: BYTE(0x26)
DIK_SEMICOLON   :: BYTE(0x27)
DIK_APOSTROPHE  :: BYTE(0x28)
DIK_GRAVE       :: BYTE(0x29)
DIK_LSHIFT      :: BYTE(0x2A)
DIK_BACKSLASH   :: BYTE(0x2B)
DIK_Z           :: BYTE(0x2C)
DIK_X           :: BYTE(0x2D)
DIK_C           :: BYTE(0x2E)
DIK_V           :: BYTE(0x2F)
DIK_B           :: BYTE(0x30)
DIK_N           :: BYTE(0x31)
DIK_M           :: BYTE(0x32)
DIK_COMMA       :: BYTE(0x33)
DIK_PERIOD      :: BYTE(0x34)
DIK_SLASH       :: BYTE(0x35)
DIK_RSHIFT      :: BYTE(0x36)
DIK_MULTIPLY    :: BYTE(0x37)
DIK_LMENU       :: BYTE(0x38)
DIK_SPACE       :: BYTE(0x39)
DIK_CAPITAL     :: BYTE(0x3A)
DIK_F1          :: BYTE(0x3B)
DIK_F2          :: BYTE(0x3C)
DIK_F3          :: BYTE(0x3D)
DIK_F4          :: BYTE(0x3E)
DIK_F5          :: BYTE(0x3F)
DIK_F6          :: BYTE(0x40)
DIK_F7          :: BYTE(0x41)
DIK_F8          :: BYTE(0x42)
DIK_F9          :: BYTE(0x43)
DIK_F10         :: BYTE(0x44)
DIK_NUMLOCK     :: BYTE(0x45)
DIK_SCROLL      :: BYTE(0x46)
DIK_F11         :: BYTE(0x57)
DIK_F12         :: BYTE(0x58)
DIK_RCONTROL    :: BYTE(0x9D)
DIK_RMENU       :: BYTE(0xB8)
DIK_HOME        :: BYTE(0xC7)
DIK_UP          :: BYTE(0xC8)
DIK_PRIOR       :: BYTE(0xC9)
DIK_LEFT        :: BYTE(0xCB)
DIK_RIGHT       :: BYTE(0xCD)
DIK_END         :: BYTE(0xCF)
DIK_DOWN        :: BYTE(0xD0)
DIK_NEXT        :: BYTE(0xD1)
DIK_INSERT      :: BYTE(0xD2)
DIK_DELETE      :: BYTE(0xD3)

// ============================================================================
// ABI structs (matching dinput.h byte-for-byte on x86_64/x86)
// ============================================================================

DIDEVICEINSTANCEA :: struct {
    dwSize:          DWORD,
    guidInstance:    GUID,
    guidProduct:     GUID,
    dwDevType:       DWORD,
    tszInstanceName: [MAX_PATH]u8,
    tszProductName:  [MAX_PATH]u8,
    guidFFDriver:    GUID,
    wUsagePage:      WORD,
    wUsage:          WORD,
}

DIDEVICEINSTANCEW :: struct {
    dwSize:          DWORD,
    guidInstance:    GUID,
    guidProduct:     GUID,
    dwDevType:       DWORD,
    tszInstanceName: [MAX_PATH]WCHAR,
    tszProductName:  [MAX_PATH]WCHAR,
    guidFFDriver:    GUID,
    wUsagePage:      WORD,
    wUsage:          WORD,
}

DIDEVICEOBJECTINSTANCEA :: struct {
    dwSize:              DWORD,
    guidType:            GUID,
    dwOfs:               DWORD,
    dwType:              DWORD,
    dwFlags:             DWORD,
    tszName:             [MAX_PATH]u8,
    dwFFMaxForce:        DWORD,
    dwFFForceResolution: DWORD,
    wCollectionNumber:   WORD,
    wDesignatorIndex:    WORD,
    wUsagePage:          WORD,
    wUsage:              WORD,
    dwDimension:         DWORD,
    wExponent:           WORD,
    wReportId:           WORD,
}

DIDEVICEOBJECTINSTANCEW :: struct {
    dwSize:              DWORD,
    guidType:            GUID,
    dwOfs:               DWORD,
    dwType:              DWORD,
    dwFlags:             DWORD,
    tszName:             [MAX_PATH]WCHAR,
    dwFFMaxForce:        DWORD,
    dwFFForceResolution: DWORD,
    wCollectionNumber:   WORD,
    wDesignatorIndex:    WORD,
    wUsagePage:          WORD,
    wUsage:              WORD,
    dwDimension:         DWORD,
    wExponent:           WORD,
    wReportId:           WORD,
}

DIDEVCAPS :: struct {
    dwSize:                DWORD,
    dwFlags:               DWORD,
    dwDevType:             DWORD,
    dwAxes:                DWORD,
    dwButtons:             DWORD,
    dwPOVs:                DWORD,
    dwFFSamplePeriod:      DWORD,
    dwFFMinTimeResolution: DWORD,
    dwFirmwareRevision:    DWORD,
    dwHardwareRevision:    DWORD,
    dwFFDriverVersion:     DWORD,
}

DIOBJECTDATAFORMAT :: struct {
    pguid:   ^GUID,
    dwOfs:   DWORD,
    dwType:  DWORD,
    dwFlags: DWORD,
}

DIDATAFORMAT :: struct {
    dwSize:     DWORD,
    dwObjSize:  DWORD,
    dwFlags:    DWORD,
    dwDataSize: DWORD,
    dwNumObjs:  DWORD,
    rgodf:      [^]DIOBJECTDATAFORMAT,
}

DIDEVICEOBJECTDATA :: struct {
    dwOfs:       DWORD,
    dwData:      DWORD,
    dwTimeStamp: DWORD,
    dwSequence:  DWORD,
    uAppData:    uintptr,
}

DIPROPHEADER :: struct {
    dwSize:       DWORD,
    dwHeaderSize: DWORD,
    dwObj:        DWORD,
    dwHow:        DWORD,
}

DIPROPDWORD :: struct {
    diph:   DIPROPHEADER,
    dwData: DWORD,
}

DIPROPRANGE :: struct {
    diph: DIPROPHEADER,
    lMin: LONG,
    lMax: LONG,
}

DIPROPSTRING :: struct {
    diph: DIPROPHEADER,
    wsz:  [MAX_PATH]WCHAR,
}

DIPROPGUIDANDPATH :: struct {
    diph:      DIPROPHEADER,
    guidClass: GUID,
    wszPath:   [MAX_PATH]WCHAR,
}

DICONSTANTFORCE :: struct {
    lMagnitude: LONG,
}

DIPERIODIC :: struct {
    dwMagnitude: DWORD,
    lOffset:     LONG,
    dwPhase:     DWORD,
    dwPeriod:    DWORD,
}

DIEFFECT :: struct {
    dwSize:                  DWORD,
    dwFlags:                 DWORD,
    dwDuration:              DWORD,
    dwSamplePeriod:          DWORD,
    dwGain:                  DWORD,
    dwTriggerButton:         DWORD,
    dwTriggerRepeatInterval: DWORD,
    cAxes:                   DWORD,
    rgdwAxes:                [^]DWORD,
    rglDirection:            [^]LONG,
    lpEnvelope:              LPVOID,
    cbTypeSpecificParams:    DWORD,
    lpvTypeSpecificParams:   LPVOID,
    dwStartDelay:            DWORD,
}

DIMOUSESTATE :: struct {
    lX:         LONG,
    lY:         LONG,
    lZ:         LONG,
    rgbButtons: [4]BYTE,
}

DIMOUSESTATE2 :: struct {
    lX:         LONG,
    lY:         LONG,
    lZ:         LONG,
    rgbButtons: [8]BYTE,
}

DIJOYSTATE :: struct {
    lX:         LONG,
    lY:         LONG,
    lZ:         LONG,
    lRx:        LONG,
    lRy:        LONG,
    lRz:        LONG,
    rglSlider:  [2]LONG,
    rgdwPOV:    [4]DWORD,
    rgbButtons: [32]BYTE,
}

DIJOYSTATE2 :: struct {
    lX:          LONG,
    lY:          LONG,
    lZ:          LONG,
    lRx:         LONG,
    lRy:         LONG,
    lRz:         LONG,
    rglSlider:   [2]LONG,
    rgdwPOV:     [4]DWORD,
    rgbButtons:  [128]BYTE,
    lVX:         LONG,
    lVY:         LONG,
    lVZ:         LONG,
    lVRx:        LONG,
    lVRy:        LONG,
    lVRz:        LONG,
    rglVSlider:  [2]LONG,
    lAX:         LONG,
    lAY:         LONG,
    lAZ:         LONG,
    lARx:        LONG,
    lARy:        LONG,
    lARz:        LONG,
    rglASlider:  [2]LONG,
    lFX:         LONG,
    lFY:         LONG,
    lFZ:         LONG,
    lFRx:        LONG,
    lFRy:        LONG,
    lFRz:        LONG,
    rglFSlider:  [2]LONG,
}

DIEFFECTINFOA :: struct {
    dwSize:          DWORD,
    guid:            GUID,
    dwEffType:       DWORD,
    dwStaticParams:  DWORD,
    dwDynamicParams: DWORD,
    tszName:         [MAX_PATH]u8,
}

DIEFFECTINFOW :: struct {
    dwSize:          DWORD,
    guid:            GUID,
    dwEffType:       DWORD,
    dwStaticParams:  DWORD,
    dwDynamicParams: DWORD,
    tszName:         [MAX_PATH]WCHAR,
}

// Standard data formats (mirrors c_dfDIKeyboard / c_dfDIMouse / c_dfDIMouse2 / c_dfDIJoystick / c_dfDIJoystick2)
c_dfDIKeyboard := DIDATAFORMAT{
    dwSize     = size_of(DIDATAFORMAT),
    dwObjSize  = size_of(DIOBJECTDATAFORMAT),
    dwFlags    = DIDF_RELAXIS,
    dwDataSize = 256,
    dwNumObjs  = 0,
    rgodf      = nil,
}

c_dfDIMouse := DIDATAFORMAT{
    dwSize     = size_of(DIDATAFORMAT),
    dwObjSize  = size_of(DIOBJECTDATAFORMAT),
    dwFlags    = DIDF_RELAXIS,
    dwDataSize = size_of(DIMOUSESTATE),
    dwNumObjs  = 0,
    rgodf      = nil,
}

c_dfDIMouse2 := DIDATAFORMAT{
    dwSize     = size_of(DIDATAFORMAT),
    dwObjSize  = size_of(DIOBJECTDATAFORMAT),
    dwFlags    = DIDF_RELAXIS,
    dwDataSize = size_of(DIMOUSESTATE2),
    dwNumObjs  = 0,
    rgodf      = nil,
}

c_dfDIJoystick := DIDATAFORMAT{
    dwSize     = size_of(DIDATAFORMAT),
    dwObjSize  = size_of(DIOBJECTDATAFORMAT),
    dwFlags    = DIDF_ABSAXIS,
    dwDataSize = size_of(DIJOYSTATE),
    dwNumObjs  = 0,
    rgodf      = nil,
}

c_dfDIJoystick2 := DIDATAFORMAT{
    dwSize     = size_of(DIDATAFORMAT),
    dwObjSize  = size_of(DIOBJECTDATAFORMAT),
    dwFlags    = DIDF_ABSAXIS,
    dwDataSize = size_of(DIJOYSTATE2),
    dwNumObjs  = 0,
    rgodf      = nil,
}

// ============================================================================
// IDirectInputJoyConfig8 (`dinputd.h`) GUID, error codes, flags, and structs
// ============================================================================

DIERR_NOMOREITEMS :: HRESULT(-2147024637) // 0x80070103 (ERROR_NO_MORE_ITEMS)
DIERR_NOTFOUND    :: DIERR_OBJECTNOTFOUND // 0x80070002 (ERROR_FILE_NOT_FOUND)

IID_IDirectInputJoyConfig8 :: GUID{0xEB0D7DFA, 0x1990, 0x4F27, {0xB4, 0xD6, 0xED, 0xF2, 0xEE, 0xC4, 0xA4, 0x4C}}

// Joystick config flags
JOY_HW_CUSTOM      :: DWORD(1)
JOY_HWS_HASZ       :: DWORD(0x00000001)
JOY_HWS_HASPOV     :: DWORD(0x00000002)
JOY_HWS_ISGAMEPAD  :: DWORD(0x00000020)
JOY_HWS_HASR       :: DWORD(0x00080000)
JOY_US_PRESENT     :: DWORD(0x00000002)

DIJC_GUIDINSTANCE    :: DWORD(0x00000001)
DIJC_REGHWCONFIGTYPE :: DWORD(0x00000002)
DIJC_GAIN            :: DWORD(0x00000004)
DIJC_CALLOUT         :: DWORD(0x00000008)
DIJC_WDMGAMEPORT     :: DWORD(0x00000010)

DITC_REGHWSETTINGS :: DWORD(0x00000001)
DITC_CLSIDCONFIG   :: DWORD(0x00000002)
DITC_DISPLAYNAME   :: DWORD(0x00000004)
DITC_CALLOUT       :: DWORD(0x00000008)
DITC_HARDWAREID    :: DWORD(0x00000010)
DITC_FLAGS1        :: DWORD(0x00000020)
DITC_FLAGS2        :: DWORD(0x00000040)
DITC_MAPFILE       :: DWORD(0x00000080)

JOYPOS :: struct {
    dwX: DWORD,
    dwY: DWORD,
    dwZ: DWORD,
    dwR: DWORD,
    dwU: DWORD,
    dwV: DWORD,
}

JOYRANGE :: struct {
    jpMin:    JOYPOS,
    jpMax:    JOYPOS,
    jpCenter: JOYPOS,
}

JOYREGUSERVALUES :: struct {
    dwTimeOut:  DWORD,
    jrvRanges:  JOYRANGE,
    jpDeadZone: JOYPOS,
}

JOYREGHWSETTINGS :: struct {
    dwFlags:      DWORD,
    dwNumButtons: DWORD,
}

JOYREGHWVALUES :: struct {
    jrvHardware: JOYRANGE,
    dwPOVValues: [4]DWORD,
    dwCalFlags:  DWORD,
}

JOYREGHWCONFIG :: struct {
    hws:             JOYREGHWSETTINGS,
    dwUsageSettings: DWORD,
    hwv:             JOYREGHWVALUES,
    dwType:          DWORD,
    dwReserved:      DWORD,
}

DIJOYCONFIG_DX5 :: struct {
    dwSize:       DWORD,
    guidInstance: GUID,
    hwc:          JOYREGHWCONFIG,
    dwGain:       DWORD,
    wszType:      [256]WCHAR,
    wszCallout:   [256]WCHAR,
}

DIJOYCONFIG :: struct {
    dwSize:       DWORD,
    guidInstance: GUID,
    hwc:          JOYREGHWCONFIG,
    dwGain:       DWORD,
    wszType:      [256]WCHAR,
    wszCallout:   [256]WCHAR,
    guidGameport: GUID,
}

DIJOYTYPEINFO_DX5 :: struct {
    dwSize:         DWORD,
    hws:            JOYREGHWSETTINGS,
    clsidConfig:    GUID,
    wszDisplayName: [256]WCHAR,
    wszCallout:     [260]WCHAR,
}

DIJOYTYPEINFO_DX6 :: struct {
    dwSize:         DWORD,
    hws:            JOYREGHWSETTINGS,
    clsidConfig:    GUID,
    wszDisplayName: [256]WCHAR,
    wszCallout:     [260]WCHAR,
    wszHardwareId:  [256]WCHAR,
    dwFlags1:       DWORD,
}

DIJOYTYPEINFO :: struct {
    dwSize:         DWORD,
    hws:            JOYREGHWSETTINGS,
    clsidConfig:    GUID,
    wszDisplayName: [256]WCHAR,
    wszCallout:     [260]WCHAR,
    wszHardwareId:  [256]WCHAR,
    dwFlags1:       DWORD,
    dwFlags2:       DWORD,
    wszMapFile:     [256]WCHAR,
}

DIJOYUSERVALUES :: struct {
    dwSize:              DWORD,
    ruv:                 JOYREGUSERVALUES,
    wszGlobalDriver:     [256]WCHAR,
    wszGameportEmulator: [256]WCHAR,
}

