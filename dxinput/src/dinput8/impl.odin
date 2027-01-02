package dinput8

import "base:runtime"
import "core:mem"
import "core:strings"
import "core:sync"
import b "../backend"

// ============================================================================
// Private COM object implementations (thread-safe atomic refcounting + locking)
// ============================================================================

@(private)
DEFAULT_BUFFER_SIZE :: DWORD(0)
@(private)
DEFAULT_RANGE_MIN :: LONG(0)
@(private)
DEFAULT_RANGE_MAX :: LONG(65535)
@(private)
DEFAULT_DEADZONE :: DWORD(0)
@(private)
DEFAULT_SATURATION :: DWORD(10000)
@(private)
DIGDD_FLUSH_ALL :: DWORD(0xFFFFFFFF)

@(private)
DirectInput8_Impl :: struct {
    iface_a:        IDirectInput8A,
    iface_w:        IDirectInput8W,
    iface_jc:       IDirectInputJoyConfig8,
    lock:           sync.Mutex,
    ref_count:      i32,
    initialized:    bool,
    version:        DWORD,
    hinst:          HINSTANCE,
    sys_di8_a:      ^IDirectInput8A,
    sys_di8_w:      ^IDirectInput8W,
    sys_init_tried: bool,
}

@(private)
di8_from_a :: #force_inline proc "contextless" (p: ^IDirectInput8A) -> ^DirectInput8_Impl {
    return cast(^DirectInput8_Impl)p
}

@(private)
di8_from_w :: #force_inline proc "contextless" (p: ^IDirectInput8W) -> ^DirectInput8_Impl {
    return cast(^DirectInput8_Impl)(uintptr(p) - offset_of(DirectInput8_Impl, iface_w))
}

@(private)
di8_from_jc :: #force_inline proc "contextless" (p: ^IDirectInputJoyConfig8) -> ^DirectInput8_Impl {
    return cast(^DirectInput8_Impl)(uintptr(p) - offset_of(DirectInput8_Impl, iface_jc))
}

@(private)
DirectInputDevice8_Impl :: struct {
    iface_a:          IDirectInputDevice8A,
    iface_w:          IDirectInputDevice8W,
    lock:             sync.Mutex,
    ref_count:        i32,
    parent:           ^DirectInput8_Impl,
    guid:             GUID,
    kind:             b.Device_Kind,
    ds_model:         b.Controller_Model,
    vid:              u16,
    pid:              u16,
    joystick_id:      DWORD,
    device_path:      string,
    plat_handle:      b.Platform_Device_Handle,
    num_axes:         u32,
    num_buttons:      u32,
    num_povs:         u32,
    has_ff:           bool,

    acquired:         bool,
    coop_flags:       DWORD,
    hwnd:             HWND,
    event_handle:     HANDLE,
    data_format:      Compiled_Data_Format,
    props:            Device_Properties,
    ff:               FF_Engine,
    sequence:         DWORD,
    buffer_overflow:  bool,

    kbd_state:        b.Raw_Keyboard_State,
    mouse_state:      b.Raw_Mouse_State,
    ds_state:         b.DualShock_State,
    prev_poll_ds:     b.DualShock_State,
    has_prev_poll_ds: bool,
    events:           [dynamic]DIDEVICEOBJECTDATA,
}

@(private)
dev8_from_a :: #force_inline proc "contextless" (p: ^IDirectInputDevice8A) -> ^DirectInputDevice8_Impl {
    return cast(^DirectInputDevice8_Impl)p
}

@(private)
dev8_from_w :: #force_inline proc "contextless" (p: ^IDirectInputDevice8W) -> ^DirectInputDevice8_Impl {
    return cast(^DirectInputDevice8_Impl)(uintptr(p) - offset_of(DirectInputDevice8_Impl, iface_w))
}

@(private)
DirectInputEffect_Impl :: struct {
    iface:     IDirectInputEffect,
    ref_count: i32,
    device:    ^DirectInputDevice8_Impl,
    state:     FF_Playback_State,
}

@(private)
ClassFactory_Impl :: struct {
    iface:     IClassFactory,
    ref_count: i32,
}

// ============================================================================
// String & device metadata helpers
// ============================================================================

@(private)
copy_ascii_name :: proc "contextless" (dst: []u8, src: string) {
    n := min(len(src), len(dst)-1)
    for i in 0 ..< n {
        dst[i] = src[i]
    }
    if len(dst) > 0 {
        dst[n] = 0
    }
}

@(private)
copy_utf16_name :: proc "contextless" (dst: []WCHAR, src: string) {
    n := min(len(src), len(dst)-1)
    for i in 0 ..< n {
        dst[i] = WCHAR(src[i])
    }
    if len(dst) > 0 {
        dst[n] = 0
    }
}

@(private)
ascii_eq_ci :: proc "contextless" (a: string, b_str: string) -> bool {
    if len(a) != len(b_str) {
        return false
    }
    for i in 0 ..< len(a) {
        ca := a[i]
        cb := b_str[i]
        if ca >= 'A' && ca <= 'Z' { ca += 32 }
        if cb >= 'A' && cb <= 'Z' { cb += 32 }
        if ca != cb { return false }
    }
    return true
}

@(private)
wstr_to_utf8_temp :: proc(s: LPCWSTR) -> string {
    if s == nil {
        return ""
    }
    n := 0
    for s[n] != 0 && n < MAX_PATH {
        n += 1
    }
    buf := make([]u8, n, context.temp_allocator)
    for i in 0 ..< n {
        c := s[i]
        buf[i] = u8(c) if c < 0x80 else '?'
    }
    return string(buf)
}

@(private)
cstr_to_str_temp :: proc(s: LPCSTR) -> string {
    if s == nil {
        return ""
    }
    return string(s)
}

@(private)
device_names :: proc "contextless" (kind: b.Device_Kind, ds_model: b.Controller_Model) -> (inst_name, prod_name, type_name: string, dev_type: DWORD) {
    switch kind {
    case .Keyboard:
        return "Keyboard", "dinput8-odin Keyboard", "KEYBOARD", DI8DEVTYPE_KEYBOARD | (DI8DEVTYPEKEYBOARD_PCENH << 8)
    case .Mouse:
        return "Mouse", "dinput8-odin Mouse", "MOUSE", DI8DEVTYPE_MOUSE | (DI8DEVTYPEMOUSE_TRADITIONAL << 8)
    case .Gamepad:
        switch ds_model {
        case .DualShock4:
            return "DualShock 4", "Sony DualShock 4 Wireless Controller", "VID_054C&PID_09CC", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .DualSense:
            return "DualSense", "Sony DualSense Wireless Controller", "VID_054C&PID_0CE6", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .GenericHID:
            return "HID Gamepad", "Generic HID Gamepad", "GENERIC_HID_GAMEPAD", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .XInputPassthrough:
            return "XInput Controller", "XInput Compatible Controller", "XINPUT_GAMEPAD", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .Unknown:
            return "Gamepad", "dinput8-odin Gamepad", "GENERIC_HID_GAMEPAD", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        }
    case .Unknown:
        return "Unknown Device", "dinput8-odin Device", "", DI8DEVTYPE_DEVICE
    }
    return "Unknown Device", "dinput8-odin Device", "", DI8DEVTYPE_DEVICE
}

@(private)
device_hid_usage :: proc "contextless" (kind: b.Device_Kind) -> (usage_page: WORD, usage: WORD) {
    switch kind {
    case .Keyboard: return 1, 6
    case .Mouse:    return 1, 2
    case .Gamepad:  return 1, 5
    case .Unknown:  return 1, 0
    }
    return 1, 0
}

@(private)
gamepad_instance_guid :: proc "contextless" (model: b.Controller_Model, model_index: u16) -> GUID {
    g: GUID
    switch model {
    case .DualShock4:        g = GUID_DualShock4
    case .DualSense:         g = GUID_DualSense
    case .GenericHID:        g = GUID_GenericGamepad
    case .XInputPassthrough: g = GUID_GenericGamepad
    case .Unknown:           g = GUID_GenericGamepad
    }
    g.Data2 = model_index
    return g
}

@(private)
parse_gamepad_instance_guid :: proc "contextless" (guid: GUID) -> (model: b.Controller_Model, model_index: int, ok: bool) {
    base := guid
    base.Data2 = 0
    if base == GUID_DualShock4 {
        return .DualShock4, int(guid.Data2), true
    }
    if base == GUID_DualSense {
        return .DualSense, int(guid.Data2), true
    }
    if base == GUID_GenericGamepad {
        return .GenericHID, int(guid.Data2), true
    }
    return .Unknown, 0, false
}

@(private)
gamepad_product_guid :: proc "contextless" (fallback: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model) -> GUID {
    if kind == .Gamepad {
        switch ds_model {
        case .DualShock4:        return GUID_DualShock4
        case .DualSense:         return GUID_DualSense
        case .GenericHID:        return GUID_GenericGamepad
        case .XInputPassthrough: return GUID_GenericGamepad
        case .Unknown:
        }
    }
    return fallback
}

@(private)
fill_device_instance_a :: proc "contextless" (guid: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model, out: ^DIDEVICEINSTANCEA, custom_name := "") {
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz if sz > 0 else size_of(DIDEVICEINSTANCEA)
    out.guidInstance = guid
    out.guidProduct = gamepad_product_guid(guid, kind, ds_model)
    iname, pname, _, dtype := device_names(kind, ds_model)
    if len(custom_name) > 0 {
        pname = custom_name
    }
    out.dwDevType = dtype
    out.wUsagePage, out.wUsage = device_hid_usage(kind)
    copy_ascii_name(out.tszInstanceName[:], iname)
    copy_ascii_name(out.tszProductName[:], pname)
}

@(private)
fill_device_instance_w :: proc "contextless" (guid: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model, out: ^DIDEVICEINSTANCEW, custom_name := "") {
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz if sz > 0 else size_of(DIDEVICEINSTANCEW)
    out.guidInstance = guid
    out.guidProduct = gamepad_product_guid(guid, kind, ds_model)
    iname, pname, _, dtype := device_names(kind, ds_model)
    if len(custom_name) > 0 {
        pname = custom_name
    }
    out.dwDevType = dtype
    out.wUsagePage, out.wUsage = device_hid_usage(kind)
    copy_utf16_name(out.tszInstanceName[:], iname)
    copy_utf16_name(out.tszProductName[:], pname)
}

@(private)
Gamepad_Axis_Desc :: struct {
    guid:  GUID,
    ofs:   DWORD,
    usage: WORD,
    name:  string,
}

@(private)
g_gamepad_axes := [8]Gamepad_Axis_Desc{
    {GUID_XAxis,  0,  0x30, "Left Stick X"},
    {GUID_YAxis,  4,  0x31, "Left Stick Y"},
    {GUID_ZAxis,  8,  0x32, "Right Stick X"},
    {GUID_RxAxis, 12, 0x33, "L2 Trigger"},
    {GUID_RyAxis, 16, 0x34, "R2 Trigger"},
    {GUID_RzAxis, 20, 0x35, "Right Stick Y"},
    {GUID_Slider, 24, 0x36, "Slider 0"},
    {GUID_Slider, 28, 0x37, "Slider 1"},
}

// Note: standard DIJOYSTATE2 offsets: lX=0, lY=4, lZ=8, lRx=12, lRy=16, lRz=20, rglSlider[0]=24, rglSlider[1]=28, rgdwPOV[0..3]=32..47, rgbButtons[0..127]=48..175
@(private)
g_mouse_axes := [3]Gamepad_Axis_Desc{
    {GUID_XAxis, 0, 0x30, "X Axis"},
    {GUID_YAxis, 4, 0x31, "Y Axis"},
    {GUID_ZAxis, 8, 0x38, "Wheel"},
}

@(private)
g_ds4_button_names := [14]string{
    "Square", "Cross", "Circle", "Triangle",
    "L1", "R1", "L2", "R2",
    "Share", "Options", "L3", "R3",
    "PS", "Touchpad",
}

@(private)
g_kbd_enum_diks := [?]BYTE{
    DIK_ESCAPE, DIK_1, DIK_2, DIK_3, DIK_4, DIK_5, DIK_6, DIK_7, DIK_8, DIK_9, DIK_0,
    DIK_MINUS, DIK_EQUALS, DIK_BACK, DIK_TAB,
    DIK_Q, DIK_W, DIK_E, DIK_R, DIK_T, DIK_Y, DIK_U, DIK_I, DIK_O, DIK_P,
    DIK_LBRACKET, DIK_RBRACKET, DIK_RETURN, DIK_LCONTROL,
    DIK_A, DIK_S, DIK_D, DIK_F, DIK_G, DIK_H, DIK_J, DIK_K, DIK_L,
    DIK_SEMICOLON, DIK_APOSTROPHE, DIK_GRAVE, DIK_LSHIFT, DIK_BACKSLASH,
    DIK_Z, DIK_X, DIK_C, DIK_V, DIK_B, DIK_N, DIK_M,
    DIK_COMMA, DIK_PERIOD, DIK_SLASH, DIK_RSHIFT, DIK_MULTIPLY, DIK_LMENU, DIK_SPACE, DIK_CAPITAL,
    DIK_F1, DIK_F2, DIK_F3, DIK_F4, DIK_F5, DIK_F6, DIK_F7, DIK_F8, DIK_F9, DIK_F10,
    DIK_NUMLOCK, DIK_SCROLL,
    DIK_NUMPAD7, DIK_NUMPAD8, DIK_NUMPAD9, DIK_SUBTRACT,
    DIK_NUMPAD4, DIK_NUMPAD5, DIK_NUMPAD6, DIK_ADD,
    DIK_NUMPAD1, DIK_NUMPAD2, DIK_NUMPAD3, DIK_NUMPAD0, DIK_DECIMAL,
    DIK_F11, DIK_F12,
    DIK_PREVTRACK, DIK_NEXTTRACK, DIK_NUMPADENTER, DIK_RCONTROL,
    DIK_MUTE, DIK_PLAYPAUSE, DIK_MEDIASTOP, DIK_VOLUMEDOWN, DIK_VOLUMEUP,
    DIK_DIVIDE, DIK_SYSRQ, DIK_RMENU, DIK_PAUSE,
    DIK_HOME, DIK_UP, DIK_PRIOR, DIK_LEFT, DIK_RIGHT, DIK_END, DIK_DOWN, DIK_NEXT,
    DIK_INSERT, DIK_DELETE, DIK_LWIN, DIK_RWIN, DIK_APPS,
}

// ============================================================================
// Global static vtables & atomic object counters
// ============================================================================

@(private)
g_live_objects: i32 = 0
@(private)
g_server_locks: i32 = 0

@(private)
g_di8a_vtbl := IDirectInput8A_VTable{
    QueryInterface         = di8a_query_interface,
    AddRef                 = di8a_add_ref,
    Release                = di8a_release,
    CreateDevice           = di8a_create_device,
    EnumDevices            = di8a_enum_devices,
    GetDeviceStatus        = di8a_get_device_status,
    RunControlPanel        = di8a_run_control_panel,
    Initialize             = di8a_initialize,
    FindDevice             = di8a_find_device,
    EnumDevicesBySemantics = di8a_enum_devices_by_semantics,
    ConfigureDevices       = di8a_configure_devices,
}

@(private)
g_di8w_vtbl := IDirectInput8W_VTable{
    QueryInterface         = di8w_query_interface,
    AddRef                 = di8w_add_ref,
    Release                = di8w_release,
    CreateDevice           = di8w_create_device,
    EnumDevices            = di8w_enum_devices,
    GetDeviceStatus        = di8w_get_device_status,
    RunControlPanel        = di8w_run_control_panel,
    Initialize             = di8w_initialize,
    FindDevice             = di8w_find_device,
    EnumDevicesBySemantics = di8w_enum_devices_by_semantics,
    ConfigureDevices       = di8w_configure_devices,
}

@(private)
g_dev8a_vtbl := IDirectInputDevice8A_VTable{
    QueryInterface           = dev8a_query_interface,
    AddRef                   = dev8a_add_ref,
    Release                  = dev8a_release,
    GetCapabilities          = dev8a_get_capabilities,
    EnumObjects              = dev8a_enum_objects,
    GetProperty              = dev8a_get_property,
    SetProperty              = dev8a_set_property,
    Acquire                  = dev8a_acquire,
    Unacquire                = dev8a_unacquire,
    GetDeviceState           = dev8a_get_device_state,
    GetDeviceData            = dev8a_get_device_data,
    SetDataFormat            = dev8a_set_data_format,
    SetEventNotification     = dev8a_set_event_notification,
    SetCooperativeLevel      = dev8a_set_cooperative_level,
    GetObjectInfo            = dev8a_get_object_info,
    GetDeviceInfo            = dev8a_get_device_info,
    RunControlPanel          = dev8a_run_control_panel,
    Initialize               = dev8a_initialize,
    CreateEffect             = dev8a_create_effect,
    EnumEffects              = dev8a_enum_effects,
    GetEffectInfo            = dev8a_get_effect_info,
    GetForceFeedbackState    = dev8a_get_ff_state,
    SendForceFeedbackCommand = dev8a_send_ff_command,
    EnumCreatedEffectObjects = dev8a_enum_created_effects,
    Escape                   = dev8a_escape,
    Poll                     = dev8a_poll,
    SendDeviceData           = dev8a_send_device_data,
    EnumEffectsInFile        = dev8a_enum_effects_in_file,
    WriteEffectToFile        = dev8a_write_effect_to_file,
    BuildActionMap           = dev8a_build_action_map,
    SetActionMap             = dev8a_set_action_map,
    GetImageInfo             = dev8a_get_image_info,
}

@(private)
g_dev8w_vtbl := IDirectInputDevice8W_VTable{
    QueryInterface           = dev8w_query_interface,
    AddRef                   = dev8w_add_ref,
    Release                  = dev8w_release,
    GetCapabilities          = dev8w_get_capabilities,
    EnumObjects              = dev8w_enum_objects,
    GetProperty              = dev8w_get_property,
    SetProperty              = dev8w_set_property,
    Acquire                  = dev8w_acquire,
    Unacquire                = dev8w_unacquire,
    GetDeviceState           = dev8w_get_device_state,
    GetDeviceData            = dev8w_get_device_data,
    SetDataFormat            = dev8w_set_data_format,
    SetEventNotification     = dev8w_set_event_notification,
    SetCooperativeLevel      = dev8w_set_cooperative_level,
    GetObjectInfo            = dev8w_get_object_info,
    GetDeviceInfo            = dev8w_get_device_info,
    RunControlPanel          = dev8w_run_control_panel,
    Initialize               = dev8w_initialize,
    CreateEffect             = dev8w_create_effect,
    EnumEffects              = dev8w_enum_effects,
    GetEffectInfo            = dev8w_get_effect_info,
    GetForceFeedbackState    = dev8w_get_ff_state,
    SendForceFeedbackCommand = dev8w_send_ff_command,
    EnumCreatedEffectObjects = dev8w_enum_created_effects,
    Escape                   = dev8w_escape,
    Poll                     = dev8w_poll,
    SendDeviceData           = dev8w_send_device_data,
    EnumEffectsInFile        = dev8w_enum_effects_in_file,
    WriteEffectToFile        = dev8w_write_effect_to_file,
    BuildActionMap           = dev8w_build_action_map,
    SetActionMap             = dev8w_set_action_map,
    GetImageInfo             = dev8w_get_image_info,
}

@(private)
g_effect_vtbl := IDirectInputEffect_VTable{
    QueryInterface  = eff_query_interface,
    AddRef          = eff_add_ref,
    Release         = eff_release,
    Initialize      = eff_initialize,
    GetEffectGuid   = eff_get_guid,
    GetParameters   = eff_get_params,
    SetParameters   = eff_set_params,
    Start           = eff_start,
    Stop            = eff_stop,
    GetEffectStatus = eff_get_status,
    Download        = eff_download,
    Unload          = eff_unload,
    Escape          = eff_escape,
}

@(private)
g_cf_vtbl := IClassFactory_VTable{
    QueryInterface = cf_query_interface,
    AddRef         = cf_add_ref,
    Release        = cf_release,
    CreateInstance = cf_create_instance,
    LockServer     = cf_lock_server,
}

@(private)
g_jc8_vtbl := IDirectInputJoyConfig8_VTable{
    QueryInterface      = jc_query_interface,
    AddRef              = jc_add_ref,
    Release             = jc_release,
    Acquire             = jc_acquire,
    Unacquire           = jc_unacquire,
    SetCooperativeLevel = jc_set_cooperative_level,
    SendNotify          = jc_send_notify,
    EnumTypes           = jc_enum_types,
    GetTypeInfo         = jc_get_type_info,
    SetTypeInfo         = jc_set_type_info,
    DeleteType          = jc_delete_type,
    GetConfig           = jc_get_config,
    SetConfig           = jc_set_config,
    DeleteConfig        = jc_delete_config,
    GetUserValues       = jc_get_user_values,
    SetUserValues       = jc_set_user_values,
    AddNewHardware      = jc_add_new_hardware,
    OpenTypeKey         = jc_open_type_key,
    OpenAppStatusKey    = jc_open_app_status_key,
}

// ============================================================================
// Object constructors & GUID resolution
// ============================================================================

new_direct_input_8 :: proc(version: DWORD, hinst: HINSTANCE = nil) -> ^DirectInput8_Impl {
    impl := new(DirectInput8_Impl)
    impl.iface_a.lpVtbl = &g_di8a_vtbl
    impl.iface_w.lpVtbl = &g_di8w_vtbl
    impl.iface_jc.lpVtbl = &g_jc8_vtbl
    impl.ref_count = 1
    impl.initialized = true
    impl.version = version
    impl.hinst = hinst
    sync.atomic_add(&g_live_objects, 1)
    return impl
}

// Returns true if a DirectInput guidProduct encodes Sony VID (0x054C) + a
// DualShock 4 or DualSense PID that dxinput handles natively.
is_sony_ds_product_guid :: proc "contextless" (guid_product: GUID) -> bool {
    vid := u16(guid_product.Data1 & 0xFFFF)
    pid := u16((guid_product.Data1 >> 16) & 0xFFFF)
    _, ok := b.is_dualshock_device(vid, pid)
    return ok
}

// Returns true if an instance GUID targets one of dxinput's native DualShock 4
// or DualSense slots (as opposed to a system keyboard, mouse, wheel, stick, or Xbox pad).
is_native_sony_instance_guid :: proc "contextless" (g: GUID) -> bool {
    model, _, ok := parse_gamepad_instance_guid(g)
    return ok && (model == .DualShock4 || model == .DualSense)
}

@(private)
di8_ensure_sys :: proc(self: ^DirectInput8_Impl) -> (^IDirectInput8A, ^IDirectInput8W) {
    if b.has_test_gamepad_enumerator() || !sys_di8_available() {
        return nil, nil
    }
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if !self.sys_init_tried {
        self.sys_init_tried = true
        pa: LPVOID = nil
        iid_a := IID_IDirectInput8A
        if !DI_FAILED(sys_di8_create_instance(self.hinst, self.version, &iid_a, &pa)) && pa != nil {
            self.sys_di8_a = cast(^IDirectInput8A)pa
            pw: LPVOID = nil
            iid_w := IID_IDirectInput8W
            if !DI_FAILED(self.sys_di8_a.lpVtbl.QueryInterface(self.sys_di8_a, &iid_w, &pw)) && pw != nil {
                self.sys_di8_w = cast(^IDirectInput8W)pw
            }
        }
    }
    return self.sys_di8_a, self.sys_di8_w
}

new_class_factory :: proc() -> ^IClassFactory {
    cf := new(ClassFactory_Impl)
    cf.iface.lpVtbl = &g_cf_vtbl
    cf.ref_count = 1
    sync.atomic_add(&g_live_objects, 1)
    return &cf.iface
}

@(private)
Resolved_Device_Info :: struct {
    kind:        b.Device_Kind,
    model:       b.Controller_Model,
    vid:         u16,
    pid:         u16,
    joystick_id: DWORD,
    path:        string,
    num_axes:    u32,
    num_buttons: u32,
    num_povs:    u32,
    has_ff:      bool,
}

@(private)
resolve_device_guid :: proc(guid: GUID) -> (info: Resolved_Device_Info, ok: bool) {
    if guid == GUID_SysKeyboard {
        return Resolved_Device_Info{kind = .Keyboard, num_buttons = u32(len(g_kbd_enum_diks))}, true
    } else if guid == GUID_SysMouse {
        return Resolved_Device_Info{kind = .Mouse, num_axes = 3, num_buttons = 8}, true
    } else if pad_model, model_index, is_pad := parse_gamepad_instance_guid(guid); is_pad {
        pads := b.enumerate_gamepads(context.temp_allocator)
        seen := 0
        for p, global_idx in pads {
            matches := (p.model == pad_model) || (pad_model == .GenericHID && p.model == .XInputPassthrough)
            if matches {
                if seen == model_index {
                    axes := p.num_axes if p.num_axes > 0 else 6
                    btns := p.num_buttons if p.num_buttons > 0 else 14
                    povs := p.num_povs if p.num_povs > 0 else 1
                    ff := p.has_ff || p.model == .DualShock4 || p.model == .DualSense
                    return Resolved_Device_Info{
                        kind        = .Gamepad,
                        model       = p.model,
                        vid         = p.vid,
                        pid         = p.pid,
                        joystick_id = DWORD(global_idx),
                        path        = strings.clone(p.path),
                        num_axes    = axes,
                        num_buttons = btns,
                        num_povs    = povs,
                        has_ff      = ff,
                    }, true
                }
                seen += 1
            }
        }
        // Preserve virtual fallback for index 0 when no hardware pad of that model is attached
        // (used by synthetic report-injection tests); reject out-of-range indices.
        if model_index == 0 && seen == 0 && (pad_model == .DualShock4 || pad_model == .DualSense || pad_model == .GenericHID) {
            default_pid := u16(0)
            switch pad_model {
            case .DualShock4:        default_pid = b.DS4_PID_V2
            case .DualSense:         default_pid = b.DUALSENSE_PID
            case .GenericHID:        default_pid = 0xBEEF
            case .XInputPassthrough: default_pid = 0x028E
            case .Unknown:
            }
            return Resolved_Device_Info{
                kind        = .Gamepad,
                model       = pad_model,
                vid         = b.SONY_VENDOR_ID if pad_model != .GenericHID else 0x0000,
                pid         = default_pid,
                joystick_id = 0,
                path        = "",
                num_axes    = 6 if pad_model != .GenericHID else 8,
                num_buttons = 14 if pad_model != .GenericHID else 32,
                num_povs    = 1,
                has_ff      = pad_model == .DualShock4 || pad_model == .DualSense,
            }, true
        }
        return {}, false
    }
    return {}, false
}

@(private)
init_device_from_info :: proc(dev: ^DirectInputDevice8_Impl, guid: GUID, info: Resolved_Device_Info) {
    dev.guid        = guid
    dev.kind        = info.kind
    dev.ds_model    = info.model
    dev.vid         = info.vid
    dev.pid         = info.pid
    dev.joystick_id = info.joystick_id
    dev.device_path = info.path
    dev.num_axes    = info.num_axes
    dev.num_buttons = info.num_buttons
    dev.num_povs    = info.num_povs
    dev.has_ff      = info.has_ff

    iname, pname, tname, _ := device_names(info.kind, info.model)
    props_init(&dev.props, info.kind, iname, pname, tname)
    ff_engine_init(&dev.ff)

    if info.kind == .Gamepad {
        dev.ds_state.model    = info.model
        dev.ds_state.left_x   = 128
        dev.ds_state.left_y   = 128
        dev.ds_state.right_x  = 128
        dev.ds_state.right_y  = 128
        dev.ds_state.dpad_hat = 8 // neutral
        dev.ds_state.povs     = {0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF}
        dev.ds_state.num_buttons = u8(min(info.num_buttons, 128))
        dev.prev_poll_ds      = dev.ds_state
        dev.has_prev_poll_ds  = true
    }
}

@(private)
create_device_impl :: proc(parent: ^DirectInput8_Impl, guid: GUID) -> (^DirectInputDevice8_Impl, HRESULT) {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    info, ok := resolve_device_guid(guid)
    if !ok {
        return nil, DIERR_DEVICENOTREG
    }
    dev := new(DirectInputDevice8_Impl)
    dev.iface_a.lpVtbl = &g_dev8a_vtbl
    dev.iface_w.lpVtbl = &g_dev8w_vtbl
    dev.ref_count = 1
    dev.parent    = parent
    dev.events    = make([dynamic]DIDEVICEOBJECTDATA)
    init_device_from_info(dev, guid, info)
    sync.atomic_add(&parent.ref_count, 1)
    sync.atomic_add(&g_live_objects, 1)
    return dev, DI_OK
}

// ============================================================================
// IClassFactory implementation
// ============================================================================

@(private)
cf_query_interface :: proc "stdcall" (this: ^IClassFactory, riid: REFIID, ppv: ^LPVOID) -> HRESULT {
    if ppv == nil || riid == nil { return E_POINTER }
    if riid^ == IID_IUnknown || riid^ == IID_IClassFactory {
        ppv^ = this
        cf_add_ref(this)
        return S_OK
    }
    ppv^ = nil
    return E_NOINTERFACE
}

@(private)
cf_add_ref :: proc "stdcall" (this: ^IClassFactory) -> DWORD {
    self := cast(^ClassFactory_Impl)this
    return DWORD(sync.atomic_add(&self.ref_count, 1) + 1)
}

@(private)
cf_release :: proc "stdcall" (this: ^IClassFactory) -> DWORD {
    context = runtime.default_context()
    self := cast(^ClassFactory_Impl)this
    rem := sync.atomic_sub(&self.ref_count, 1) - 1
    if rem <= 0 {
        free(self)
        sync.atomic_sub(&g_live_objects, 1)
        return 0
    }
    return DWORD(rem)
}

@(private)
cf_create_instance :: proc "stdcall" (this: ^IClassFactory, pUnkOuter: ^IUnknown, riid: REFIID, ppv: ^LPVOID) -> HRESULT {
    context = runtime.default_context()
    if ppv == nil || riid == nil { return E_POINTER }
    ppv^ = nil
    if pUnkOuter != nil { return CLASS_E_NOAGGREGATION }
    if riid^ == IID_IUnknown || riid^ == IID_IDirectInput8A {
        ppv^ = &new_direct_input_8(DIRECTINPUT_VERSION).iface_a
        return S_OK
    }
    if riid^ == IID_IDirectInput8W {
        ppv^ = &new_direct_input_8(DIRECTINPUT_VERSION).iface_w
        return S_OK
    }
    return E_NOINTERFACE
}

@(private)
cf_lock_server :: proc "stdcall" (this: ^IClassFactory, fLock: BOOL) -> HRESULT {
    if fLock != 0 {
        sync.atomic_add(&g_server_locks, 1)
    } else if sync.atomic_load(&g_server_locks) > 0 {
        sync.atomic_sub(&g_server_locks, 1)
    }
    return S_OK
}

// ============================================================================
// IDirectInput8 shared helpers & A/W vtable wrappers
// ============================================================================

@(private)
di8_qi :: proc "stdcall" (self: ^DirectInput8_Impl, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT {
    context = runtime.default_context()
    if ppvOut == nil || riid == nil {
        b.platform_debug_log("IDirectInput8::QueryInterface -> E_POINTER")
        return E_POINTER
    }
    if riid^ == IID_IUnknown || riid^ == IID_IDirectInput8A {
        ppvOut^ = &self.iface_a
        sync.atomic_add(&self.ref_count, 1)
        dbg_log_hex("IDirectInput8::QueryInterface -> S_OK (A/IUnknown) riid=", riid.Data1)
        return S_OK
    }
    if riid^ == IID_IDirectInput8W {
        ppvOut^ = &self.iface_w
        sync.atomic_add(&self.ref_count, 1)
        dbg_log_hex("IDirectInput8::QueryInterface -> S_OK (W) riid=", riid.Data1)
        return S_OK
    }
    if riid^ == IID_IDirectInputJoyConfig8 {
        if sys_a, _ := di8_ensure_sys(self); sys_a != nil {
            if !DI_FAILED(sys_a.lpVtbl.QueryInterface(sys_a, riid, ppvOut)) && ppvOut^ != nil {
                return S_OK
            }
        }
        ppvOut^ = &self.iface_jc
        sync.atomic_add(&self.ref_count, 1)
        b.platform_debug_log("IDirectInput8::QueryInterface -> S_OK (JoyConfig8)")
        return S_OK
    }
    ppvOut^ = nil
    dbg_log_hex("IDirectInput8::QueryInterface -> E_NOINTERFACE riid=", riid.Data1)
    return E_NOINTERFACE
}

@(private)
di8_release :: proc(self: ^DirectInput8_Impl) -> DWORD {
    rem := sync.atomic_sub(&self.ref_count, 1) - 1
    dbg_log_hex("IDirectInput8::Release rem=", u32(rem))
    if rem <= 0 {
        if self.sys_di8_w != nil {
            _ = self.sys_di8_w.lpVtbl.Release(self.sys_di8_w)
            self.sys_di8_w = nil
        }
        if self.sys_di8_a != nil {
            _ = self.sys_di8_a.lpVtbl.Release(self.sys_di8_a)
            self.sys_di8_a = nil
        }
        free(self)
        sync.atomic_sub(&g_live_objects, 1)
        return 0
    }
    return DWORD(rem)
}

@(private) di8a_query_interface :: proc "stdcall" (this: ^IDirectInput8A, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT { return di8_qi(di8_from_a(this), riid, ppvOut) }
@(private) di8w_query_interface :: proc "stdcall" (this: ^IDirectInput8W, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT { return di8_qi(di8_from_w(this), riid, ppvOut) }
@(private) di8a_add_ref :: proc "stdcall" (this: ^IDirectInput8A) -> DWORD { return DWORD(sync.atomic_add(&di8_from_a(this).ref_count, 1) + 1) }
@(private) di8w_add_ref :: proc "stdcall" (this: ^IDirectInput8W) -> DWORD { return DWORD(sync.atomic_add(&di8_from_w(this).ref_count, 1) + 1) }
@(private) di8a_release :: proc "stdcall" (this: ^IDirectInput8A) -> DWORD { context = runtime.default_context(); return di8_release(di8_from_a(this)) }
@(private) di8w_release :: proc "stdcall" (this: ^IDirectInput8W) -> DWORD { context = runtime.default_context(); return di8_release(di8_from_w(this)) }

@(private)
di8a_create_device :: proc "stdcall" (this: ^IDirectInput8A, rguid: REFGUID, out: ^^IDirectInputDevice8A, outer: ^IUnknown) -> HRESULT {
    context = runtime.default_context()
    if rguid == nil || out == nil {
        b.platform_debug_log("IDirectInput8A::CreateDevice -> E_POINTER")
        return E_POINTER
    }
    if outer != nil {
        b.platform_debug_log("IDirectInput8A::CreateDevice -> CLASS_E_NOAGGREGATION")
        return CLASS_E_NOAGGREGATION
    }
    out^ = nil
    self := di8_from_a(this)
    if !is_native_sony_instance_guid(rguid^) {
        if sys_a, _ := di8_ensure_sys(self); sys_a != nil {
            hr := sys_a.lpVtbl.CreateDevice(sys_a, rguid, out, outer)
            dbg_log_hex2("IDirectInput8A::CreateDevice (System32) rguid=", rguid.Data1, " hr=", u32(hr))
            return hr
        }
    }
    dev, hr := create_device_impl(self, rguid^)
    dbg_log_hex2("IDirectInput8A::CreateDevice rguid=", rguid.Data1, " hr=", u32(hr))
    if DI_FAILED(hr) { return hr }
    out^ = &dev.iface_a
    return DI_OK
}

@(private)
di8w_create_device :: proc "stdcall" (this: ^IDirectInput8W, rguid: REFGUID, out: ^^IDirectInputDevice8W, outer: ^IUnknown) -> HRESULT {
    context = runtime.default_context()
    if rguid == nil || out == nil {
        b.platform_debug_log("IDirectInput8W::CreateDevice -> E_POINTER")
        return E_POINTER
    }
    if outer != nil {
        b.platform_debug_log("IDirectInput8W::CreateDevice -> CLASS_E_NOAGGREGATION")
        return CLASS_E_NOAGGREGATION
    }
    out^ = nil
    self := di8_from_w(this)
    if !is_native_sony_instance_guid(rguid^) {
        if _, sys_w := di8_ensure_sys(self); sys_w != nil {
            hr := sys_w.lpVtbl.CreateDevice(sys_w, rguid, out, outer)
            dbg_log_hex2("IDirectInput8W::CreateDevice (System32) rguid=", rguid.Data1, " hr=", u32(hr))
            return hr
        }
    }
    dev, hr := create_device_impl(self, rguid^)
    dbg_log_hex2("IDirectInput8W::CreateDevice rguid=", rguid.Data1, " hr=", u32(hr))
    if DI_FAILED(hr) { return hr }
    out^ = &dev.iface_w
    return DI_OK
}

@(private)
enum_dev_matches :: proc "contextless" (dwDevType, cls, typ, subtype: DWORD, kind: b.Device_Kind) -> bool {
    req := dwDevType & 0xFF
    req_sub := (dwDevType >> 8) & 0xFF
    if req_sub != 0 && req != DI8DEVCLASS_ALL && req_sub != subtype {
        return false
    }
    if req == DI8DEVCLASS_ALL || req == cls || req == typ {
        return true
    }
    if kind == .Gamepad && (req == DI8DEVTYPE_JOYSTICK || req == DI8DEVTYPE_GAMEPAD) {
        return true
    }
    return false
}

@(private)
Enum_Entry :: struct {
    guid:   GUID,
    kind:   b.Device_Kind,
    model:  b.Controller_Model,
    name:   string,
    has_ff: bool,
}

@(private)
collect_sony_enum_entries :: proc(dwDevType, dwFlags: DWORD, allocator := context.temp_allocator) -> []Enum_Entry {
    out := make([dynamic]Enum_Entry, 0, 4, allocator)
    if !enum_dev_matches(dwDevType, DI8DEVCLASS_GAMECTRL, DI8DEVTYPE_GAMEPAD, DI8DEVTYPEGAMEPAD_STANDARD, .Gamepad) {
        return out[:]
    }
    pads := b.enumerate_gamepads(allocator)
    ds4_idx := u16(0)
    ds5_idx := u16(0)
    for p in pads {
        if p.model != .DualShock4 && p.model != .DualSense {
            continue
        }
        idx: u16
        if p.model == .DualShock4 {
            idx = ds4_idx
            ds4_idx += 1
        } else {
            idx = ds5_idx
            ds5_idx += 1
        }
        append(&out, Enum_Entry{
            guid   = gamepad_instance_guid(p.model, idx),
            kind   = .Gamepad,
            model  = p.model,
            name   = p.name,
            has_ff = true,
        })
    }
    return out[:]
}

@(private)
Sys_Enum_Ctx_A :: struct {
    cb:      DIENUMDEVICESCALLBACKA,
    pvRef:   LPVOID,
    stopped: bool,
}

@(private)
sys_enum_filter_cb_a :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEA, pvRef: LPVOID) -> BOOL {
    if lpddi == nil || pvRef == nil {
        return DIENUM_CONTINUE
    }
    if is_sony_ds_product_guid(lpddi.guidProduct) {
        return DIENUM_CONTINUE
    }
    ctx := cast(^Sys_Enum_Ctx_A)pvRef
    res := ctx.cb(lpddi, ctx.pvRef)
    if res == DIENUM_STOP {
        ctx.stopped = true
        return DIENUM_STOP
    }
    return DIENUM_CONTINUE
}

@(private)
Sys_Enum_Ctx_W :: struct {
    cb:      DIENUMDEVICESCALLBACKW,
    pvRef:   LPVOID,
    stopped: bool,
}

@(private)
sys_enum_filter_cb_w :: proc "stdcall" (lpddi: ^DIDEVICEINSTANCEW, pvRef: LPVOID) -> BOOL {
    if lpddi == nil || pvRef == nil {
        return DIENUM_CONTINUE
    }
    if is_sony_ds_product_guid(lpddi.guidProduct) {
        return DIENUM_CONTINUE
    }
    ctx := cast(^Sys_Enum_Ctx_W)pvRef
    res := ctx.cb(lpddi, ctx.pvRef)
    if res == DIENUM_STOP {
        ctx.stopped = true
        return DIENUM_STOP
    }
    return DIENUM_CONTINUE
}

@(private)
collect_enum_entries :: proc(dwDevType, dwFlags: DWORD, allocator := context.temp_allocator) -> []Enum_Entry {
    attached_only := (dwFlags & DIEDFL_ATTACHEDONLY) != 0
    ff_only := (dwFlags & DIEDFL_FORCEFEEDBACK) != 0
    include_phantoms := (dwFlags & DIEDFL_INCLUDEPHANTOMS) != 0

    out := make([dynamic]Enum_Entry, 0, 8, allocator)

    if !ff_only {
        if enum_dev_matches(dwDevType, DI8DEVCLASS_KEYBOARD, DI8DEVTYPE_KEYBOARD, DI8DEVTYPEKEYBOARD_PCENH, .Keyboard) {
            append(&out, Enum_Entry{guid = GUID_SysKeyboard, kind = .Keyboard, model = .Unknown})
        }
        if enum_dev_matches(dwDevType, DI8DEVCLASS_POINTER, DI8DEVTYPE_MOUSE, DI8DEVTYPEMOUSE_TRADITIONAL, .Mouse) {
            append(&out, Enum_Entry{guid = GUID_SysMouse, kind = .Mouse, model = .Unknown})
        }
    }

    if enum_dev_matches(dwDevType, DI8DEVCLASS_GAMECTRL, DI8DEVTYPE_GAMEPAD, DI8DEVTYPEGAMEPAD_STANDARD, .Gamepad) {
        if attached_only && !include_phantoms {
            pads := b.enumerate_gamepads(allocator)
            ds4_idx := u16(0)
            ds5_idx := u16(0)
            gen_idx := u16(0)
            for p in pads {
                has_ff := p.has_ff || p.model == .DualShock4 || p.model == .DualSense
                if ff_only && !has_ff {
                    continue
                }
                idx: u16
                switch p.model {
                case .DualShock4:
                    idx = ds4_idx
                    ds4_idx += 1
                case .DualSense:
                    idx = ds5_idx
                    ds5_idx += 1
                case .GenericHID, .XInputPassthrough, .Unknown:
                    idx = gen_idx
                    gen_idx += 1
                }
                append(&out, Enum_Entry{
                    guid   = gamepad_instance_guid(p.model, idx),
                    kind   = .Gamepad,
                    model  = p.model,
                    name   = p.name,
                    has_ff = has_ff,
                })
            }
        } else {
            append(&out, Enum_Entry{guid = GUID_DualShock4, kind = .Gamepad, model = .DualShock4, has_ff = true})
            append(&out, Enum_Entry{guid = GUID_DualSense, kind = .Gamepad, model = .DualSense, has_ff = true})
            if include_phantoms {
                pads := b.enumerate_gamepads(allocator)
                gen_idx := u16(0)
                for p in pads {
                    if p.model == .GenericHID {
                        has_ff := p.has_ff
                        if !ff_only || has_ff {
                            append(&out, Enum_Entry{
                                guid   = gamepad_instance_guid(.GenericHID, gen_idx),
                                kind   = .Gamepad,
                                model  = .GenericHID,
                                name   = p.name,
                                has_ff = has_ff,
                            })
                        }
                        gen_idx += 1
                    }
                }
            }
        }
    }
    return out[:]
}

@(private)
di8a_enum_devices :: proc "stdcall" (this: ^IDirectInput8A, dwDevType: DWORD, cb: DIENUMDEVICESCALLBACKA, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    dbg_log_hex2("EnumDevicesA called devType=", dwDevType, " flags=", dwFlags)
    if cb == nil { return E_POINTER }

    self := di8_from_a(this)
    if sys_a, _ := di8_ensure_sys(self); sys_a != nil {
        ctx := Sys_Enum_Ctx_A{cb = cb, pvRef = pvRef}
        _ = sys_a.lpVtbl.EnumDevices(sys_a, dwDevType, sys_enum_filter_cb_a, &ctx, dwFlags)
        if ctx.stopped {
            return DI_OK
        }
        sony := collect_sony_enum_entries(dwDevType, dwFlags, context.temp_allocator)
        for e in sony {
            inst: DIDEVICEINSTANCEA
            fill_device_instance_a(e.guid, e.kind, e.model, &inst, e.name)
            if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
        }
        return DI_OK
    }

    entries := collect_enum_entries(dwDevType, dwFlags, context.temp_allocator)
    for e in entries {
        inst: DIDEVICEINSTANCEA
        fill_device_instance_a(e.guid, e.kind, e.model, &inst, e.name)
        if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
    }
    return DI_OK
}

@(private)
di8w_enum_devices :: proc "stdcall" (this: ^IDirectInput8W, dwDevType: DWORD, cb: DIENUMDEVICESCALLBACKW, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    dbg_log_hex2("EnumDevicesW called devType=", dwDevType, " flags=", dwFlags)
    if cb == nil { return E_POINTER }

    self := di8_from_w(this)
    if _, sys_w := di8_ensure_sys(self); sys_w != nil {
        ctx := Sys_Enum_Ctx_W{cb = cb, pvRef = pvRef}
        _ = sys_w.lpVtbl.EnumDevices(sys_w, dwDevType, sys_enum_filter_cb_w, &ctx, dwFlags)
        if ctx.stopped {
            return DI_OK
        }
        sony := collect_sony_enum_entries(dwDevType, dwFlags, context.temp_allocator)
        for e in sony {
            inst: DIDEVICEINSTANCEW
            fill_device_instance_w(e.guid, e.kind, e.model, &inst, e.name)
            if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
        }
        return DI_OK
    }

    entries := collect_enum_entries(dwDevType, dwFlags, context.temp_allocator)
    for e in entries {
        inst: DIDEVICEINSTANCEW
        fill_device_instance_w(e.guid, e.kind, e.model, &inst, e.name)
        if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
    }
    return DI_OK
}

@(private)
di8_get_device_status :: proc "stdcall" (self: ^DirectInput8_Impl, rguid: REFGUID) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    if rguid == nil {
        b.platform_debug_log("IDirectInput8::GetDeviceStatus -> E_POINTER")
        return E_POINTER
    }
    dbg_log_hex("IDirectInput8::GetDeviceStatus rguid=", rguid.Data1)
    g := rguid^
    if !is_native_sony_instance_guid(g) {
        if sys_a, _ := di8_ensure_sys(self); sys_a != nil {
            return sys_a.lpVtbl.GetDeviceStatus(sys_a, rguid)
        }
    }
    if g == GUID_SysKeyboard || g == GUID_SysMouse {
        return DI_OK
    }
    if pad_model, model_index, is_pad := parse_gamepad_instance_guid(g); is_pad {
        pads := b.enumerate_gamepads(context.temp_allocator)
        count := 0
        for p in pads {
            if p.model == pad_model || (pad_model == .GenericHID && p.model == .XInputPassthrough) {
                count += 1
            }
        }
        return DI_OK if model_index < count else DI_NOTATTACHED
    }
    return DI_NOTATTACHED
}

@(private) di8a_get_device_status :: proc "stdcall" (this: ^IDirectInput8A, rguid: REFGUID) -> HRESULT { return di8_get_device_status(di8_from_a(this), rguid) }
@(private) di8w_get_device_status :: proc "stdcall" (this: ^IDirectInput8W, rguid: REFGUID) -> HRESULT { return di8_get_device_status(di8_from_w(this), rguid) }
@(private) di8a_run_control_panel :: proc "stdcall" (this: ^IDirectInput8A, hwnd: HWND, flags: DWORD) -> HRESULT {
    context = runtime.default_context()
    if sys_a, _ := di8_ensure_sys(di8_from_a(this)); sys_a != nil {
        return sys_a.lpVtbl.RunControlPanel(sys_a, hwnd, flags)
    }
    _ = b.platform_open_control_panel(hwnd)
    return DI_OK
}
@(private) di8w_run_control_panel :: proc "stdcall" (this: ^IDirectInput8W, hwnd: HWND, flags: DWORD) -> HRESULT {
    context = runtime.default_context()
    if _, sys_w := di8_ensure_sys(di8_from_w(this)); sys_w != nil {
        return sys_w.lpVtbl.RunControlPanel(sys_w, hwnd, flags)
    }
    _ = b.platform_open_control_panel(hwnd)
    return DI_OK
}

@(private)
di8_initialize :: proc "stdcall" (self: ^DirectInput8_Impl, hinst: HINSTANCE, ver: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("IDirectInput8::Initialize ver=", ver)
    if ver != DIRECTINPUT_VERSION { return DIERR_OLDDIRECTINPUTVERSION }
    self.initialized = true
    self.version = ver
    self.hinst = hinst
    if self.sys_di8_a != nil {
        _ = self.sys_di8_a.lpVtbl.Initialize(self.sys_di8_a, hinst, ver)
    }
    return DI_OK
}

@(private)
di8_find_device_impl :: proc(cls: GUID, name: string, out: ^GUID) -> HRESULT {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    if out == nil {
        return E_POINTER
    }
    if len(name) == 0 {
        return DIERR_OBJECTNOTFOUND
    }
    // Check live attached devices first, then all known device profiles.
    flags := [2]DWORD{DIEDFL_ATTACHEDONLY, DIEDFL_ALLDEVICES}
    for fl in flags {
        entries := collect_enum_entries(DI8DEVCLASS_ALL, fl, context.temp_allocator)
        for e in entries {
            iname, pname, _, _ := device_names(e.kind, e.model)
            if len(e.name) > 0 {
                pname = e.name
            }
            if ascii_eq_ci(name, iname) || ascii_eq_ci(name, pname) {
                out^ = e.guid
                return DI_OK
            }
        }
    }
    return DIERR_OBJECTNOTFOUND
}

@(private) di8a_initialize :: proc "stdcall" (this: ^IDirectInput8A, h: HINSTANCE, ver: DWORD) -> HRESULT { return di8_initialize(di8_from_a(this), h, ver) }
@(private) di8w_initialize :: proc "stdcall" (this: ^IDirectInput8W, h: HINSTANCE, ver: DWORD) -> HRESULT { return di8_initialize(di8_from_w(this), h, ver) }

@(private)
di8a_find_device :: proc "stdcall" (this: ^IDirectInput8A, cls: REFGUID, name: LPCSTR, out: ^GUID) -> HRESULT {
    context = runtime.default_context()
    if cls == nil || name == nil || out == nil { return E_POINTER }
    if sys_a, _ := di8_ensure_sys(di8_from_a(this)); sys_a != nil {
        hr := sys_a.lpVtbl.FindDevice(sys_a, cls, name, out)
        if !DI_FAILED(hr) { return hr }
    }
    return di8_find_device_impl(cls^, cstr_to_str_temp(name), out)
}

@(private)
di8w_find_device :: proc "stdcall" (this: ^IDirectInput8W, cls: REFGUID, name: LPCWSTR, out: ^GUID) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    if cls == nil || name == nil || out == nil { return E_POINTER }
    if _, sys_w := di8_ensure_sys(di8_from_w(this)); sys_w != nil {
        hr := sys_w.lpVtbl.FindDevice(sys_w, cls, name, out)
        if !DI_FAILED(hr) { return hr }
    }
    return di8_find_device_impl(cls^, wstr_to_utf8_temp(name), out)
}

@(private)
di8a_enum_devices_by_semantics :: proc "stdcall" (this: ^IDirectInput8A, u: LPCSTR, af: LPVOID, cb: LPVOID, ref: LPVOID, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    if af == nil || cb == nil { return E_POINTER }
    lpaf := cast(^DIACTIONFORMATA)af
    if lpaf.dwSize < size_of(DIACTIONFORMATA) { return DIERR_INVALIDPARAM }
    enum_cb := cast(DIENUMDEVICESBYSEMANTICSCALLBACKA)cb
    self := di8_from_a(this)
    if sys_a, _ := di8_ensure_sys(self); sys_a != nil {
        hr := sys_a.lpVtbl.EnumDevicesBySemantics(sys_a, u, af, cb, ref, f)
        if !DI_FAILED(hr) { return hr }
    }
    enum_flags := DIEDFL_ATTACHEDONLY
    if (f & DIEDBSFL_FORCEFEEDBACK) != 0 {
        enum_flags |= DIEDFL_FORCEFEEDBACK
    }
    entries := collect_enum_entries(DI8DEVCLASS_ALL, enum_flags, context.temp_allocator)
    total := u32(len(entries))
    for e, idx in entries {
        dev, hr := create_device_impl(self, e.guid)
        if DI_FAILED(hr) { continue }
        _ = am_build_action_map_a(dev.kind, dev.guid, &dev.props, &dev.data_format, lpaf, u, DIDBAM_DEFAULT)
        inst: DIDEVICEINSTANCEA
        fill_device_instance_a(e.guid, e.kind, e.model, &inst, e.name)
        rem := total - u32(idx) - 1
        res := enum_cb(&inst, &dev.iface_a, 0, rem, ref)
        dev8_release(dev)
        if res == DIENUM_STOP { break }
    }
    return DI_OK
}

@(private)
di8w_enum_devices_by_semantics :: proc "stdcall" (this: ^IDirectInput8W, u: LPCWSTR, af: LPVOID, cb: LPVOID, ref: LPVOID, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    if af == nil || cb == nil { return E_POINTER }
    lpaf := cast(^DIACTIONFORMATW)af
    if lpaf.dwSize < size_of(DIACTIONFORMATW) { return DIERR_INVALIDPARAM }
    enum_cb := cast(DIENUMDEVICESBYSEMANTICSCALLBACKW)cb
    self := di8_from_w(this)
    if _, sys_w := di8_ensure_sys(self); sys_w != nil {
        hr := sys_w.lpVtbl.EnumDevicesBySemantics(sys_w, u, af, cb, ref, f)
        if !DI_FAILED(hr) { return hr }
    }
    enum_flags := DIEDFL_ATTACHEDONLY
    if (f & DIEDBSFL_FORCEFEEDBACK) != 0 {
        enum_flags |= DIEDFL_FORCEFEEDBACK
    }
    entries := collect_enum_entries(DI8DEVCLASS_ALL, enum_flags, context.temp_allocator)
    total := u32(len(entries))
    for e, idx in entries {
        dev, hr := create_device_impl(self, e.guid)
        if DI_FAILED(hr) { continue }
        _ = am_build_action_map_w(dev.kind, dev.guid, &dev.props, &dev.data_format, lpaf, u, DIDBAM_DEFAULT)
        inst: DIDEVICEINSTANCEW
        fill_device_instance_w(e.guid, e.kind, e.model, &inst, e.name)
        rem := total - u32(idx) - 1
        res := enum_cb(&inst, &dev.iface_w, 0, rem, ref)
        dev8_release(dev)
        if res == DIENUM_STOP { break }
    }
    return DI_OK
}

@(private)
di8a_configure_devices :: proc "stdcall" (this: ^IDirectInput8A, cb: LPVOID, p: LPVOID, f: DWORD, ref: LPVOID) -> HRESULT {
    context = runtime.default_context()
    if sys_a, _ := di8_ensure_sys(di8_from_a(this)); sys_a != nil {
        return sys_a.lpVtbl.ConfigureDevices(sys_a, cb, p, f, ref)
    }
    return am_configure_devices_a(cast(DICONFIGUREDEVICESCALLBACK)cb, cast(^DICONFIGUREDEVICESPARAMSA)p, f, ref)
}

@(private)
di8w_configure_devices :: proc "stdcall" (this: ^IDirectInput8W, cb: LPVOID, p: LPVOID, f: DWORD, ref: LPVOID) -> HRESULT {
    context = runtime.default_context()
    if _, sys_w := di8_ensure_sys(di8_from_w(this)); sys_w != nil {
        return sys_w.lpVtbl.ConfigureDevices(sys_w, cb, p, f, ref)
    }
    return am_configure_devices_w(cast(DICONFIGUREDEVICESCALLBACK)cb, cast(^DICONFIGUREDEVICESPARAMSW)p, f, ref)
}

// ============================================================================
// IDirectInputJoyConfig8 implementation (delegating to JoyConfig_Store)
// ============================================================================

@(private) jc_query_interface :: proc "stdcall" (this: ^IDirectInputJoyConfig8, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT { return di8_qi(di8_from_jc(this), riid, ppvOut) }
@(private) jc_add_ref :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD { return DWORD(sync.atomic_add(&di8_from_jc(this).ref_count, 1) + 1) }
@(private) jc_release :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD { context = runtime.default_context(); return di8_release(di8_from_jc(this)) }
@(private) jc_acquire :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT { context = runtime.default_context(); return jc_store_acquire(true) }
@(private) jc_unacquire :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT { context = runtime.default_context(); return jc_store_unacquire() }
@(private) jc_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, dwFlags: DWORD) -> HRESULT { context = runtime.default_context(); return jc_store_set_cooperative_level(hwnd, dwFlags) }
@(private) jc_send_notify :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT { context = runtime.default_context(); return jc_store_send_notify() }
@(private) jc_enum_types :: proc "stdcall" (this: ^IDirectInputJoyConfig8, cb: LPDIJOYTYPECALLBACK, pvRef: LPVOID) -> HRESULT { context = runtime.default_context(); return jc_store_enum_types(cb, pvRef) }
@(private) jc_get_type_info :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD) -> HRESULT { context = runtime.default_context(); return jc_store_get_type_info(pwszType, pjti, dwFlags) }
@(private) jc_set_type_info :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD, pwszNewName: LPCWSTR) -> HRESULT { context = runtime.default_context(); return jc_store_set_type_info(pwszType, pjti, dwFlags, pwszNewName) }
@(private) jc_delete_type :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR) -> HRESULT { context = runtime.default_context(); return jc_store_delete_type(pwszType) }
@(private) jc_get_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    pads := b.enumerate_gamepads(context.temp_allocator)
    return jc_store_get_config(idJoy, pjc, dwFlags, pads)
}
@(private) jc_set_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT { context = runtime.default_context(); return jc_store_set_config(idJoy, pjc, dwFlags) }
@(private) jc_delete_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT) -> HRESULT { context = runtime.default_context(); return jc_store_delete_config(idJoy) }
@(private) jc_get_user_values :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT { context = runtime.default_context(); return jc_store_get_user_values(pjuv, dwFlags) }
@(private) jc_set_user_values :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT { context = runtime.default_context(); return jc_store_set_user_values(pjuv, dwFlags) }
@(private) jc_add_new_hardware :: proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, rguid: REFGUID) -> HRESULT { context = runtime.default_context(); return jc_store_add_new_hardware(hwnd, rguid) }
@(private) jc_open_type_key :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, sam: DWORD, phkey: ^HANDLE) -> HRESULT { context = runtime.default_context(); return jc_store_open_type_key(pwszType, sam, phkey) }
@(private) jc_open_app_status_key :: proc "stdcall" (this: ^IDirectInputJoyConfig8, phkey: ^HANDLE) -> HRESULT { context = runtime.default_context(); return jc_store_open_app_status_key(phkey) }

// ============================================================================
// IDirectInputDevice8 shared helpers (thread-safe via self.lock)
// ============================================================================

@(private)
push_buffered_event_locked :: proc(self: ^DirectInputDevice8_Impl, canonical_ofs: DWORD, data: DWORD, timestamp: DWORD) -> bool {
    if self.props.buffer_size == 0 {
        return false
    }
    if u32(len(self.events)) >= self.props.buffer_size {
        self.buffer_overflow = true
        return false
    }
    out_ofs := canonical_ofs
    if self.data_format.is_custom {
        if mapped, ok := canonical_to_custom_offset(&self.data_format, self.kind, canonical_ofs); ok {
            out_ofs = mapped
        } else {
            return false
        }
    }
    self.sequence += 1
    append(&self.events, DIDEVICEOBJECTDATA{
        dwOfs       = out_ofs,
        dwData      = data,
        dwTimeStamp = timestamp,
        dwSequence  = self.sequence,
        uAppData    = props_get_app_data(&self.props, canonical_ofs),
    })
    return true
}

@(private)
emit_gamepad_buffer_diffs_locked :: proc(self: ^DirectInputDevice8_Impl, prev: ^b.DualShock_State, curr: ^b.DualShock_State, ts: DWORD) -> bool {
    if self.props.buffer_size == 0 {
        return false
    }
    emitted := false

    // Axes 0..5 + Sliders 6..7
    if curr.has_generic_layout {
        for i in 0 ..< 8 {
            if !curr.generic_axis_present[i] { continue }
            if prev.generic_axes[i] != curr.generic_axes[i] {
                ofs := DWORD(i * 4)
                scaled := props_scale_axis_u16(&self.props, ofs, curr.generic_axes[i])
                if push_buffered_event_locked(self, ofs, DWORD(scaled), ts) {
                    emitted = true
                }
            }
        }
    } else {
        raw_prev := [8]u8{prev.left_x, prev.left_y, prev.right_x, prev.l2_trigger, prev.r2_trigger, prev.right_y, prev.sliders[0], prev.sliders[1]}
        raw_curr := [8]u8{curr.left_x, curr.left_y, curr.right_x, curr.l2_trigger, curr.r2_trigger, curr.right_y, curr.sliders[0], curr.sliders[1]}
        for i in 0 ..< 8 {
            if raw_prev[i] != raw_curr[i] {
                ofs := DWORD(i * 4)
                scaled := props_scale_axis(&self.props, ofs, raw_curr[i])
                if push_buffered_event_locked(self, ofs, DWORD(scaled), ts) {
                    emitted = true
                }
            }
        }
    }

    // POVs 0..3
    for i in 0 ..< 4 {
        p_pov := prev.povs[i]
        c_pov := curr.povs[i]
        if i == 0 && !curr.has_generic_layout {
            p_pov = b.dpad_hat_to_di_pov(prev.dpad_hat)
            c_pov = b.dpad_hat_to_di_pov(curr.dpad_hat)
        }
        if p_pov != c_pov {
            if push_buffered_event_locked(self, DWORD(32 + i*4), c_pov, ts) {
                emitted = true
            }
        }
    }

    // Buttons 0..127
    btn_count := int(max(prev.num_buttons, curr.num_buttons))
    if btn_count == 0 { btn_count = 14 }
    if btn_count > 128 { btn_count = 128 }
    for i in 0 ..< btn_count {
        pb := prev.extra_buttons[i] if (curr.has_generic_layout || prev.num_buttons > 0 || i >= 14) else prev.buttons[i]
        cb := curr.extra_buttons[i] if (curr.has_generic_layout || curr.num_buttons > 0 || i >= 14) else curr.buttons[i]
        if pb != cb {
            if push_buffered_event_locked(self, DWORD(48 + i), DWORD(cb), ts) {
                emitted = true
            }
        }
    }

    return emitted
}

@(private)
check_foreground_locked :: proc(self: ^DirectInputDevice8_Impl) -> bool {
    if (self.coop_flags & DISCL_FOREGROUND) != 0 && !b.is_window_foreground(self.hwnd) {
        self.acquired = false
        if self.plat_handle != nil {
            b.platform_set_event_notification(self.plat_handle, nil)
            b.platform_close_device(self.plat_handle)
            self.plat_handle = nil
        }
        return false
    }
    return true
}

@(private)
dev8_qi :: proc "stdcall" (self: ^DirectInputDevice8_Impl, riid: REFIID, ppv: ^LPVOID) -> HRESULT {
    if ppv == nil || riid == nil { return E_POINTER }
    if riid^ == IID_IUnknown || riid^ == IID_IDirectInputDevice8A {
        ppv^ = &self.iface_a
        sync.atomic_add(&self.ref_count, 1)
        return S_OK
    }
    if riid^ == IID_IDirectInputDevice8W {
        ppv^ = &self.iface_w
        sync.atomic_add(&self.ref_count, 1)
        return S_OK
    }
    ppv^ = nil
    return E_NOINTERFACE
}

@(private)
dev8_release :: proc(self: ^DirectInputDevice8_Impl) -> DWORD {
    rem := sync.atomic_sub(&self.ref_count, 1) - 1
    if rem <= 0 {
        parent := self.parent
        if self.plat_handle != nil {
            b.platform_set_event_notification(self.plat_handle, nil)
            b.platform_close_device(self.plat_handle)
            self.plat_handle = nil
        }
        ff_engine_destroy(&self.ff)
        props_destroy(&self.props)
        destroy_compiled_data_format(&self.data_format)
        delete(self.events)
        delete(self.device_path)
        free(self)
        sync.atomic_sub(&g_live_objects, 1)
        if parent != nil {
            di8_release(parent)
        }
        return 0
    }
    return DWORD(rem)
}

@(private)
dev8_acquire :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if self.acquired {
        return S_FALSE
    }
    if (self.coop_flags & DISCL_FOREGROUND) != 0 && !b.is_window_foreground(self.hwnd) {
        return DIERR_OTHERAPPHASPRIO
    }
    if self.plat_handle == nil {
        self.plat_handle = b.platform_open_device(self.kind, self.ds_model, self.device_path)
    }
    if self.plat_handle != nil {
        if self.coop_flags != 0 {
            _ = b.platform_set_cooperative_level(self.plat_handle, self.hwnd, self.coop_flags)
        }
        if self.event_handle != nil {
            b.platform_set_event_notification(self.plat_handle, self.event_handle)
        }
    }
    self.acquired = true
    return DI_OK
}

@(private)
dev8_unacquire :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if !self.acquired {
        return DI_NOEFFECT
    }
    self.acquired = false
    if self.plat_handle != nil {
        b.platform_set_event_notification(self.plat_handle, nil)
        b.platform_close_device(self.plat_handle)
        self.plat_handle = nil
    }
    return DI_OK
}

@(private)
dev8_set_coop_level :: proc(self: ^DirectInputDevice8_Impl, hwnd: HWND, fl: DWORD) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if self.acquired {
        return DIERR_ACQUIRED
    }
    if (fl & DISCL_EXCLUSIVE) != 0 && (fl & DISCL_NONEXCLUSIVE) != 0 {
        return E_INVALIDARG
    }
    if (fl & DISCL_FOREGROUND) != 0 && (fl & DISCL_BACKGROUND) != 0 {
        return E_INVALIDARG
    }
    if (fl & DISCL_EXCLUSIVE) != 0 && (fl & DISCL_BACKGROUND) != 0 {
        return E_INVALIDARG
    }
    if (fl & DISCL_FOREGROUND) != 0 && hwnd == nil {
        return E_INVALIDARG
    }
    self.hwnd = hwnd
    self.coop_flags = fl
    if self.plat_handle != nil {
        _ = b.platform_set_cooperative_level(self.plat_handle, hwnd, fl)
    }
    return DI_OK
}

@(private)
dev8_set_event_notification :: proc(self: ^DirectInputDevice8_Impl, h: HANDLE) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if self.acquired {
        return DIERR_ACQUIRED
    }
    self.event_handle = h
    if self.plat_handle != nil {
        b.platform_set_event_notification(self.plat_handle, h)
    }
    return DI_OK
}

@(private)
dev8_set_data_format :: proc(self: ^DirectInputDevice8_Impl, df: ^DIDATAFORMAT) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if self.acquired {
        return DIERR_ACQUIRED
    }
    hr := compile_data_format(self.kind, df, &self.data_format)
    if DI_SUCCEEDED(hr) {
        if (self.data_format.axis_mode_flag & DIDF_RELAXIS) != 0 {
            self.props.axis_mode = DIPROPAXISMODE_REL
        } else if (self.data_format.axis_mode_flag & DIDF_ABSAXIS) != 0 {
            self.props.axis_mode = DIPROPAXISMODE_ABS
        }
    }
    return hr
}

@(private)
dev8_initialize :: proc(self: ^DirectInputDevice8_Impl, h: HINSTANCE, ver: DWORD, rguid: REFGUID) -> HRESULT {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if self.acquired {
        return DIERR_ACQUIRED
    }
    if ver != DIRECTINPUT_VERSION {
        return DIERR_OLDDIRECTINPUTVERSION
    }
    if rguid == nil {
        return E_POINTER
    }
    info, ok := resolve_device_guid(rguid^)
    if !ok {
        return DIERR_DEVICENOTREG
    }
    if self.plat_handle != nil {
        b.platform_set_event_notification(self.plat_handle, nil)
        b.platform_close_device(self.plat_handle)
        self.plat_handle = nil
    }
    ff_engine_destroy(&self.ff)
    props_destroy(&self.props)
    delete(self.device_path)
    clear(&self.events)
    self.buffer_overflow = false
    init_device_from_info(self, rguid^, info)
    return DI_OK
}

@(private)
dev8_tick_ff_locked :: proc(self: ^DirectInputDevice8_Impl, now_ms: u32) {
    if self.kind != .Gamepad || !self.has_ff || len(self.ff.effects) == 0 {
        return
    }
    sx := (f64(self.ds_state.left_x) - 127.5) / 127.5
    sy := (f64(self.ds_state.left_y) - 127.5) / 127.5
    vx := (f64(self.ds_state.left_x) - f64(self.prev_poll_ds.left_x)) / 127.5
    vy := (f64(self.ds_state.left_y) - f64(self.prev_poll_ds.left_y)) / 127.5
    weak, strong, _ := ff_evaluate_motors(&self.ff, now_ms, sx, sy, vx, vy, self.props.ff_gain)
    if weak != self.ff.last_weak || strong != self.ff.last_strong {
        ff_build_and_push_output(&self.ff, self.ds_model, self.ds_state.transport, self.plat_handle, weak, strong)
    }
}

@(private)
dev8_poll_locked :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
    if !self.acquired {
        return DIERR_NOTACQUIRED
    }
    if !check_foreground_locked(self) {
        return DIERR_INPUTLOST
    }
    now_ms := b.platform_tick_ms()
    if self.plat_handle == nil {
        dev8_tick_ff_locked(self, now_ms)
        return DI_NOEFFECT
    }

    tmp_ev := make([dynamic]b.Raw_Event, 0, 8, context.temp_allocator)
    changed := false
    switch self.kind {
    case .Keyboard:
        prev := self.kbd_state
        b.platform_poll_keyboard(self.plat_handle, &self.kbd_state, &tmp_ev if self.props.buffer_size > 0 else nil)
        if self.kbd_state != prev {
            changed = true
        }
    case .Mouse:
        delta: b.Raw_Mouse_State
        b.platform_poll_mouse(self.plat_handle, &delta, &tmp_ev if self.props.buffer_size > 0 else nil)
        if delta.dx != 0 || delta.dy != 0 || delta.dz != 0 || delta.buttons != self.mouse_state.buttons {
            changed = true
        }
        self.mouse_state.dx += delta.dx
        self.mouse_state.dy += delta.dy
        self.mouse_state.dz += delta.dz
        self.mouse_state.buttons = delta.buttons
    case .Gamepad:
        prev := self.ds_state
        b.platform_poll_gamepad(self.plat_handle, &self.ds_state)
        if self.ds_state != prev {
            changed = true
            _ = emit_gamepad_buffer_diffs_locked(self, &prev, &self.ds_state, now_ms)
        }
        dev8_tick_ff_locked(self, now_ms)
        self.prev_poll_ds = self.ds_state
        self.has_prev_poll_ds = true
    case .Unknown:
        return DI_NOEFFECT
    }
    if len(tmp_ev) > 0 {
        changed = true
    }
    for e in tmp_ev {
        _ = push_buffered_event_locked(self, e.offset, e.data, e.timestamp)
    }
    if changed && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
    return DI_OK
}

@(private)
dev8_poll :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    return dev8_poll_locked(self)
}

DIDEVCAPS_DX3_SIZE               :: DWORD(24)
DIDEVICEINSTANCE_DX3A_SIZE       :: DWORD(560)
DIDEVICEINSTANCE_DX3W_SIZE       :: DWORD(1080)
DIDEVICEOBJECTINSTANCE_DX3A_SIZE :: DWORD(292)
DIDEVICEOBJECTINSTANCE_DX3W_SIZE :: DWORD(552)

@(private)
dev8_get_caps :: proc "stdcall" (self: ^DirectInputDevice8_Impl, caps: ^DIDEVCAPS) -> HRESULT {
    context = runtime.default_context()
    if caps == nil || (caps.dwSize != DIDEVCAPS_DX3_SIZE && caps.dwSize != size_of(DIDEVCAPS)) {
        return DIERR_INVALIDPARAM
    }
    sz := caps.dwSize
    tmp: DIDEVCAPS
    tmp.dwSize = sz
    tmp.dwFlags = DIDC_ATTACHED
    switch self.kind {
    case .Keyboard:
        tmp.dwDevType = DI8DEVTYPE_KEYBOARD | (DI8DEVTYPEKEYBOARD_PCENH << 8)
        tmp.dwButtons = u32(len(g_kbd_enum_diks))
    case .Mouse:
        tmp.dwDevType = DI8DEVTYPE_MOUSE | (DI8DEVTYPEMOUSE_TRADITIONAL << 8)
        tmp.dwAxes = 3
        tmp.dwButtons = 8
    case .Gamepad:
        tmp.dwDevType = DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        if self.has_ff {
            tmp.dwFlags |= DIDC_FORCEFEEDBACK | DIDC_FFATTACK | DIDC_FFFADE | DIDC_SATURATION | DIDC_POSNEGCOEFFICIENTS | DIDC_POSNEGSATURATION | DIDC_DEADBAND | DIDC_STARTDELAY
        }
        tmp.dwAxes = self.num_axes if self.num_axes > 0 else 6
        tmp.dwButtons = self.num_buttons if self.num_buttons > 0 else 14
        tmp.dwPOVs = self.num_povs if self.num_povs > 0 else 1
    case .Unknown:
        tmp.dwDevType = DI8DEVTYPE_DEVICE
    }
    mem.copy(caps, &tmp, int(sz))
    return DI_OK
}

@(private)
dev8_get_prop :: proc(self: ^DirectInputDevice8_Impl, prop: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    return props_get(&self.props, self.kind, self.guid, self.vid, self.pid, self.joystick_id, self.device_path, self.ff.load_percent, &self.data_format, prop, pdiph)
}

@(private)
dev8_set_prop :: proc(self: ^DirectInputDevice8_Impl, prop: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    if prop == DIPROP_AUTOCENTER && pdiph != nil && pdiph.dwSize >= size_of(DIPROPDWORD) {
        self.ff.autocenter = (cast(^DIPROPDWORD)pdiph).dwData
    }
    return props_set(&self.props, self.kind, self.acquired, &self.data_format, prop, pdiph)
}

@(private)
fill_joystate2 :: proc "contextless" (self: ^DirectInputDevice8_Impl, js: ^DIJOYSTATE2) {
    js^ = {}
    if self.ds_state.has_generic_layout {
        js.lX           = props_scale_axis_u16(&self.props, 0,  self.ds_state.generic_axes[0]) if self.ds_state.generic_axis_present[0] else 0
        js.lY           = props_scale_axis_u16(&self.props, 4,  self.ds_state.generic_axes[1]) if self.ds_state.generic_axis_present[1] else 0
        js.lZ           = props_scale_axis_u16(&self.props, 8,  self.ds_state.generic_axes[2]) if self.ds_state.generic_axis_present[2] else 0
        js.lRx          = props_scale_axis_u16(&self.props, 12, self.ds_state.generic_axes[3]) if self.ds_state.generic_axis_present[3] else 0
        js.lRy          = props_scale_axis_u16(&self.props, 16, self.ds_state.generic_axes[4]) if self.ds_state.generic_axis_present[4] else 0
        js.lRz          = props_scale_axis_u16(&self.props, 20, self.ds_state.generic_axes[5]) if self.ds_state.generic_axis_present[5] else 0
        js.rglSlider[0] = props_scale_axis_u16(&self.props, 24, self.ds_state.generic_axes[6]) if self.ds_state.generic_axis_present[6] else 0
        js.rglSlider[1] = props_scale_axis_u16(&self.props, 28, self.ds_state.generic_axes[7]) if self.ds_state.generic_axis_present[7] else 0
        js.rgdwPOV      = self.ds_state.povs
        copy(js.rgbButtons[:], self.ds_state.extra_buttons[:])
    } else {
        js.lX  = props_scale_axis(&self.props, 0,  self.ds_state.left_x)
        js.lY  = props_scale_axis(&self.props, 4,  self.ds_state.left_y)
        js.lZ  = props_scale_axis(&self.props, 8,  self.ds_state.right_x)
        js.lRx = props_scale_axis(&self.props, 12, self.ds_state.l2_trigger)
        js.lRy = props_scale_axis(&self.props, 16, self.ds_state.r2_trigger)
        js.lRz = props_scale_axis(&self.props, 20, self.ds_state.right_y)
        js.rgdwPOV[0] = b.dpad_hat_to_di_pov(self.ds_state.dpad_hat)
        js.rgdwPOV[1] = 0xFFFFFFFF
        js.rgdwPOV[2] = 0xFFFFFFFF
        js.rgdwPOV[3] = 0xFFFFFFFF
        for i in 0 ..< len(self.ds_state.buttons) {
            js.rgbButtons[i] = self.ds_state.buttons[i]
        }
    }
}

@(private)
dev8_get_state :: proc(self: ^DirectInputDevice8_Impl, cbData: DWORD, lpvData: LPVOID) -> HRESULT {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if lpvData == nil { return E_POINTER }
    if !self.acquired { return DIERR_NOTACQUIRED }

    if hr := dev8_poll_locked(self); hr == DIERR_INPUTLOST {
        return DIERR_INPUTLOST
    }

    // Custom SetDataFormat offset-remapped path.
    if self.data_format.is_custom && cbData == self.data_format.data_size {
        dst := ([^]u8)(lpvData)[:cbData]
        switch self.kind {
        case .Keyboard:
            write_custom_keyboard_state(&self.data_format, &self.kbd_state.keys, dst)
            return DI_OK
        case .Mouse:
            ms2 := DIMOUSESTATE2{lX = self.mouse_state.dx, lY = self.mouse_state.dy, lZ = self.mouse_state.dz}
            copy(ms2.rgbButtons[:], self.mouse_state.buttons[:8])
            write_custom_mouse_state(&self.data_format, &ms2, dst)
            if self.props.axis_mode == DIPROPAXISMODE_REL {
                self.mouse_state.dx = 0
                self.mouse_state.dy = 0
                self.mouse_state.dz = 0
            }
            return DI_OK
        case .Gamepad:
            js2: DIJOYSTATE2
            fill_joystate2(self, &js2)
            write_custom_gamepad_state(&self.data_format, &js2, dst)
            return DI_OK
        case .Unknown:
            return E_NOTIMPL
        }
    }

    // Standard data format paths.
    switch self.kind {
    case .Keyboard:
        if cbData != size_of(self.kbd_state.keys) { return DIERR_INVALIDPARAM }
        mem.copy(lpvData, &self.kbd_state.keys[0], int(cbData))
        return DI_OK
    case .Mouse:
        if cbData == size_of(DIMOUSESTATE) {
            ms := cast(^DIMOUSESTATE)lpvData
            ms.lX, ms.lY, ms.lZ = self.mouse_state.dx, self.mouse_state.dy, self.mouse_state.dz
            copy(ms.rgbButtons[:], self.mouse_state.buttons[:4])
            if self.props.axis_mode == DIPROPAXISMODE_REL {
                self.mouse_state.dx = 0
                self.mouse_state.dy = 0
                self.mouse_state.dz = 0
            }
            return DI_OK
        } else if cbData == size_of(DIMOUSESTATE2) {
            ms2 := cast(^DIMOUSESTATE2)lpvData
            ms2.lX, ms2.lY, ms2.lZ = self.mouse_state.dx, self.mouse_state.dy, self.mouse_state.dz
            copy(ms2.rgbButtons[:], self.mouse_state.buttons[:8])
            if self.props.axis_mode == DIPROPAXISMODE_REL {
                self.mouse_state.dx = 0
                self.mouse_state.dy = 0
                self.mouse_state.dz = 0
            }
            return DI_OK
        }
        return DIERR_INVALIDPARAM
    case .Gamepad:
        if cbData == size_of(DIJOYSTATE2) {
            fill_joystate2(self, cast(^DIJOYSTATE2)lpvData)
            return DI_OK
        } else if cbData == size_of(DIJOYSTATE) {
            js2: DIJOYSTATE2
            fill_joystate2(self, &js2)
            js := cast(^DIJOYSTATE)lpvData
            js.lX, js.lY, js.lZ = js2.lX, js2.lY, js2.lZ
            js.lRx, js.lRy, js.lRz = js2.lRx, js2.lRy, js2.lRz
            js.rglSlider = js2.rglSlider
            js.rgdwPOV = js2.rgdwPOV
            copy(js.rgbButtons[:], js2.rgbButtons[:32])
            return DI_OK
        }
        return DIERR_INVALIDPARAM
    case .Unknown:
        return E_NOTIMPL
    }
    return DIERR_INVALIDPARAM
}

@(private)
dev8_get_data :: proc(self: ^DirectInputDevice8_Impl, cbObj: DWORD, rgdod: [^]DIDEVICEOBJECTDATA, pdwInOut: ^DWORD, dwFlags: DWORD) -> HRESULT {
    runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD()
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    if pdwInOut == nil || cbObj != size_of(DIDEVICEOBJECTDATA) { return DIERR_INVALIDPARAM }
    if !self.acquired { return DIERR_NOTACQUIRED }

    if hr := dev8_poll_locked(self); hr == DIERR_INPUTLOST {
        return DIERR_INPUTLOST
    }

    overflowed := self.buffer_overflow

    // Flush semantics: rgdod == nil && *pdwInOut == INFINITE (0xFFFFFFFF)
    if rgdod == nil && pdwInOut^ == DIGDD_FLUSH_ALL {
        flushed := DWORD(len(self.events))
        if (dwFlags & DIGDD_PEEK) == 0 {
            clear(&self.events)
            self.buffer_overflow = false
        }
        pdwInOut^ = flushed
        return DI_BUFFEROVERFLOW if overflowed else DI_OK
    }

    requested := int(pdwInOut^)
    available := len(self.events)
    to_copy := min(requested, available)
    if rgdod != nil {
        for i in 0 ..< to_copy {
            rgdod[i] = self.events[i]
        }
    }
    pdwInOut^ = DWORD(to_copy)
    if (dwFlags & DIGDD_PEEK) == 0 && to_copy > 0 {
        rem := available - to_copy
        for i in 0 ..< rem {
            self.events[i] = self.events[i + to_copy]
        }
        resize(&self.events, rem)
        if rem == 0 {
            self.buffer_overflow = false
        }
    }
    return DI_BUFFEROVERFLOW if overflowed else DI_OK
}

@(private)
dev8_send_device_data :: proc(self: ^DirectInputDevice8_Impl, cbObj: DWORD, rgdod: LPVOID, pdwInOut: ^DWORD, fl: DWORD) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    if pdwInOut == nil || cbObj != size_of(DIDEVICEOBJECTDATA) || rgdod == nil {
        return DIERR_INVALIDPARAM
    }
    if !self.acquired {
        return DIERR_NOTACQUIRED
    }
    count := int(pdwInOut^)
    arr := ([^]DIDEVICEOBJECTDATA)(rgdod)[:count]
    for ev in arr {
        canonical := ev.dwOfs
        if self.data_format.is_custom {
            if c, _, ok := custom_to_canonical_offset(&self.data_format, self.kind, ev.dwOfs); ok {
                canonical = c
            }
        }
        switch self.kind {
        case .Keyboard:
            if canonical < 256 {
                self.kbd_state.keys[canonical] = u8(ev.dwData & 0x80)
            }
        case .Mouse:
            if canonical == 0 { self.mouse_state.dx = i32(ev.dwData) }
            else if canonical == 4 { self.mouse_state.dy = i32(ev.dwData) }
            else if canonical == 8 { self.mouse_state.dz = i32(ev.dwData) }
            else if canonical >= 12 && canonical < 20 { self.mouse_state.buttons[canonical - 12] = u8(ev.dwData & 0x80) }
        case .Gamepad:
            if canonical >= 48 && canonical < 48 + 128 {
                idx := int(canonical - 48)
                self.ds_state.extra_buttons[idx] = u8(ev.dwData & 0x80)
                if idx < 14 { self.ds_state.buttons[idx] = u8(ev.dwData & 0x80) }
            }
        case .Unknown:
        }
    }
    return DI_OK
}

@(private)
matches_obj_filter :: proc "contextless" (dwType: DWORD, fl: DWORD) -> bool {
    if fl == DIDFT_ALL {
        return true
    }
    type_mask := fl & 0xFF
    if type_mask != 0 && (dwType & type_mask) == 0 {
        return false
    }
    if (fl & DIDFT_FFACTUATOR) != 0 && (dwType & DIDFT_FFACTUATOR) == 0 {
        return false
    }
    if (fl & DIDFT_FFEFFECTTRIGGER) != 0 && (dwType & DIDFT_FFEFFECTTRIGGER) == 0 {
        return false
    }
    if (fl & DIDFT_COLLECTION) != 0 && (dwType & DIDFT_COLLECTION) == 0 {
        return false
    }
    if (fl & DIDFT_NODATA) != 0 && (dwType & DIDFT_NODATA) == 0 {
        return false
    }
    return true
}

@(private)
format_key_name_ascii :: proc(dik: u8, dst: []u8) {
    wbuf: [64]u16
    n := b.platform_get_key_name(dik, wbuf[:])
    if n > 0 {
        limit := min(n, len(dst) - 1)
        for i in 0 ..< limit {
            dst[i] = u8(wbuf[i]) if wbuf[i] < 0x80 else '?'
        }
        dst[limit] = 0
        return
    }
    copy_ascii_name(dst, "Key")
}

@(private)
dev8_enum_objects_a :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMDEVICEOBJECTSCALLBACKA, ref: LPVOID, fl: DWORD) -> HRESULT {
    context = runtime.default_context()
    if cb == nil { return E_POINTER }
    switch self.kind {
    case .Gamepad:
        axis_count := int(self.num_axes)
        if axis_count <= 0 { axis_count = 6 }
        if axis_count > len(g_gamepad_axes) { axis_count = len(g_gamepad_axes) }
        for i in 0 ..< axis_count {
            a := g_gamepad_axes[i]
            dt := DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))
            if self.has_ff && i < 2 { dt |= DIDFT_FFACTUATOR }
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{
                dwSize = size_of(DIDEVICEOBJECTINSTANCEA),
                guidType = a.guid,
                dwOfs = a.ofs,
                dwType = dt,
                dwFlags = (DIDOI_FFACTUATOR if (self.has_ff && i < 2) else 0),
                dwFFMaxForce = 10000 if (self.has_ff && i < 2) else 0,
                dwFFForceResolution = 256 if (self.has_ff && i < 2) else 0,
                wUsagePage = 0x01,
                wUsage = a.usage,
            }
            copy_ascii_name(obj.tszName[:], a.name)
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        pov_count := int(self.num_povs)
        if pov_count <= 0 { pov_count = 1 }
        if pov_count > 4 { pov_count = 4 }
        for i in 0 ..< pov_count {
            dt := DIDFT_POV | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{
                dwSize = size_of(DIDEVICEOBJECTINSTANCEA),
                guidType = GUID_POV,
                dwOfs = DWORD(32 + i*4),
                dwType = dt,
                wUsagePage = 0x01,
                wUsage = 0x39,
            }
            copy_ascii_name(obj.tszName[:], "D-Pad")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        btn_count := int(self.num_buttons)
        if btn_count <= 0 { btn_count = 14 }
        if btn_count > 128 { btn_count = 128 }
        for i in 0 ..< btn_count {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))
            if self.has_ff && i < 2 { dt |= DIDFT_FFEFFECTTRIGGER }
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{
                dwSize = size_of(DIDEVICEOBJECTINSTANCEA),
                guidType = GUID_Button,
                dwOfs = DWORD(48 + i),
                dwType = dt,
                dwFlags = (DIDOI_FFEFFECTTRIGGER if (self.has_ff && i < 2) else 0),
                wUsagePage = 0x09,
                wUsage = WORD(i + 1),
            }
            if i < len(g_ds4_button_names) && (self.ds_model == .DualShock4 || self.ds_model == .DualSense) {
                copy_ascii_name(obj.tszName[:], g_ds4_button_names[i])
            } else {
                copy_ascii_name(obj.tszName[:], "Button")
            }
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Mouse:
        for a, i in g_mouse_axes {
            dt := DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = a.guid, dwOfs = a.ofs, dwType = dt, wUsagePage = 0x01, wUsage = a.usage}
            copy_ascii_name(obj.tszName[:], a.name)
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        for i in 0 ..< 8 {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = GUID_Button, dwOfs = DWORD(12 + i), dwType = dt, wUsagePage = 0x09, wUsage = WORD(i + 1)}
            copy_ascii_name(obj.tszName[:], "Mouse Button")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Keyboard:
        for dik in g_kbd_enum_diks {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(dik))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = GUID_Key, dwOfs = DWORD(dik), dwType = dt, wUsagePage = 0x07}
            format_key_name_ascii(dik, obj.tszName[:])
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Unknown:
    }
    return DI_OK
}

@(private)
dev8_enum_objects_w :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMDEVICEOBJECTSCALLBACKW, ref: LPVOID, fl: DWORD) -> HRESULT {
    context = runtime.default_context()
    if cb == nil { return E_POINTER }
    switch self.kind {
    case .Gamepad:
        axis_count := int(self.num_axes)
        if axis_count <= 0 { axis_count = 6 }
        if axis_count > len(g_gamepad_axes) { axis_count = len(g_gamepad_axes) }
        for i in 0 ..< axis_count {
            a := g_gamepad_axes[i]
            dt := DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))
            if self.has_ff && i < 2 { dt |= DIDFT_FFACTUATOR }
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{
                dwSize = size_of(DIDEVICEOBJECTINSTANCEW),
                guidType = a.guid,
                dwOfs = a.ofs,
                dwType = dt,
                dwFlags = (DIDOI_FFACTUATOR if (self.has_ff && i < 2) else 0),
                dwFFMaxForce = 10000 if (self.has_ff && i < 2) else 0,
                dwFFForceResolution = 256 if (self.has_ff && i < 2) else 0,
                wUsagePage = 0x01,
                wUsage = a.usage,
            }
            copy_utf16_name(obj.tszName[:], a.name)
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        pov_count := int(self.num_povs)
        if pov_count <= 0 { pov_count = 1 }
        if pov_count > 4 { pov_count = 4 }
        for i in 0 ..< pov_count {
            dt := DIDFT_POV | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_POV, dwOfs = DWORD(32 + i*4), dwType = dt, wUsagePage = 0x01, wUsage = 0x39}
            copy_utf16_name(obj.tszName[:], "D-Pad")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        btn_count := int(self.num_buttons)
        if btn_count <= 0 { btn_count = 14 }
        if btn_count > 128 { btn_count = 128 }
        for i in 0 ..< btn_count {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))
            if self.has_ff && i < 2 { dt |= DIDFT_FFEFFECTTRIGGER }
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{
                dwSize = size_of(DIDEVICEOBJECTINSTANCEW),
                guidType = GUID_Button,
                dwOfs = DWORD(48 + i),
                dwType = dt,
                dwFlags = (DIDOI_FFEFFECTTRIGGER if (self.has_ff && i < 2) else 0),
                wUsagePage = 0x09,
                wUsage = WORD(i + 1),
            }
            if i < len(g_ds4_button_names) && (self.ds_model == .DualShock4 || self.ds_model == .DualSense) {
                copy_utf16_name(obj.tszName[:], g_ds4_button_names[i])
            } else {
                copy_utf16_name(obj.tszName[:], "Button")
            }
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Mouse:
        for a, i in g_mouse_axes {
            dt := DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = a.guid, dwOfs = a.ofs, dwType = dt, wUsagePage = 0x01, wUsage = a.usage}
            copy_utf16_name(obj.tszName[:], a.name)
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        for i in 0 ..< 8 {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_Button, dwOfs = DWORD(12 + i), dwType = dt, wUsagePage = 0x09, wUsage = WORD(i + 1)}
            copy_utf16_name(obj.tszName[:], "Mouse Button")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Keyboard:
        for dik in g_kbd_enum_diks {
            dt := DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(dik))
            if !matches_obj_filter(dt, fl) { continue }
            obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_Key, dwOfs = DWORD(dik), dwType = dt, wUsagePage = 0x07}
            wlen := b.platform_get_key_name(dik, obj.tszName[:])
            if wlen == 0 {
                copy_utf16_name(obj.tszName[:], "Key")
            }
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
    case .Unknown:
    }
    return DI_OK
}

@(private)
dev8_get_object_info_a :: proc "stdcall" (self: ^DirectInputDevice8_Impl, out: ^DIDEVICEOBJECTINSTANCEA, obj: DWORD, how: DWORD) -> HRESULT {
    context = runtime.default_context()
    if out == nil || out.dwSize < size_of(DIDEVICEOBJECTINSTANCEA) { return DIERR_INVALIDPARAM }
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz

    canonical, ok := props_resolve_offset(self.kind, &self.data_format, obj, how)
    if !ok || how == DIPH_DEVICE {
        return DIERR_OBJECTNOTFOUND
    }
    out_ofs := canonical
    if self.data_format.is_custom {
        if mapped, mok := canonical_to_custom_offset(&self.data_format, self.kind, canonical); mok {
            out_ofs = mapped
        }
    }
    switch self.kind {
    case .Gamepad:
        for a, i in g_gamepad_axes {
            if a.ofs == canonical {
                out.guidType = a.guid
                out.dwOfs = out_ofs
                out.dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i)) | (DIDFT_FFACTUATOR if (self.has_ff && i < 2) else 0)
                out.wUsagePage = 0x01
                out.wUsage = a.usage
                copy_ascii_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if canonical >= 32 && canonical < 48 && (canonical - 32) % 4 == 0 {
            idx := (canonical - 32) / 4
            out.guidType = GUID_POV
            out.dwOfs = out_ofs
            out.dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(idx)
            out.wUsagePage = 0x01
            out.wUsage = 0x39
            copy_ascii_name(out.tszName[:], "D-Pad")
            return DI_OK
        }
        if canonical >= 48 && canonical < 48 + 128 {
            idx := int(canonical - 48)
            out.guidType = GUID_Button
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(idx))
            out.wUsagePage = 0x09
            out.wUsage = WORD(idx + 1)
            if idx < len(g_ds4_button_names) && (self.ds_model == .DualShock4 || self.ds_model == .DualSense) {
                copy_ascii_name(out.tszName[:], g_ds4_button_names[idx])
            } else {
                copy_ascii_name(out.tszName[:], "Button")
            }
            return DI_OK
        }
    case .Mouse:
        for a, i in g_mouse_axes {
            if a.ofs == canonical {
                out.guidType = a.guid
                out.dwOfs = out_ofs
                out.dwType = DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))
                out.wUsagePage = 0x01
                out.wUsage = a.usage
                copy_ascii_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if canonical >= 12 && canonical < 20 {
            idx := canonical - 12
            out.guidType = GUID_Button
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(idx)
            out.wUsagePage = 0x09
            out.wUsage = WORD(idx + 1)
            copy_ascii_name(out.tszName[:], "Mouse Button")
            return DI_OK
        }
    case .Keyboard:
        if canonical < 256 {
            out.guidType = GUID_Key
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(canonical)
            out.wUsagePage = 0x07
            format_key_name_ascii(u8(canonical), out.tszName[:])
            return DI_OK
        }
    case .Unknown:
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
dev8_get_object_info_w :: proc "stdcall" (self: ^DirectInputDevice8_Impl, out: ^DIDEVICEOBJECTINSTANCEW, obj: DWORD, how: DWORD) -> HRESULT {
    context = runtime.default_context()
    if out == nil || out.dwSize < size_of(DIDEVICEOBJECTINSTANCEW) { return DIERR_INVALIDPARAM }
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz

    canonical, ok := props_resolve_offset(self.kind, &self.data_format, obj, how)
    if !ok || how == DIPH_DEVICE {
        return DIERR_OBJECTNOTFOUND
    }
    out_ofs := canonical
    if self.data_format.is_custom {
        if mapped, mok := canonical_to_custom_offset(&self.data_format, self.kind, canonical); mok {
            out_ofs = mapped
        }
    }
    switch self.kind {
    case .Gamepad:
        for a, i in g_gamepad_axes {
            if a.ofs == canonical {
                out.guidType = a.guid
                out.dwOfs = out_ofs
                out.dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i)) | (DIDFT_FFACTUATOR if (self.has_ff && i < 2) else 0)
                out.wUsagePage = 0x01
                out.wUsage = a.usage
                copy_utf16_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if canonical >= 32 && canonical < 48 && (canonical - 32) % 4 == 0 {
            idx := (canonical - 32) / 4
            out.guidType = GUID_POV
            out.dwOfs = out_ofs
            out.dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(idx)
            out.wUsagePage = 0x01
            out.wUsage = 0x39
            copy_utf16_name(out.tszName[:], "D-Pad")
            return DI_OK
        }
        if canonical >= 48 && canonical < 48 + 128 {
            idx := int(canonical - 48)
            out.guidType = GUID_Button
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(idx))
            out.wUsagePage = 0x09
            out.wUsage = WORD(idx + 1)
            if idx < len(g_ds4_button_names) && (self.ds_model == .DualShock4 || self.ds_model == .DualSense) {
                copy_utf16_name(out.tszName[:], g_ds4_button_names[idx])
            } else {
                copy_utf16_name(out.tszName[:], "Button")
            }
            return DI_OK
        }
    case .Mouse:
        for a, i in g_mouse_axes {
            if a.ofs == canonical {
                out.guidType = a.guid
                out.dwOfs = out_ofs
                out.dwType = DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))
                out.wUsagePage = 0x01
                out.wUsage = a.usage
                copy_utf16_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if canonical >= 12 && canonical < 20 {
            idx := canonical - 12
            out.guidType = GUID_Button
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(idx)
            out.wUsagePage = 0x09
            out.wUsage = WORD(idx + 1)
            copy_utf16_name(out.tszName[:], "Mouse Button")
            return DI_OK
        }
    case .Keyboard:
        if canonical < 256 {
            out.guidType = GUID_Key
            out.dwOfs = out_ofs
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(canonical)
            out.wUsagePage = 0x07
            if b.platform_get_key_name(u8(canonical), out.tszName[:]) == 0 {
                copy_utf16_name(out.tszName[:], "Key")
            }
            return DI_OK
        }
    case .Unknown:
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
dev8_create_effect :: proc(self: ^DirectInputDevice8_Impl, rguid: REFGUID, params: LPVOID, ppdeff: ^^IDirectInputEffect) -> HRESULT {
    if rguid == nil || ppdeff == nil { return E_POINTER }
    ppdeff^ = nil
    if _, ok := ff_lookup_effect_meta(rguid^); !ok {
        return DIERR_DEVICENOTREG
    }
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)

    eff := new(DirectInputEffect_Impl)
    eff.iface.lpVtbl = &g_effect_vtbl
    eff.ref_count = 1
    eff.device = self
    ff_init_default_params(&eff.state, rguid^)
    if params != nil {
        hr := ff_apply_params(&eff.state, params, 0)
        if DI_FAILED(hr) {
            ff_destroy_playback_state(&eff.state)
            free(eff)
            return hr
        }
    }
    ff_register_effect(&self.ff, &eff.iface, &eff.state)
    sync.atomic_add(&self.ref_count, 1)
    sync.atomic_add(&g_live_objects, 1)
    ppdeff^ = &eff.iface
    return DI_OK
}

@(private)
dev8_send_ff_command :: proc(self: ^DirectInputDevice8_Impl, fl: DWORD) -> HRESULT {
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    now_ms := b.platform_tick_ms()
    if (fl & DISFFC_SETACTUATORSON) != 0 { self.ff.actuators_on = true }
    if (fl & DISFFC_SETACTUATORSOFF) != 0 { self.ff.actuators_on = false }
    if (fl & DISFFC_PAUSE) != 0 { ff_pause(&self.ff, now_ms) }
    if (fl & DISFFC_CONTINUE) != 0 { ff_continue(&self.ff, now_ms) }
    if (fl & DISFFC_RESET) != 0 {
        ff_reset(&self.ff)
        ff_build_and_push_output(&self.ff, self.ds_model, self.ds_state.transport, self.plat_handle, 0, 0)
        return DI_OK
    }
    if (fl & (DISFFC_STOPALL | DISFFC_SETACTUATORSOFF)) != 0 {
        if (fl & DISFFC_STOPALL) != 0 {
            ff_stop_all(&self.ff)
        }
        ff_build_and_push_output(&self.ff, self.ds_model, self.ds_state.transport, self.plat_handle, 0, 0)
        return DI_OK
    }
    if (fl & (DISFFC_PAUSE | DISFFC_CONTINUE | DISFFC_SETACTUATORSON)) != 0 {
        sx := (f64(self.ds_state.left_x) - 127.5) / 127.5
        sy := (f64(self.ds_state.left_y) - 127.5) / 127.5
        weak, strong, _ := ff_evaluate_motors(&self.ff, now_ms, sx, sy, 0, 0, self.props.ff_gain)
        ff_build_and_push_output(&self.ff, self.ds_model, self.ds_state.transport, self.plat_handle, weak, strong)
    }
    return DI_OK
}

// ============================================================================
// IDirectInputDevice8A vtable wrappers (slots 0..31)
// ============================================================================

@(private) dev8a_query_interface :: proc "stdcall" (this: ^IDirectInputDevice8A, riid: REFIID, ppv: ^LPVOID) -> HRESULT { return dev8_qi(dev8_from_a(this), riid, ppv) }
@(private) dev8a_add_ref :: proc "stdcall" (this: ^IDirectInputDevice8A) -> DWORD { return DWORD(sync.atomic_add(&dev8_from_a(this).ref_count, 1) + 1) }
@(private) dev8a_release :: proc "stdcall" (this: ^IDirectInputDevice8A) -> DWORD { context = runtime.default_context(); return dev8_release(dev8_from_a(this)) }
@(private) dev8a_get_capabilities :: proc "stdcall" (this: ^IDirectInputDevice8A, caps: ^DIDEVCAPS) -> HRESULT { return dev8_get_caps(dev8_from_a(this), caps) }
@(private) dev8a_enum_objects :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DIENUMDEVICEOBJECTSCALLBACKA, ref: LPVOID, fl: DWORD) -> HRESULT { return dev8_enum_objects_a(dev8_from_a(this), cb, ref, fl) }
@(private) dev8a_get_property :: proc "stdcall" (this: ^IDirectInputDevice8A, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { context = runtime.default_context(); return dev8_get_prop(dev8_from_a(this), p, h) }
@(private) dev8a_set_property :: proc "stdcall" (this: ^IDirectInputDevice8A, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { context = runtime.default_context(); return dev8_set_prop(dev8_from_a(this), p, h) }
@(private) dev8a_acquire :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_acquire(dev8_from_a(this)) }
@(private) dev8a_unacquire :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_unacquire(dev8_from_a(this)) }
@(private) dev8a_get_device_state :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, data: LPVOID) -> HRESULT { context = runtime.default_context(); return dev8_get_state(dev8_from_a(this), cb, data) }
@(private) dev8a_get_device_data :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, rg: [^]DIDEVICEOBJECTDATA, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_get_data(dev8_from_a(this), cb, rg, n, fl) }
@(private) dev8a_set_data_format :: proc "stdcall" (this: ^IDirectInputDevice8A, df: ^DIDATAFORMAT) -> HRESULT { context = runtime.default_context(); return dev8_set_data_format(dev8_from_a(this), df) }
@(private) dev8a_set_event_notification :: proc "stdcall" (this: ^IDirectInputDevice8A, h: HANDLE) -> HRESULT { context = runtime.default_context(); return dev8_set_event_notification(dev8_from_a(this), h) }
@(private) dev8a_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputDevice8A, hw: HWND, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_set_coop_level(dev8_from_a(this), hw, fl) }
@(private) dev8a_get_object_info :: proc "stdcall" (this: ^IDirectInputDevice8A, o: ^DIDEVICEOBJECTINSTANCEA, obj: DWORD, how: DWORD) -> HRESULT {
    context = runtime.default_context()
    if o == nil || (o.dwSize != DIDEVICEOBJECTINSTANCE_DX3A_SIZE && o.dwSize != size_of(DIDEVICEOBJECTINSTANCEA)) {
        return DIERR_INVALIDPARAM
    }
    sz := o.dwSize
    tmp: DIDEVICEOBJECTINSTANCEA
    tmp.dwSize = size_of(DIDEVICEOBJECTINSTANCEA)
    hr := dev8_get_object_info_a(dev8_from_a(this), &tmp, obj, how)
    if hr == DI_OK {
        tmp.dwSize = sz
        mem.copy(o, &tmp, int(sz))
    }
    return hr
}
@(private) dev8a_get_device_info :: proc "stdcall" (this: ^IDirectInputDevice8A, d: ^DIDEVICEINSTANCEA) -> HRESULT {
    context = runtime.default_context()
    if d == nil || (d.dwSize != DIDEVICEINSTANCE_DX3A_SIZE && d.dwSize != size_of(DIDEVICEINSTANCEA)) { return DIERR_INVALIDPARAM }
    sz := d.dwSize
    tmp: DIDEVICEINSTANCEA
    tmp.dwSize = sz
    s := dev8_from_a(this)
    fill_device_instance_a(s.guid, s.kind, s.ds_model, &tmp)
    mem.copy(d, &tmp, int(sz))
    return DI_OK
}
@(private) dev8a_run_control_panel :: proc "stdcall" (this: ^IDirectInputDevice8A, hw: HWND, fl: DWORD) -> HRESULT { context = runtime.default_context(); _ = b.platform_open_control_panel(hw); return DI_OK }
@(private) dev8a_initialize :: proc "stdcall" (this: ^IDirectInputDevice8A, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT { context = runtime.default_context(); return dev8_initialize(dev8_from_a(this), h, v, g) }
@(private) dev8a_create_effect :: proc "stdcall" (this: ^IDirectInputDevice8A, g: REFGUID, e: LPVOID, pp: ^^IDirectInputEffect, o: ^IUnknown) -> HRESULT { context = runtime.default_context(); return dev8_create_effect(dev8_from_a(this), g, e, pp) }
@(private) dev8a_enum_effects :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DIENUMEFFECTSCALLBACKA, ref: LPVOID, t: DWORD) -> HRESULT { s := dev8_from_a(this); if s.kind != .Gamepad { return DI_OK }; return ff_enum_effects_a(cb, ref, t) }
@(private) dev8a_get_effect_info :: proc "stdcall" (this: ^IDirectInputDevice8A, i: ^DIEFFECTINFOA, g: REFGUID) -> HRESULT { return ff_get_effect_info_a(i, g) }
@(private) dev8a_get_ff_state :: proc "stdcall" (this: ^IDirectInputDevice8A, out: ^DWORD) -> HRESULT { if out == nil { return E_POINTER }; s := dev8_from_a(this); sync.mutex_lock(&s.lock); out^ = ff_get_ff_state(&s.ff); sync.mutex_unlock(&s.lock); return DI_OK }
@(private) dev8a_send_ff_command :: proc "stdcall" (this: ^IDirectInputDevice8A, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_ff_command(dev8_from_a(this), fl) }
@(private) dev8a_enum_created_effects :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); return ff_enum_created_effects(&s.ff, cb, ref, fl) }
@(private) dev8a_escape :: proc "stdcall" (this: ^IDirectInputDevice8A, p: LPVOID) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return ff_escape(&s.ff, s.ds_model, s.ds_state.transport, s.plat_handle, p) }
@(private) dev8a_poll :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_poll(dev8_from_a(this)) }
@(private) dev8a_send_device_data :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, r: LPVOID, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_device_data(dev8_from_a(this), cb, r, n, fl) }
@(private) dev8a_enum_effects_in_file :: proc "stdcall" (this: ^IDirectInputDevice8A, f: LPCSTR, p: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); return ff_enum_effects_in_file(cstr_to_str_temp(f), cast(DIENUMEFFECTSINFILECALLBACK)p, ref, fl) }
@(private) dev8a_write_effect_to_file :: proc "stdcall" (this: ^IDirectInputDevice8A, f: LPCSTR, n: DWORD, r: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); if r == nil && n > 0 { return E_POINTER }; entries := ([^]DIFILEEFFECT)(r)[:n] if r != nil else nil; return ff_write_effects_to_file(cstr_to_str_temp(f), entries, fl) }
@(private) dev8a_build_action_map :: proc "stdcall" (this: ^IDirectInputDevice8A, a: LPVOID, u: LPCSTR, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return am_build_action_map_a(s.kind, s.guid, &s.props, &s.data_format, cast(^DIACTIONFORMATA)a, u, fl) }
@(private) dev8a_set_action_map :: proc "stdcall" (this: ^IDirectInputDevice8A, a: LPVOID, u: LPCSTR, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return am_set_action_map_a(s.kind, &s.props, &s.data_format, cast(^DIACTIONFORMATA)a, u, fl) }
@(private) dev8a_get_image_info :: proc "stdcall" (this: ^IDirectInputDevice8A, i: LPVOID) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); return am_get_image_info_a(s.kind, cast(^DIDEVICEIMAGEINFOHEADERA)i) }

// ============================================================================
// IDirectInputDevice8W vtable wrappers (slots 0..31)
// ============================================================================

@(private) dev8w_query_interface :: proc "stdcall" (this: ^IDirectInputDevice8W, riid: REFIID, ppv: ^LPVOID) -> HRESULT { return dev8_qi(dev8_from_w(this), riid, ppv) }
@(private) dev8w_add_ref :: proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD { return DWORD(sync.atomic_add(&dev8_from_w(this).ref_count, 1) + 1) }
@(private) dev8w_release :: proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD { context = runtime.default_context(); return dev8_release(dev8_from_w(this)) }
@(private) dev8w_get_capabilities :: proc "stdcall" (this: ^IDirectInputDevice8W, caps: ^DIDEVCAPS) -> HRESULT { return dev8_get_caps(dev8_from_w(this), caps) }
@(private) dev8w_enum_objects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DIENUMDEVICEOBJECTSCALLBACKW, ref: LPVOID, fl: DWORD) -> HRESULT { return dev8_enum_objects_w(dev8_from_w(this), cb, ref, fl) }
@(private) dev8w_get_property :: proc "stdcall" (this: ^IDirectInputDevice8W, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { context = runtime.default_context(); return dev8_get_prop(dev8_from_w(this), p, h) }
@(private) dev8w_set_property :: proc "stdcall" (this: ^IDirectInputDevice8W, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { context = runtime.default_context(); return dev8_set_prop(dev8_from_w(this), p, h) }
@(private) dev8w_acquire :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_acquire(dev8_from_w(this)) }
@(private) dev8w_unacquire :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_unacquire(dev8_from_w(this)) }
@(private) dev8w_get_device_state :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, data: LPVOID) -> HRESULT { context = runtime.default_context(); return dev8_get_state(dev8_from_w(this), cb, data) }
@(private) dev8w_get_device_data :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, rg: [^]DIDEVICEOBJECTDATA, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_get_data(dev8_from_w(this), cb, rg, n, fl) }
@(private) dev8w_set_data_format :: proc "stdcall" (this: ^IDirectInputDevice8W, df: ^DIDATAFORMAT) -> HRESULT { context = runtime.default_context(); return dev8_set_data_format(dev8_from_w(this), df) }
@(private) dev8w_set_event_notification :: proc "stdcall" (this: ^IDirectInputDevice8W, h: HANDLE) -> HRESULT { context = runtime.default_context(); return dev8_set_event_notification(dev8_from_w(this), h) }
@(private) dev8w_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputDevice8W, hw: HWND, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_set_coop_level(dev8_from_w(this), hw, fl) }
@(private) dev8w_get_object_info :: proc "stdcall" (this: ^IDirectInputDevice8W, o: ^DIDEVICEOBJECTINSTANCEW, obj: DWORD, how: DWORD) -> HRESULT {
    context = runtime.default_context()
    if o == nil || (o.dwSize != DIDEVICEOBJECTINSTANCE_DX3W_SIZE && o.dwSize != size_of(DIDEVICEOBJECTINSTANCEW)) {
        return DIERR_INVALIDPARAM
    }
    sz := o.dwSize
    tmp: DIDEVICEOBJECTINSTANCEW
    tmp.dwSize = size_of(DIDEVICEOBJECTINSTANCEW)
    hr := dev8_get_object_info_w(dev8_from_w(this), &tmp, obj, how)
    if hr == DI_OK {
        tmp.dwSize = sz
        mem.copy(o, &tmp, int(sz))
    }
    return hr
}
@(private) dev8w_get_device_info :: proc "stdcall" (this: ^IDirectInputDevice8W, d: ^DIDEVICEINSTANCEW) -> HRESULT {
    context = runtime.default_context()
    if d == nil || (d.dwSize != DIDEVICEINSTANCE_DX3W_SIZE && d.dwSize != size_of(DIDEVICEINSTANCEW)) { return DIERR_INVALIDPARAM }
    sz := d.dwSize
    tmp: DIDEVICEINSTANCEW
    tmp.dwSize = sz
    s := dev8_from_w(this)
    fill_device_instance_w(s.guid, s.kind, s.ds_model, &tmp)
    mem.copy(d, &tmp, int(sz))
    return DI_OK
}
@(private) dev8w_run_control_panel :: proc "stdcall" (this: ^IDirectInputDevice8W, hw: HWND, fl: DWORD) -> HRESULT { context = runtime.default_context(); _ = b.platform_open_control_panel(hw); return DI_OK }
@(private) dev8w_initialize :: proc "stdcall" (this: ^IDirectInputDevice8W, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT { context = runtime.default_context(); return dev8_initialize(dev8_from_w(this), h, v, g) }
@(private) dev8w_create_effect :: proc "stdcall" (this: ^IDirectInputDevice8W, g: REFGUID, e: LPVOID, pp: ^^IDirectInputEffect, o: ^IUnknown) -> HRESULT { context = runtime.default_context(); return dev8_create_effect(dev8_from_w(this), g, e, pp) }
@(private) dev8w_enum_effects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DIENUMEFFECTSCALLBACKW, ref: LPVOID, t: DWORD) -> HRESULT { s := dev8_from_w(this); if s.kind != .Gamepad { return DI_OK }; return ff_enum_effects_w(cb, ref, t) }
@(private) dev8w_get_effect_info :: proc "stdcall" (this: ^IDirectInputDevice8W, i: ^DIEFFECTINFOW, g: REFGUID) -> HRESULT { return ff_get_effect_info_w(i, g) }
@(private) dev8w_get_ff_state :: proc "stdcall" (this: ^IDirectInputDevice8W, out: ^DWORD) -> HRESULT { if out == nil { return E_POINTER }; s := dev8_from_w(this); sync.mutex_lock(&s.lock); out^ = ff_get_ff_state(&s.ff); sync.mutex_unlock(&s.lock); return DI_OK }
@(private) dev8w_send_ff_command :: proc "stdcall" (this: ^IDirectInputDevice8W, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_ff_command(dev8_from_w(this), fl) }
@(private) dev8w_enum_created_effects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); return ff_enum_created_effects(&s.ff, cb, ref, fl) }
@(private) dev8w_escape :: proc "stdcall" (this: ^IDirectInputDevice8W, p: LPVOID) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return ff_escape(&s.ff, s.ds_model, s.ds_state.transport, s.plat_handle, p) }
@(private) dev8w_poll :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_poll(dev8_from_w(this)) }
@(private) dev8w_send_device_data :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, r: LPVOID, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_device_data(dev8_from_w(this), cb, r, n, fl) }
@(private) dev8w_enum_effects_in_file :: proc "stdcall" (this: ^IDirectInputDevice8W, f: LPCWSTR, p: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(); return ff_enum_effects_in_file(wstr_to_utf8_temp(f), cast(DIENUMEFFECTSINFILECALLBACK)p, ref, fl) }
@(private) dev8w_write_effect_to_file :: proc "stdcall" (this: ^IDirectInputDevice8W, f: LPCWSTR, n: DWORD, r: LPVOID, fl: DWORD) -> HRESULT { context = runtime.default_context(); runtime.DEFAULT_TEMP_ALLOCATOR_TEMP_GUARD(); if r == nil && n > 0 { return E_POINTER }; entries := ([^]DIFILEEFFECT)(r)[:n] if r != nil else nil; return ff_write_effects_to_file(wstr_to_utf8_temp(f), entries, fl) }
@(private) dev8w_build_action_map :: proc "stdcall" (this: ^IDirectInputDevice8W, a: LPVOID, u: LPCWSTR, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return am_build_action_map_w(s.kind, s.guid, &s.props, &s.data_format, cast(^DIACTIONFORMATW)a, u, fl) }
@(private) dev8w_set_action_map :: proc "stdcall" (this: ^IDirectInputDevice8W, a: LPVOID, u: LPCWSTR, fl: DWORD) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); sync.mutex_lock(&s.lock); defer sync.mutex_unlock(&s.lock); return am_set_action_map_w(s.kind, &s.props, &s.data_format, cast(^DIACTIONFORMATW)a, u, fl) }
@(private) dev8w_get_image_info :: proc "stdcall" (this: ^IDirectInputDevice8W, i: LPVOID) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); return am_get_image_info_w(s.kind, cast(^DIDEVICEIMAGEINFOHEADERW)i) }

// ============================================================================
// IDirectInputEffect implementation (slots 0..12, delegating to ff_engine.odin)
// ============================================================================

@(private)
eff_push_mix_locked :: proc(dev: ^DirectInputDevice8_Impl, now_ms: u32) {
    sx := (f64(dev.ds_state.left_x) - 127.5) / 127.5
    sy := (f64(dev.ds_state.left_y) - 127.5) / 127.5
    weak, strong, _ := ff_evaluate_motors(&dev.ff, now_ms, sx, sy, 0, 0, dev.props.ff_gain)
    ff_build_and_push_output(&dev.ff, dev.ds_model, dev.ds_state.transport, dev.plat_handle, weak, strong)
}

@(private) eff_query_interface :: proc "stdcall" (this: ^IDirectInputEffect, riid: REFIID, ppv: ^LPVOID) -> HRESULT {
    if ppv == nil || riid == nil { return E_POINTER }
    if riid^ == IID_IUnknown || riid^ == IID_IDirectInputEffect {
        ppv^ = this
        eff_add_ref(this)
        return S_OK
    }
    ppv^ = nil
    return E_NOINTERFACE
}
@(private) eff_add_ref :: proc "stdcall" (this: ^IDirectInputEffect) -> DWORD { return DWORD(sync.atomic_add(&(cast(^DirectInputEffect_Impl)this).ref_count, 1) + 1) }
@(private) eff_release :: proc "stdcall" (this: ^IDirectInputEffect) -> DWORD {
    context = runtime.default_context()
    s := cast(^DirectInputEffect_Impl)this
    rem := sync.atomic_sub(&s.ref_count, 1) - 1
    if rem <= 0 {
        dev := s.device
        if dev != nil {
            sync.mutex_lock(&dev.lock)
            ff_unregister_effect(&dev.ff, &s.iface)
            sync.mutex_unlock(&dev.lock)
        }
        ff_destroy_playback_state(&s.state)
        free(s)
        sync.atomic_sub(&g_live_objects, 1)
        if dev != nil {
            dev8_release(dev)
        }
        return 0
    }
    return DWORD(rem)
}
@(private) eff_initialize :: proc "stdcall" (this: ^IDirectInputEffect, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT {
    context = runtime.default_context()
    if g == nil { return E_POINTER }
    if _, ok := ff_lookup_effect_meta(g^); !ok { return DIERR_DEVICENOTREG }
    self := cast(^DirectInputEffect_Impl)this
    sync.mutex_lock(&self.device.lock)
    defer sync.mutex_unlock(&self.device.lock)
    ff_init_default_params(&self.state, g^)
    return DI_OK
}
@(private) eff_get_guid :: proc "stdcall" (this: ^IDirectInputEffect, pguid: ^GUID) -> HRESULT {
    if pguid == nil { return E_POINTER }
    pguid^ = (cast(^DirectInputEffect_Impl)this).state.params.guid
    return DI_OK
}
@(private) eff_get_params :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    sync.mutex_lock(&self.device.lock)
    defer sync.mutex_unlock(&self.device.lock)
    return ff_get_params(&self.state, p, f)
}
@(private) eff_set_params :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    dev := self.device
    sync.mutex_lock(&dev.lock)
    defer sync.mutex_unlock(&dev.lock)
    hr := ff_apply_params(&self.state, p, f)
    if DI_FAILED(hr) { return hr }
    now_ms := b.platform_tick_ms()
    if (f & DIEP_START) != 0 {
        hr = ff_start_effect(&dev.ff, &self.state, self.state.iterations if self.state.iterations > 0 else 1, 0, now_ms)
        if DI_FAILED(hr) { return hr }
        eff_push_mix_locked(dev, now_ms)
    } else if self.state.playing {
        if (f & DIEP_NORESTART) == 0 {
            self.state.start_ms = now_ms
        }
        eff_push_mix_locked(dev, now_ms)
    }
    return DI_OK
}
@(private) eff_start :: proc "stdcall" (this: ^IDirectInputEffect, it: DWORD, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    dev := self.device
    sync.mutex_lock(&dev.lock)
    defer sync.mutex_unlock(&dev.lock)
    now_ms := b.platform_tick_ms()
    hr := ff_start_effect(&dev.ff, &self.state, it, f, now_ms)
    if DI_FAILED(hr) { return hr }
    eff_push_mix_locked(dev, now_ms)
    return DI_OK
}
@(private) eff_stop :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    dev := self.device
    sync.mutex_lock(&dev.lock)
    defer sync.mutex_unlock(&dev.lock)
    ff_stop_effect(&self.state)
    eff_push_mix_locked(dev, b.platform_tick_ms())
    return DI_OK
}
@(private) eff_get_status :: proc "stdcall" (this: ^IDirectInputEffect, out: ^DWORD) -> HRESULT {
    if out == nil { return E_POINTER }
    self := cast(^DirectInputEffect_Impl)this
    flags := DWORD(0)
    if self.state.playing {
        flags |= DIEGES_PLAYING
    }
    out^ = flags
    return DI_OK
}
@(private) eff_download :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT {
    (cast(^DirectInputEffect_Impl)this).state.downloaded = true
    return DI_OK
}
@(private) eff_unload :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT {
    self := cast(^DirectInputEffect_Impl)this
    self.state.downloaded = false
    self.state.playing = false
    return DI_OK
}
@(private) eff_escape :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    dev := self.device
    sync.mutex_lock(&dev.lock)
    defer sync.mutex_unlock(&dev.lock)
    return ff_escape(&dev.ff, dev.ds_model, dev.ds_state.transport, dev.plat_handle, p)
}

// ============================================================================
// Synthetic injection & output inspection helpers for testing / HID writers
// ============================================================================

inject_keyboard_event :: proc(dev: ^IDirectInputDevice8A, dik: BYTE, pressed: bool, timestamp: DWORD) {
    self := dev8_from_a(dev)
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    val := BYTE(0x80) if pressed else BYTE(0x00)
    changed := self.kbd_state.keys[dik] != val
    self.kbd_state.keys[dik] = val
    if self.props.buffer_size > 0 {
        if push_buffered_event_locked(self, DWORD(dik), DWORD(val), timestamp) {
            changed = true
        }
    }
    if changed && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
}

inject_dualshock_report :: proc(dev: ^IDirectInputDevice8A, report: []u8) -> bool {
    self := dev8_from_a(dev)
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    if self.kind != .Gamepad {
        return false
    }
    prev := self.ds_state
    ok := false
    switch self.ds_model {
    case .DualShock4:
        ok = b.parse_ds4_report(report, &self.ds_state)
    case .DualSense:
        ok = b.parse_dualsense_report(report, &self.ds_state)
    case .GenericHID, .XInputPassthrough, .Unknown:
        return false
    }
    if ok && self.ds_state != prev {
        _ = emit_gamepad_buffer_diffs_locked(self, &prev, &self.ds_state, b.platform_tick_ms())
        self.prev_poll_ds = self.ds_state
        self.has_prev_poll_ds = true
        if self.event_handle != nil {
            b.signal_event(self.event_handle)
        }
    }
    return ok
}

get_last_ds4_output_report :: proc(dev: ^IDirectInputDevice8A) -> []u8 {
    self := dev8_from_a(dev)
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    return ff_get_last_output_report(&self.ff)
}

inject_mouse_delta :: proc(dev: ^IDirectInputDevice8A, dx, dy, dz: LONG) {
    self := dev8_from_a(dev)
    sync.mutex_lock(&self.lock)
    defer sync.mutex_unlock(&self.lock)
    if self.kind != .Mouse {
        return
    }
    self.mouse_state.dx += dx
    self.mouse_state.dy += dy
    self.mouse_state.dz += dz
    ts := b.platform_tick_ms()
    if dx != 0 { _ = push_buffered_event_locked(self, 0, DWORD(dx), ts) }
    if dy != 0 { _ = push_buffered_event_locked(self, 4, DWORD(dy), ts) }
    if dz != 0 { _ = push_buffered_event_locked(self, 8, DWORD(dz), ts) }
    if (dx != 0 || dy != 0 || dz != 0) && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
}
