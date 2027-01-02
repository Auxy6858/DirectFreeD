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
DIERR_BETADIRECTINPUTVERSION :: HRESULT(-2147023743) // 0x80070481
DIERR_BADDRIVERVER          :: HRESULT(-2147024777) // 0x80070077
DIERR_INVALIDPARAM          :: E_INVALIDARG
DIERR_OUTOFMEMORY           :: E_OUTOFMEMORY
DIERR_UNSUPPORTED           :: E_NOTIMPL
DIERR_NOTINITIALIZED        :: HRESULT(-2147024875) // 0x80070015
DIERR_ALREADYINITIALIZED    :: HRESULT(-2147023649) // 0x800704DF
DIERR_DEVICENOTREG          :: HRESULT(-2147221164) // 0x80040154
DIERR_NOTACQUIRED           :: HRESULT(-2147024884) // 0x8007000C
DIERR_ACQUIRED              :: HRESULT(-2147024726) // 0x800700AA
DIERR_OTHERAPPHASPRIO       :: HRESULT(-2147024891) // 0x80070005
DIERR_READONLY              :: HRESULT(-2147024891) // 0x80070005
DIERR_HANDLEEXISTS          :: HRESULT(-2147024891) // 0x80070005
DIERR_INPUTLOST             :: HRESULT(-2147024866) // 0x8007001E
DIERR_OBJECTNOTFOUND        :: HRESULT(-2147024894) // 0x80070002
DIERR_INSUFFICIENTPRIVS     :: HRESULT(-2147220992) // 0x80040200
DIERR_DEVICEFULL            :: HRESULT(-2147220991) // 0x80040201
DIERR_MOREDATA              :: HRESULT(-2147220990) // 0x80040202
DIERR_NOTDOWNLOADED         :: HRESULT(-2147220989) // 0x80040203
DIERR_HASEFFECTS            :: HRESULT(-2147220988) // 0x80040204
DIERR_NOTEXCLUSIVEACQUIRED  :: HRESULT(-2147220987) // 0x80040205
DIERR_INCOMPLETEEFFECT      :: HRESULT(-2147220986) // 0x80040206
DIERR_NOTBUFFERED           :: HRESULT(-2147220985) // 0x80040207
DIERR_EFFECTPLAYING         :: HRESULT(-2147220984) // 0x80040208
DIERR_UNPLUGGED             :: HRESULT(-2147220983) // 0x80040209
DIERR_REPORTFULL            :: HRESULT(-2147220982) // 0x8004020A
DIERR_MAPFILEFAIL           :: HRESULT(-2147220981) // 0x8004020B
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

// Custom deterministic instance GUIDs for controllers
GUID_DualShock4     :: GUID{0x05C4054C, 0x0000, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x04}}
GUID_DualSense      :: GUID{0x0CE6054C, 0x0000, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x05}}
GUID_GenericGamepad :: GUID{0x0000BEEF, 0x0000, 0x11CF, {0xBF, 0xC7, 0x44, 0x45, 0x53, 0x54, 0x00, 0x99}}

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

// Force feedback effect GUIDs (all 12 standard DirectInput 8 effect types)
GUID_ConstantForce :: GUID{0x13541C20, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_RampForce     :: GUID{0x13541C21, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Square        :: GUID{0x13541C22, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Sine          :: GUID{0x13541C23, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Triangle      :: GUID{0x13541C24, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_SawtoothUp    :: GUID{0x13541C25, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_SawtoothDown  :: GUID{0x13541C26, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Spring        :: GUID{0x13541C27, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Damper        :: GUID{0x13541C28, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Inertia       :: GUID{0x13541C29, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_Friction      :: GUID{0x13541C2A, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}
GUID_CustomForce   :: GUID{0x13541C2B, 0x8E33, 0x11D0, {0x9A, 0xD0, 0x00, 0xA0, 0xC9, 0xA0, 0x6E, 0x35}}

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

DIEDFL_ALLDEVICES      :: DWORD(0x00000000)
DIEDFL_ATTACHEDONLY    :: DWORD(0x00000001)
DIEDFL_FORCEFEEDBACK   :: DWORD(0x00000100)
DIEDFL_INCLUDEALIASES  :: DWORD(0x00010000)
DIEDFL_INCLUDEPHANTOMS :: DWORD(0x00020000)
DIEDFL_INCLUDEHIDDEN   :: DWORD(0x00040000)

DIENUM_STOP     :: BOOL(0)
DIENUM_CONTINUE :: BOOL(1)

// Device capabilities flags
DIDC_ATTACHED         :: DWORD(0x00000001)
DIDC_POLLEDDEVICE     :: DWORD(0x00000002)
DIDC_EMULATED         :: DWORD(0x00000004)
DIDC_POLLEDDATAFORMAT :: DWORD(0x00000008)
DIDC_FORCEFEEDBACK    :: DWORD(0x00000100)
DIDC_FFATTACK         :: DWORD(0x00000200)
DIDC_FFFADE           :: DWORD(0x00000400)
DIDC_SATURATION       :: DWORD(0x00000800)
DIDC_POSNEGCOEFFICIENTS :: DWORD(0x00001000)
DIDC_POSNEGSATURATION :: DWORD(0x00002000)
DIDC_DEADBAND         :: DWORD(0x00004000)
DIDC_STARTDELAY       :: DWORD(0x00008000)

// Object instance flags (DIDFT_*)
DIDFT_ALL             :: DWORD(0x00000000)
DIDFT_RELAXIS         :: DWORD(0x00000001)
DIDFT_ABSAXIS         :: DWORD(0x00000002)
DIDFT_AXIS            :: DWORD(0x00000003)
DIDFT_PSHBUTTON       :: DWORD(0x00000004)
DIDFT_TGLBUTTON       :: DWORD(0x00000008)
DIDFT_BUTTON          :: DWORD(0x0000000C)
DIDFT_POV             :: DWORD(0x00000010)
DIDFT_COLLECTION      :: DWORD(0x00000040)
DIDFT_NODATA          :: DWORD(0x00000080)
DIDFT_FFACTUATOR      :: DWORD(0x01000000)
DIDFT_FFEFFECTTRIGGER :: DWORD(0x02000000)
DIDFT_VENDORDEFINED   :: DWORD(0x04000000)
DIDFT_ALIAS           :: DWORD(0x08000000)
DIDFT_OUTPUT          :: DWORD(0x10000000)
DIDFT_OPTIONAL        :: DWORD(0x80000000)

// Object instance info flags (DIDOI_*)
DIDOI_FFACTUATOR      :: DWORD(0x00000001)
DIDOI_FFEFFECTTRIGGER :: DWORD(0x00000002)
DIDOI_ASPECTPOSITION  :: DWORD(0x00000100)
DIDOI_ASPECTVELOCITY  :: DWORD(0x00000200)
DIDOI_ASPECTACCEL     :: DWORD(0x00000300)
DIDOI_ASPECTFORCE     :: DWORD(0x00000400)
DIDOI_ASPECTMASK      :: DWORD(0x00000F00)
DIDOI_POLLED          :: DWORD(0x00008000)
DIDOI_GUIDISUSAGE     :: DWORD(0x00010000)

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
DIGFFS_POWERON       :: DWORD(0x00000040)
DIGFFS_POWEROFF      :: DWORD(0x00000080)
DIGFFS_SAFETYSWITCHON :: DWORD(0x00000100)
DIGFFS_USERFFSWITCHON :: DWORD(0x00000400)
DIGFFS_DEVICELOST    :: DWORD(0x80000000)

// Property IDs (exact MAKEDIPROP(n) values from Microsoft dinput.h)
DIPROP_BUFFERSIZE         :: uintptr(1)
DIPROP_AXISMODE           :: uintptr(2)
DIPROP_GRANULARITY        :: uintptr(3)
DIPROP_RANGE              :: uintptr(4)
DIPROP_DEADZONE           :: uintptr(5)
DIPROP_SATURATION         :: uintptr(6)
DIPROP_FFGAIN             :: uintptr(7)
DIPROP_FFLOAD             :: uintptr(8)
DIPROP_AUTOCENTER         :: uintptr(9)
DIPROP_CALIBRATIONMODE    :: uintptr(10)
DIPROP_CALIBRATION        :: uintptr(11)
DIPROP_GUIDANDPATH        :: uintptr(12)
DIPROP_INSTANCENAME       :: uintptr(13)
DIPROP_PRODUCTNAME        :: uintptr(14)
DIPROP_JOYSTICKID         :: uintptr(15)
DIPROP_GETPORTDISPLAYNAME :: uintptr(16)
DIPROP_PHYSICALRANGE      :: uintptr(18)
DIPROP_LOGICALRANGE       :: uintptr(19)
DIPROP_KEYNAME            :: uintptr(20)
DIPROP_CPOINTS            :: uintptr(21)
DIPROP_APPDATA            :: uintptr(22)
DIPROP_SCANCODE           :: uintptr(23)
DIPROP_VIDPID             :: uintptr(24)
DIPROP_USERNAME           :: uintptr(25)
DIPROP_TYPENAME           :: uintptr(26)

DIPROPAUTOCENTER_OFF :: DWORD(0)
DIPROPAUTOCENTER_ON  :: DWORD(1)

DIPROPCALIBRATIONMODE_COOKED :: DWORD(0)
DIPROPCALIBRATIONMODE_RAW    :: DWORD(1)

MAXCPOINTSNUM :: 8

// Force feedback effect parameter flags & types (exact values from dinput.h)
DIEP_DURATION              :: DWORD(0x00000001)
DIEP_SAMPLEPERIOD          :: DWORD(0x00000002)
DIEP_GAIN                  :: DWORD(0x00000004)
DIEP_TRIGGERBUTTON         :: DWORD(0x00000008)
DIEP_TRIGGERREPEATINTERVAL :: DWORD(0x00000010)
DIEP_AXES                  :: DWORD(0x00000020)
DIEP_DIRECTION             :: DWORD(0x00000040)
DIEP_ENVELOPE              :: DWORD(0x00000080)
DIEP_TYPESPECIFICPARAMS    :: DWORD(0x00000100)
DIEP_STARTDELAY            :: DWORD(0x00000200)
DIEP_ALLPARAMS_DX5         :: DWORD(0x000001FF)
DIEP_ALLPARAMS             :: DWORD(0x000003FF)
DIEP_START                 :: DWORD(0x20000000)
DIEP_NORESTART             :: DWORD(0x40000000)
DIEP_NODOWNLOAD            :: DWORD(0x80000000)

DIEB_NOTRIGGER    :: DWORD(0xFFFFFFFF)
INFINITE_DURATION :: DWORD(0xFFFFFFFF)

DIES_SOLO       :: DWORD(0x00000001)
DIES_NODOWNLOAD :: DWORD(0x80000000)

DIEGES_PLAYING  :: DWORD(0x00000001)
DIEGES_EMULATED :: DWORD(0x00000002)

DIEFT_ALL                :: DWORD(0x00000000)
DIEFT_CONSTANTFORCE      :: DWORD(0x00000001)
DIEFT_RAMPFORCE          :: DWORD(0x00000002)
DIEFT_PERIODIC           :: DWORD(0x00000003)
DIEFT_CONDITION          :: DWORD(0x00000004)
DIEFT_CUSTOMFORCE        :: DWORD(0x00000005)
DIEFT_FFATTACK           :: DWORD(0x00000200)
DIEFT_FFFADE             :: DWORD(0x00000400)
DIEFT_SATURATION         :: DWORD(0x00000800)
DIEFT_POSNEGCOEFFICIENTS :: DWORD(0x00001000)
DIEFT_POSNEGSATURATION   :: DWORD(0x00002000)
DIEFT_DEADBAND           :: DWORD(0x00004000)
DIEFT_STARTDELAY         :: DWORD(0x00008000)

DIFEF_DEFAULT           :: DWORD(0x00000000)
DIFEF_INCLUDENONSTANDARD :: DWORD(0x00000001)
DIFEF_MODIFYIFNEEDED    :: DWORD(0x00000010)

// DIEFFECT coordinate system flags
DIEFF_OBJECTIDS     :: DWORD(0x00000001)
DIEFF_OBJECTOFFSETS :: DWORD(0x00000002)
DIEFF_CARTESIAN     :: DWORD(0x00000010)
DIEFF_POLAR         :: DWORD(0x00000020)
DIEFF_SPHERICAL     :: DWORD(0x00000040)

// Action Mapping flags & semantic constants
DIEDBSFL_ATTACHEDONLY       :: DWORD(0x00000000)
DIEDBSFL_THISUSER           :: DWORD(0x00000010)
DIEDBSFL_FORCEFEEDBACK      :: DIEDFL_FORCEFEEDBACK
DIEDBSFL_AVAILABLEDEVICES   :: DWORD(0x00001000)
DIEDBSFL_MULTIMICEKEYBOARDS :: DWORD(0x00002000)
DIEDBSFL_NONGAMINGDEVICES   :: DWORD(0x00004000)

DIDBAM_DEFAULT    :: DWORD(0x00000000)
DIDBAM_PRESERVE   :: DWORD(0x00000001)
DIDBAM_INITIALIZE :: DWORD(0x00000002)
DIDBAM_HWDEFAULTS :: DWORD(0x00000004)

DIDSAM_DEFAULT   :: DWORD(0x00000000)
DIDSAM_NOUSER    :: DWORD(0x00000001)
DIDSAM_FORCESAVE :: DWORD(0x00000002)

DIA_FORCEFEEDBACK :: DWORD(0x00000001)
DIA_APPMAPPED     :: DWORD(0x00000002)
DIA_APPNOMAP      :: DWORD(0x00000004)
DIA_NORANGE       :: DWORD(0x00000008)
DIA_APPFIXED      :: DWORD(0x00000010)

DIAH_UNMAPPED     :: DWORD(0x00000000)
DIAH_USERCONFIG   :: DWORD(0x00000001)
DIAH_APPREQUESTED :: DWORD(0x00000002)
DIAH_HWAPP        :: DWORD(0x00000004)
DIAH_HWDEFAULT    :: DWORD(0x00000008)
DIAH_DEFAULT      :: DWORD(0x00000020)
DIAH_ERROR        :: DWORD(0x80000000)

DIAXIS_ANY_X_1   :: DWORD(0xFF00C201)
DIAXIS_ANY_X_2   :: DWORD(0xFF00C202)
DIAXIS_ANY_Y_1   :: DWORD(0xFF014201)
DIAXIS_ANY_Y_2   :: DWORD(0xFF014202)
DIAXIS_ANY_Z_1   :: DWORD(0xFF01C201)
DIAXIS_ANY_Z_2   :: DWORD(0xFF01C202)
DIAXIS_ANY_R_1   :: DWORD(0xFF024201)
DIAXIS_ANY_R_2   :: DWORD(0xFF024202)
DIAXIS_ANY_U_1   :: DWORD(0xFF02C201)
DIAXIS_ANY_U_2   :: DWORD(0xFF02C202)
DIAXIS_ANY_V_1   :: DWORD(0xFF034201)
DIAXIS_ANY_V_2   :: DWORD(0xFF034202)
DIAXIS_ANY_1     :: DWORD(0xFF004201)
DIAXIS_ANY_2     :: DWORD(0xFF004202)
DIAXIS_ANY_3     :: DWORD(0xFF004203)
DIAXIS_ANY_4     :: DWORD(0xFF004204)
DIBUTTON_ANY :: #force_inline proc "contextless" (instance: u32) -> DWORD {
    return DWORD(0xFF004400 | (instance & 0xFF))
}
DIHATSWITCH_ANY  :: DWORD(0xFF004601)
DIPOV_ANY_1      :: DWORD(0xFF004601)
DIPOV_ANY_2      :: DWORD(0xFF004602)
DIPOV_ANY_3      :: DWORD(0xFF004603)
DIPOV_ANY_4      :: DWORD(0xFF004604)

DIKEYBOARD_BASE  :: DWORD(0x81000400)
DIMOUSE_BASE     :: DWORD(0x82000000)
DIMOUSE_XAXIS    :: DWORD(0x82000300)
DIMOUSE_YAXIS    :: DWORD(0x82000304)
DIMOUSE_WHEEL    :: DWORD(0x82000308)
DIMOUSE_BUTTON0  :: DWORD(0x8200040C)

DIDIFT_CONFIGURATION :: DWORD(0x00000001)
DIDIFT_OVERLAY       :: DWORD(0x00000002)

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
DIK_NUMPAD7     :: BYTE(0x47)
DIK_NUMPAD8     :: BYTE(0x48)
DIK_NUMPAD9     :: BYTE(0x49)
DIK_SUBTRACT    :: BYTE(0x4A)
DIK_NUMPAD4     :: BYTE(0x4B)
DIK_NUMPAD5     :: BYTE(0x4C)
DIK_NUMPAD6     :: BYTE(0x4D)
DIK_ADD         :: BYTE(0x4E)
DIK_NUMPAD1     :: BYTE(0x4F)
DIK_NUMPAD2     :: BYTE(0x50)
DIK_NUMPAD3     :: BYTE(0x51)
DIK_NUMPAD0     :: BYTE(0x52)
DIK_DECIMAL     :: BYTE(0x53)
DIK_PREVTRACK   :: BYTE(0x90)
DIK_NEXTTRACK   :: BYTE(0x99)
DIK_NUMPADENTER :: BYTE(0x9C)
DIK_MUTE        :: BYTE(0xA0)
DIK_PLAYPAUSE   :: BYTE(0xA2)
DIK_MEDIASTOP   :: BYTE(0xA4)
DIK_VOLUMEDOWN  :: BYTE(0xAE)
DIK_VOLUMEUP    :: BYTE(0xB0)
DIK_DIVIDE      :: BYTE(0xB5)
DIK_SYSRQ       :: BYTE(0xB7)
DIK_PAUSE       :: BYTE(0xC5)
DIK_LWIN        :: BYTE(0xDB)
DIK_RWIN        :: BYTE(0xDC)
DIK_APPS        :: BYTE(0xDD)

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

DIPROPPOINTER :: struct {
    diph:  DIPROPHEADER,
    uData: uintptr,
}

DIPROPCAL :: struct {
    diph:    DIPROPHEADER,
    lMin:    LONG,
    lCenter: LONG,
    lMax:    LONG,
}

CPOINT :: struct {
    lP:    LONG,
    dwLog: DWORD,
}

DIPROPCPOINTS :: struct {
    diph:         DIPROPHEADER,
    dwCPointsNum: DWORD,
    cp:           [MAXCPOINTSNUM]CPOINT,
}

DIRAMPFORCE :: struct {
    lStart: LONG,
    lEnd:   LONG,
}

DICONDITION :: struct {
    lOffset:              LONG,
    lPositiveCoefficient: LONG,
    lNegativeCoefficient: LONG,
    dwPositiveSaturation: DWORD,
    dwNegativeSaturation: DWORD,
    lDeadBand:            LONG,
}

DICUSTOMFORCE :: struct {
    cChannels:      DWORD,
    dwSamplePeriod: DWORD,
    cSamples:       DWORD,
    rglForceData:   [^]LONG,
}

DIENVELOPE :: struct {
    dwSize:        DWORD,
    dwAttackLevel: DWORD,
    dwAttackTime:  DWORD,
    dwFadeLevel:   DWORD,
    dwFadeTime:    DWORD,
}

DIEFFESCAPE :: struct {
    dwSize:       DWORD,
    dwCommand:    DWORD,
    lpvInBuffer:  LPVOID,
    cbInBuffer:   DWORD,
    lpvOutBuffer: LPVOID,
    cbOutBuffer:  DWORD,
}

DIFILEEFFECT :: struct {
    dwSize:         DWORD,
    GuidEffect:     GUID,
    lpDiEffect:     ^DIEFFECT,
    szFriendlyName: [MAX_PATH]u8,
}

DI_FILETIME :: struct {
    dwLowDateTime:  DWORD,
    dwHighDateTime: DWORD,
}

DI_POINT :: struct {
    x: LONG,
    y: LONG,
}

DI_RECT :: struct {
    left:   LONG,
    top:    LONG,
    right:  LONG,
    bottom: LONG,
}

DIACTIONA :: struct {
    uAppData:        uintptr,
    dwSemantic:      DWORD,
    dwFlags:         DWORD,
    lptszActionName: LPCSTR,
    guidInstance:    GUID,
    dwObjID:         DWORD,
    dwHow:           DWORD,
}

DIACTIONW :: struct {
    uAppData:        uintptr,
    dwSemantic:      DWORD,
    dwFlags:         DWORD,
    lptszActionName: LPCWSTR,
    guidInstance:    GUID,
    dwObjID:         DWORD,
    dwHow:           DWORD,
}

DIACTIONFORMATA :: struct {
    dwSize:       DWORD,
    dwActionSize: DWORD,
    dwDataSize:   DWORD,
    dwNumActions: DWORD,
    rgoAction:    [^]DIACTIONA,
    guidActionMap: GUID,
    dwGenre:      DWORD,
    dwBufferSize: DWORD,
    lAxisMin:     LONG,
    lAxisMax:     LONG,
    hInstString:  HINSTANCE,
    ftTimeStamp:  DI_FILETIME,
    dwCRC:        DWORD,
    tszActionMap: [MAX_PATH]u8,
}

DIACTIONFORMATW :: struct {
    dwSize:       DWORD,
    dwActionSize: DWORD,
    dwDataSize:   DWORD,
    dwNumActions: DWORD,
    rgoAction:    [^]DIACTIONW,
    guidActionMap: GUID,
    dwGenre:      DWORD,
    dwBufferSize: DWORD,
    lAxisMin:     LONG,
    lAxisMax:     LONG,
    hInstString:  HINSTANCE,
    ftTimeStamp:  DI_FILETIME,
    dwCRC:        DWORD,
    tszActionMap: [MAX_PATH]WCHAR,
}

DICOLORSET :: struct {
    dwSize:            DWORD,
    cTextFore:         DWORD,
    cTextHighlight:    DWORD,
    cCalloutLine:      DWORD,
    cCalloutHighlight: DWORD,
    cBorder:           DWORD,
    cControlFill:      DWORD,
    cHighlightFill:    DWORD,
    cAreaFill:         DWORD,
}

DICONFIGUREDEVICESPARAMSA :: struct {
    dwSize:         DWORD,
    dwcUsers:       DWORD,
    lptszUserNames: LPCSTR,
    dwcFormats:     DWORD,
    lprgFormats:    [^]DIACTIONFORMATA,
    hwnd:           HWND,
    dics:           DICOLORSET,
    lpUnkDDSTarget: ^IUnknown,
}

DICONFIGUREDEVICESPARAMSW :: struct {
    dwSize:         DWORD,
    dwcUsers:       DWORD,
    lptszUserNames: LPCWSTR,
    dwcFormats:     DWORD,
    lprgFormats:    [^]DIACTIONFORMATW,
    hwnd:           HWND,
    dics:           DICOLORSET,
    lpUnkDDSTarget: ^IUnknown,
}

DIDEVICEIMAGEINFOA :: struct {
    tszImagePath:   [MAX_PATH]u8,
    dwFlags:        DWORD,
    dwViewID:       DWORD,
    rcOverlay:      DI_RECT,
    dwObjID:        DWORD,
    dwcValidPts:    DWORD,
    rgptCalloutLine: [5]DI_POINT,
    rcCalloutRect:  DI_RECT,
    dwTextAlign:    DWORD,
}

DIDEVICEIMAGEINFOW :: struct {
    tszImagePath:   [MAX_PATH]WCHAR,
    dwFlags:        DWORD,
    dwViewID:       DWORD,
    rcOverlay:      DI_RECT,
    dwObjID:        DWORD,
    dwcValidPts:    DWORD,
    rgptCalloutLine: [5]DI_POINT,
    rcCalloutRect:  DI_RECT,
    dwTextAlign:    DWORD,
}

DIDEVICEIMAGEINFOHEADERA :: struct {
    dwSize:             DWORD,
    dwSizeImageInfo:    DWORD,
    dwcViews:           DWORD,
    dwcButtons:         DWORD,
    dwcAxes:            DWORD,
    dwcPOVs:            DWORD,
    dwBufferSize:       DWORD,
    dwBufferUsed:       DWORD,
    lprgImageInfoArray: [^]DIDEVICEIMAGEINFOA,
}

DIDEVICEIMAGEINFOHEADERW :: struct {
    dwSize:             DWORD,
    dwSizeImageInfo:    DWORD,
    dwcViews:           DWORD,
    dwcButtons:         DWORD,
    dwcAxes:            DWORD,
    dwcPOVs:            DWORD,
    dwBufferSize:       DWORD,
    dwBufferUsed:       DWORD,
    lprgImageInfoArray: [^]DIDEVICEIMAGEINFOW,
}

DIENUMEFFECTSINFILECALLBACK :: proc "stdcall" (lpDiFileEf: ^DIFILEEFFECT, pvRef: LPVOID) -> BOOL
DIENUMCREATEDEFFECTOBJECTSCALLBACK :: proc "stdcall" (peff: ^IDirectInputEffect, pvRef: LPVOID) -> BOOL
DIENUMDEVICESBYSEMANTICSCALLBACKA :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEA, lpdid: ^IDirectInputDevice8A, dwFlags: DWORD, dwRemaining: DWORD, pvRef: LPVOID) -> BOOL
DIENUMDEVICESBYSEMANTICSCALLBACKW :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEW, lpdid: ^IDirectInputDevice8W, dwFlags: DWORD, dwRemaining: DWORD, pvRef: LPVOID) -> BOOL
DICONFIGUREDEVICESCALLBACK :: proc "stdcall" (lpUnk: ^IUnknown, pvRef: LPVOID) -> BOOL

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

