package dinput8

import "base:runtime"
import "core:mem"
import "core:strings"
import "core:sync"
import b "../backend"

// ============================================================================
// Private COM object implementations (thread-safe atomic refcounting)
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
DirectInput8_Impl :: struct {
    iface_a:     IDirectInput8A,
    iface_w:     IDirectInput8W,
    iface_jc:    IDirectInputJoyConfig8,
    ref_count:   i32,
    initialized: bool,
    version:     DWORD,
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

    acquired:         bool,
    coop_flags:       DWORD,
    hwnd:             HWND,
    event_handle:     HANDLE,
    data_format:      Compiled_Data_Format,
    buffer_size:      DWORD,
    axis_mode:        DWORD,
    range_min:        LONG,
    range_max:        LONG,
    deadzone:         DWORD,
    saturation:       DWORD,
    ff_gain:          DWORD,
    ff_actuators:     bool,
    sequence:         DWORD,

    kbd_state:        b.Raw_Keyboard_State,
    mouse_state:      b.Raw_Mouse_State,
    ds_state:         b.DualShock_State,
    last_ds4_usb_out: [32]u8,
    last_ds4_bt_out:  [78]u8,
    last_ds5_out:     [48]u8,
    ds4_out_len:      int,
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
    guid:      GUID,
    gain:      DWORD, // 0..10000
    magnitude: DWORD, // 0..10000
    playing:   bool,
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
device_names :: proc "contextless" (kind: b.Device_Kind, ds_model: b.Controller_Model) -> (inst_name, prod_name: string, dev_type: DWORD) {
    switch kind {
    case .Keyboard:
        return "Keyboard", "dinput8-odin Keyboard", DI8DEVTYPE_KEYBOARD | (DI8DEVTYPEKEYBOARD_PCENH << 8)
    case .Mouse:
        return "Mouse", "dinput8-odin Mouse", DI8DEVTYPE_MOUSE | (DI8DEVTYPEMOUSE_TRADITIONAL << 8)
    case .Gamepad:
        switch ds_model {
        case .DualShock4:
            return "DualShock 4", "Sony DualShock 4 Wireless Controller", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .DualSense:
            return "DualSense", "Sony DualSense Wireless Controller", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        case .Unknown:
            return "Gamepad", "dinput8-odin Gamepad", DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        }
    case .Unknown:
        return "Unknown Device", "dinput8-odin Device", DI8DEVTYPE_DEVICE
    }
    return "Unknown Device", "dinput8-odin Device", DI8DEVTYPE_DEVICE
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
    g := GUID_DualShock4 if model == .DualShock4 else GUID_DualSense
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
    return .Unknown, 0, false
}

@(private)
gamepad_product_guid :: proc "contextless" (fallback: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model) -> GUID {
    if kind == .Gamepad {
        if ds_model == .DualShock4 {
            return GUID_DualShock4
        }
        if ds_model == .DualSense {
            return GUID_DualSense
        }
    }
    return fallback
}

@(private)
fill_device_instance_a :: proc "contextless" (guid: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model, out: ^DIDEVICEINSTANCEA) {
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz if sz > 0 else size_of(DIDEVICEINSTANCEA)
    out.guidInstance = guid
    out.guidProduct = gamepad_product_guid(guid, kind, ds_model)
    iname, pname, dtype := device_names(kind, ds_model)
    out.dwDevType = dtype
    out.wUsagePage, out.wUsage = device_hid_usage(kind)
    copy_ascii_name(out.tszInstanceName[:], iname)
    copy_ascii_name(out.tszProductName[:], pname)
}

@(private)
fill_device_instance_w :: proc "contextless" (guid: GUID, kind: b.Device_Kind, ds_model: b.Controller_Model, out: ^DIDEVICEINSTANCEW) {
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz if sz > 0 else size_of(DIDEVICEINSTANCEW)
    out.guidInstance = guid
    out.guidProduct = gamepad_product_guid(guid, kind, ds_model)
    iname, pname, dtype := device_names(kind, ds_model)
    out.dwDevType = dtype
    out.wUsagePage, out.wUsage = device_hid_usage(kind)
    copy_utf16_name(out.tszInstanceName[:], iname)
    copy_utf16_name(out.tszProductName[:], pname)
}

@(private)
Gamepad_Axis_Desc :: struct {
    guid: GUID,
    ofs:  DWORD,
    name: string,
}

@(private)
g_gamepad_axes := [6]Gamepad_Axis_Desc{
    {GUID_XAxis,  0,  "Left Stick X"},
    {GUID_YAxis,  4,  "Left Stick Y"},
    {GUID_ZAxis,  8,  "Right Stick X"},
    {GUID_RzAxis, 16, "Right Stick Y"},
    {GUID_RxAxis, 12, "L2 Trigger"},
    {GUID_RyAxis, 20, "R2 Trigger"},
}

@(private)
g_mouse_axes := [3]Gamepad_Axis_Desc{
    {GUID_XAxis, 0, "X Axis"},
    {GUID_YAxis, 4, "Y Axis"},
    {GUID_ZAxis, 8, "Wheel"},
}

@(private)
g_ds4_button_names := [14]string{
    "Square", "Cross", "Circle", "Triangle",
    "L1", "R1", "L2", "R2",
    "Share", "Options", "L3", "R3",
    "PS", "Touchpad",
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

new_direct_input_8 :: proc(version: DWORD) -> ^DirectInput8_Impl {
    impl := new(DirectInput8_Impl)
    impl.iface_a.lpVtbl = &g_di8a_vtbl
    impl.iface_w.lpVtbl = &g_di8w_vtbl
    impl.iface_jc.lpVtbl = &g_jc8_vtbl
    impl.ref_count = 1
    impl.initialized = true
    impl.version = version
    sync.atomic_add(&g_live_objects, 1)
    return impl
}

new_class_factory :: proc() -> ^IClassFactory {
    cf := new(ClassFactory_Impl)
    cf.iface.lpVtbl = &g_cf_vtbl
    cf.ref_count = 1
    sync.atomic_add(&g_live_objects, 1)
    return &cf.iface
}

@(private)
resolve_device_guid :: proc(guid: GUID) -> (kind: b.Device_Kind, model: b.Controller_Model, vid, pid: u16, joystick_id: DWORD, path: string, ok: bool) {
    if guid == GUID_SysKeyboard {
        return .Keyboard, .Unknown, 0, 0, 0, "", true
    } else if guid == GUID_SysMouse {
        return .Mouse, .Unknown, 0, 0, 0, "", true
    } else if pad_model, model_index, is_pad := parse_gamepad_instance_guid(guid); is_pad {
        pads := b.enumerate_gamepads(context.temp_allocator)
        seen := 0
        for p, global_idx in pads {
            if p.model == pad_model {
                if seen == model_index {
                    return .Gamepad, pad_model, p.vid, p.pid, DWORD(global_idx), strings.clone(p.path), true
                }
                seen += 1
            }
        }
        // Preserve virtual fallback for index 0 when no hardware pad of that model is attached
        // (used by synthetic report-injection tests); reject out-of-range indices.
        if model_index == 0 && seen == 0 {
            default_pid := b.DS4_PID_V2 if pad_model == .DualShock4 else b.DUALSENSE_PID
            return .Gamepad, pad_model, b.SONY_VENDOR_ID, default_pid, 0, "", true
        }
        return .Unknown, .Unknown, 0, 0, 0, "", false
    }
    return .Unknown, .Unknown, 0, 0, 0, "", false
}

@(private)
create_device_impl :: proc(parent: ^DirectInput8_Impl, guid: GUID) -> (^DirectInputDevice8_Impl, HRESULT) {
    kind, model, vid, pid, joystick_id, path, ok := resolve_device_guid(guid)
    if !ok {
        return nil, DIERR_DEVICENOTREG
    }
    dev := new(DirectInputDevice8_Impl)
    dev.iface_a.lpVtbl = &g_dev8a_vtbl
    dev.iface_w.lpVtbl = &g_dev8w_vtbl
    dev.ref_count    = 1
    dev.parent       = parent
    dev.guid         = guid
    dev.kind         = kind
    dev.ds_model     = model
    dev.vid          = vid
    dev.pid          = pid
    dev.joystick_id  = joystick_id
    dev.device_path  = path
    dev.buffer_size  = DEFAULT_BUFFER_SIZE
    dev.axis_mode    = DIPROPAXISMODE_REL if kind == .Mouse else DIPROPAXISMODE_ABS
    dev.range_min    = DEFAULT_RANGE_MIN
    dev.range_max    = DEFAULT_RANGE_MAX
    dev.deadzone     = DEFAULT_DEADZONE
    dev.saturation   = DEFAULT_SATURATION
    dev.ff_gain      = 10000
    dev.ff_actuators = true
    dev.events       = make([dynamic]DIDEVICEOBJECTDATA)
    if kind == .Gamepad {
        dev.ds_state.model    = model
        dev.ds_state.left_x   = 128
        dev.ds_state.left_y   = 128
        dev.ds_state.right_x  = 128
        dev.ds_state.right_y  = 128
        dev.ds_state.dpad_hat = 8 // neutral
    }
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
    dev, hr := create_device_impl(di8_from_a(this), rguid^)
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
    dev, hr := create_device_impl(di8_from_w(this), rguid^)
    dbg_log_hex2("IDirectInput8W::CreateDevice rguid=", rguid.Data1, " hr=", u32(hr))
    if DI_FAILED(hr) { return hr }
    out^ = &dev.iface_w
    return DI_OK
}

@(private)
enum_dev_matches :: proc "contextless" (dwDevType, cls, typ: DWORD, kind: b.Device_Kind) -> bool {
    req := dwDevType & 0xFF
    if req == DI8DEVCLASS_ALL || req == cls || req == typ {
        return true
    }
    if kind == .Gamepad && (req == DI8DEVTYPE_JOYSTICK || req == DI8DEVTYPE_GAMEPAD) {
        return true
    }
    return false
}

@(private)
di8a_enum_devices :: proc "stdcall" (this: ^IDirectInput8A, dwDevType: DWORD, cb: DIENUMDEVICESCALLBACKA, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex2("EnumDevicesA called devType=", dwDevType, " flags=", dwFlags)
    if cb == nil { return E_POINTER }

    attached_only := (dwFlags & DIEDFL_ATTACHEDONLY) != 0
    ff_only := (dwFlags & DIEDFL_FORCEFEEDBACK) != 0

    if !ff_only {
        sys_candidates := [2]struct{ guid: GUID, kind: b.Device_Kind, cls: DWORD, typ: DWORD }{
            {GUID_SysKeyboard, .Keyboard, DI8DEVCLASS_KEYBOARD, DI8DEVTYPE_KEYBOARD},
            {GUID_SysMouse,    .Mouse,    DI8DEVCLASS_POINTER,  DI8DEVTYPE_MOUSE},
        }
        for c in sys_candidates {
            if enum_dev_matches(dwDevType, c.cls, c.typ, c.kind) {
                inst: DIDEVICEINSTANCEA
                fill_device_instance_a(c.guid, c.kind, .Unknown, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        }
    }

    if enum_dev_matches(dwDevType, DI8DEVCLASS_GAMECTRL, DI8DEVTYPE_GAMEPAD, .Gamepad) {
        if attached_only {
            pads := b.enumerate_gamepads(context.temp_allocator)
            ds4_idx := u16(0)
            ds5_idx := u16(0)
            for p in pads {
                idx: u16
                if p.model == .DualShock4 {
                    idx = ds4_idx
                    ds4_idx += 1
                } else {
                    idx = ds5_idx
                    ds5_idx += 1
                }
                guid := gamepad_instance_guid(p.model, idx)
                inst: DIDEVICEINSTANCEA
                fill_device_instance_a(guid, .Gamepad, p.model, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        } else {
            pad_candidates := [2]struct{ guid: GUID, model: b.Controller_Model }{
                {GUID_DualShock4, .DualShock4},
                {GUID_DualSense,  .DualSense},
            }
            for c in pad_candidates {
                inst: DIDEVICEINSTANCEA
                fill_device_instance_a(c.guid, .Gamepad, c.model, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        }
    }
    return DI_OK
}

@(private)
di8w_enum_devices :: proc "stdcall" (this: ^IDirectInput8W, dwDevType: DWORD, cb: DIENUMDEVICESCALLBACKW, pvRef: LPVOID, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex2("EnumDevicesW called devType=", dwDevType, " flags=", dwFlags)
    if cb == nil { return E_POINTER }

    attached_only := (dwFlags & DIEDFL_ATTACHEDONLY) != 0
    ff_only := (dwFlags & DIEDFL_FORCEFEEDBACK) != 0

    if !ff_only {
        sys_candidates := [2]struct{ guid: GUID, kind: b.Device_Kind, cls: DWORD, typ: DWORD }{
            {GUID_SysKeyboard, .Keyboard, DI8DEVCLASS_KEYBOARD, DI8DEVTYPE_KEYBOARD},
            {GUID_SysMouse,    .Mouse,    DI8DEVCLASS_POINTER,  DI8DEVTYPE_MOUSE},
        }
        for c in sys_candidates {
            if enum_dev_matches(dwDevType, c.cls, c.typ, c.kind) {
                inst: DIDEVICEINSTANCEW
                fill_device_instance_w(c.guid, c.kind, .Unknown, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        }
    }

    if enum_dev_matches(dwDevType, DI8DEVCLASS_GAMECTRL, DI8DEVTYPE_GAMEPAD, .Gamepad) {
        if attached_only {
            pads := b.enumerate_gamepads(context.temp_allocator)
            ds4_idx := u16(0)
            ds5_idx := u16(0)
            for p in pads {
                idx: u16
                if p.model == .DualShock4 {
                    idx = ds4_idx
                    ds4_idx += 1
                } else {
                    idx = ds5_idx
                    ds5_idx += 1
                }
                guid := gamepad_instance_guid(p.model, idx)
                inst: DIDEVICEINSTANCEW
                fill_device_instance_w(guid, .Gamepad, p.model, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        } else {
            pad_candidates := [2]struct{ guid: GUID, model: b.Controller_Model }{
                {GUID_DualShock4, .DualShock4},
                {GUID_DualSense,  .DualSense},
            }
            for c in pad_candidates {
                inst: DIDEVICEINSTANCEW
                fill_device_instance_w(c.guid, .Gamepad, c.model, &inst)
                if cb(&inst, pvRef) == DIENUM_STOP { return DI_OK }
            }
        }
    }
    return DI_OK
}

@(private)
di8_get_device_status :: proc "stdcall" (rguid: REFGUID) -> HRESULT {
    context = runtime.default_context()
    if rguid == nil {
        b.platform_debug_log("IDirectInput8::GetDeviceStatus -> E_POINTER")
        return E_POINTER
    }
    dbg_log_hex("IDirectInput8::GetDeviceStatus rguid=", rguid.Data1)
    g := rguid^
    if g == GUID_SysKeyboard || g == GUID_SysMouse {
        return DI_OK
    }
    if pad_model, model_index, is_pad := parse_gamepad_instance_guid(g); is_pad {
        pads := b.enumerate_gamepads(context.temp_allocator)
        count := 0
        for p in pads {
            if p.model == pad_model {
                count += 1
            }
        }
        return DI_OK if model_index < count else DI_NOTATTACHED
    }
    return DI_NOTATTACHED
}

@(private) di8a_get_device_status :: proc "stdcall" (this: ^IDirectInput8A, rguid: REFGUID) -> HRESULT { return di8_get_device_status(rguid) }
@(private) di8w_get_device_status :: proc "stdcall" (this: ^IDirectInput8W, rguid: REFGUID) -> HRESULT { return di8_get_device_status(rguid) }
@(private) di8a_run_control_panel :: proc "stdcall" (this: ^IDirectInput8A, hwnd: HWND, flags: DWORD) -> HRESULT { return DI_OK }
@(private) di8w_run_control_panel :: proc "stdcall" (this: ^IDirectInput8W, hwnd: HWND, flags: DWORD) -> HRESULT { return DI_OK }

@(private)
di8_initialize :: proc "stdcall" (self: ^DirectInput8_Impl, ver: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("IDirectInput8::Initialize ver=", ver)
    if ver != DIRECTINPUT_VERSION { return DIERR_OLDDIRECTINPUTVERSION }
    self.initialized = true
    self.version = ver
    return DI_OK
}

@(private) di8a_initialize :: proc "stdcall" (this: ^IDirectInput8A, h: HINSTANCE, ver: DWORD) -> HRESULT { return di8_initialize(di8_from_a(this), ver) }
@(private) di8w_initialize :: proc "stdcall" (this: ^IDirectInput8W, h: HINSTANCE, ver: DWORD) -> HRESULT { return di8_initialize(di8_from_w(this), ver) }
@(private) di8a_find_device :: proc "stdcall" (this: ^IDirectInput8A, cls: REFGUID, name: LPCSTR, out: ^GUID) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8A::FindDevice called"); return DIERR_OBJECTNOTFOUND }
@(private) di8w_find_device :: proc "stdcall" (this: ^IDirectInput8W, cls: REFGUID, name: LPCWSTR, out: ^GUID) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8W::FindDevice called"); return DIERR_OBJECTNOTFOUND }
@(private) di8a_enum_devices_by_semantics :: proc "stdcall" (this: ^IDirectInput8A, u: LPCSTR, af: LPVOID, cb: LPVOID, ref: LPVOID, f: DWORD) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8A::EnumDevicesBySemantics called"); return E_NOTIMPL }
@(private) di8w_enum_devices_by_semantics :: proc "stdcall" (this: ^IDirectInput8W, u: LPCWSTR, af: LPVOID, cb: LPVOID, ref: LPVOID, f: DWORD) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8W::EnumDevicesBySemantics called"); return E_NOTIMPL }
@(private) di8a_configure_devices :: proc "stdcall" (this: ^IDirectInput8A, cb: LPVOID, p: LPVOID, f: DWORD, ref: LPVOID) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8A::ConfigureDevices called"); return E_NOTIMPL }
@(private) di8w_configure_devices :: proc "stdcall" (this: ^IDirectInput8W, cb: LPVOID, p: LPVOID, f: DWORD, ref: LPVOID) -> HRESULT { context = runtime.default_context(); b.platform_debug_log("IDirectInput8W::ConfigureDevices called"); return E_NOTIMPL }

// ============================================================================
// IDirectInputJoyConfig8 implementation
// ============================================================================

@(private)
jc_query_interface :: proc "stdcall" (this: ^IDirectInputJoyConfig8, riid: REFIID, ppvOut: ^LPVOID) -> HRESULT {
    return di8_qi(di8_from_jc(this), riid, ppvOut)
}

@(private)
jc_add_ref :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD {
    return DWORD(sync.atomic_add(&di8_from_jc(this).ref_count, 1) + 1)
}

@(private)
jc_release :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> DWORD {
    context = runtime.default_context()
    return di8_release(di8_from_jc(this))
}

@(private)
jc_acquire :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::Acquire called")
    return DI_OK
}

@(private)
jc_unacquire :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::Unacquire called")
    return DI_OK
}

@(private)
jc_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("JoyConfig8::SetCooperativeLevel flags=", dwFlags)
    return DI_OK
}

@(private)
jc_send_notify :: proc "stdcall" (this: ^IDirectInputJoyConfig8) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::SendNotify called")
    return DI_OK
}

@(private)
jc_enum_types :: proc "stdcall" (this: ^IDirectInputJoyConfig8, cb: LPDIJOYTYPECALLBACK, pvRef: LPVOID) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::EnumTypes called")
    if cb != nil {
        name := [?]WCHAR{'V','I','D','_','0','5','4','C','&','P','I','D','_','0','9','C','C', 0}
        _ = cb(&name[0], pvRef)
    }
    return DI_OK
}

@(private)
jc_get_type_info :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("JoyConfig8::GetTypeInfo flags=", dwFlags)
    if pjti == nil || pjti.dwSize < size_of(DIJOYTYPEINFO_DX5) {
        return DIERR_INVALIDPARAM
    }
    sz := pjti.dwSize
    clear_sz := min(int(sz), size_of(DIJOYTYPEINFO))
    mem.zero(pjti, clear_sz)
    pjti.dwSize = sz
    pjti.hws.dwFlags = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
    pjti.hws.dwNumButtons = 14
    copy_utf16_name(pjti.wszDisplayName[:], "Sony DualShock 4 Wireless Controller")
    if sz >= size_of(DIJOYTYPEINFO_DX6) {
        copy_utf16_name(pjti.wszHardwareId[:], "HID\\VID_054C&PID_09CC")
    }
    return DI_OK
}

@(private)
jc_set_type_info :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, pjti: ^DIJOYTYPEINFO, dwFlags: DWORD, pwszNewName: LPCWSTR) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::SetTypeInfo called")
    return E_NOTIMPL
}

@(private)
jc_delete_type :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::DeleteType called")
    return E_NOTIMPL
}

@(private)
jc_get_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex2("JoyConfig8::GetConfig idJoy=", idJoy, " flags=", dwFlags)
    if pjc == nil || pjc.dwSize < size_of(DIJOYCONFIG_DX5) {
        b.platform_debug_log("JoyConfig8::GetConfig -> DIERR_INVALIDPARAM")
        return DIERR_INVALIDPARAM
    }
    pads := b.enumerate_gamepads(context.temp_allocator)
    if int(idJoy) >= len(pads) {
        b.platform_debug_log("JoyConfig8::GetConfig -> DIERR_NOMOREITEMS")
        return DIERR_NOMOREITEMS
    }
    pad := pads[idJoy]
    model_idx := u16(0)
    for i in 0 ..< int(idJoy) {
        if pads[i].model == pad.model {
            model_idx += 1
        }
    }
    sz := pjc.dwSize
    clear_sz := min(int(sz), size_of(DIJOYCONFIG))
    mem.zero(pjc, clear_sz)
    pjc.dwSize = sz
    pjc.guidInstance = gamepad_instance_guid(pad.model, model_idx)
    if pad.model == .DualShock4 {
        copy_utf16_name(pjc.wszType[:], "VID_054C&PID_09CC")
    } else {
        copy_utf16_name(pjc.wszType[:], "VID_054C&PID_0CE6")
    }
    pjc.hwc.hws.dwFlags = JOY_HWS_ISGAMEPAD | JOY_HWS_HASZ | JOY_HWS_HASR | JOY_HWS_HASPOV
    pjc.hwc.hws.dwNumButtons = 14
    pjc.hwc.dwUsageSettings = JOY_US_PRESENT
    pjc.hwc.dwType = JOY_HW_CUSTOM
    pjc.dwGain = 10000
    copy_utf16_name(pjc.wszCallout[:], "")
    b.platform_debug_log("JoyConfig8::GetConfig -> DI_OK")
    return DI_OK
}

@(private)
jc_set_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT, pjc: ^DIJOYCONFIG, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("JoyConfig8::SetConfig idJoy=", idJoy)
    return DI_OK
}

@(private)
jc_delete_config :: proc "stdcall" (this: ^IDirectInputJoyConfig8, idJoy: UINT) -> HRESULT {
    context = runtime.default_context()
    dbg_log_hex("JoyConfig8::DeleteConfig idJoy=", idJoy)
    return E_NOTIMPL
}

@(private)
jc_get_user_values :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::GetUserValues called")
    if pjuv == nil || pjuv.dwSize < 4 {
        return DIERR_INVALIDPARAM
    }
    sz := pjuv.dwSize
    clear_sz := min(int(sz), size_of(DIJOYUSERVALUES))
    mem.zero(pjuv, clear_sz)
    pjuv.dwSize = sz
    return DI_OK
}

@(private)
jc_set_user_values :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pjuv: ^DIJOYUSERVALUES, dwFlags: DWORD) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::SetUserValues called")
    return DI_OK
}

@(private)
jc_add_new_hardware :: proc "stdcall" (this: ^IDirectInputJoyConfig8, hwnd: HWND, rguid: REFGUID) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::AddNewHardware called")
    return E_NOTIMPL
}

@(private)
jc_open_type_key :: proc "stdcall" (this: ^IDirectInputJoyConfig8, pwszType: LPCWSTR, sam: DWORD, phkey: ^HANDLE) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::OpenTypeKey called")
    return E_NOTIMPL
}

@(private)
jc_open_app_status_key :: proc "stdcall" (this: ^IDirectInputJoyConfig8, phkey: ^HANDLE) -> HRESULT {
    context = runtime.default_context()
    b.platform_debug_log("JoyConfig8::OpenAppStatusKey called")
    return E_NOTIMPL
}

// ============================================================================
// IDirectInputDevice8 shared helpers
// ============================================================================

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
            b.platform_close_device(self.plat_handle)
            self.plat_handle = nil
        }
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
    if self.acquired {
        return S_FALSE
    }
    if (self.coop_flags & DISCL_FOREGROUND) != 0 && !b.platform_is_window_foreground(self.hwnd) {
        return DIERR_OTHERAPPHASPRIO
    }
    if self.plat_handle == nil {
        self.plat_handle = b.platform_open_device(self.kind, self.ds_model, self.device_path)
    }
    if self.plat_handle != nil && self.event_handle != nil {
        b.platform_set_event_notification(self.plat_handle, self.event_handle)
    }
    self.acquired = true
    return DI_OK
}

@(private)
dev8_unacquire :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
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
dev8_set_event_notification :: proc(self: ^DirectInputDevice8_Impl, h: HANDLE) -> HRESULT {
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
dev8_poll :: proc(self: ^DirectInputDevice8_Impl) -> HRESULT {
    if !self.acquired {
        return DIERR_NOTACQUIRED
    }
    if self.plat_handle == nil {
        return DI_NOEFFECT
    }
    tmp_ev := make([dynamic]b.Raw_Event, 0, 8, context.temp_allocator)
    changed := false
    switch self.kind {
    case .Keyboard:
        prev := self.kbd_state
        b.platform_poll_keyboard(self.plat_handle, &self.kbd_state, &tmp_ev if self.buffer_size > 0 else nil)
        if self.kbd_state != prev {
            changed = true
        }
    case .Mouse:
        delta: b.Raw_Mouse_State
        b.platform_poll_mouse(self.plat_handle, &delta, &tmp_ev if self.buffer_size > 0 else nil)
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
        }
    case .Unknown:
        return DI_NOEFFECT
    }
    if len(tmp_ev) > 0 {
        changed = true
    }
    for e in tmp_ev {
        if self.buffer_size > 0 && u32(len(self.events)) < self.buffer_size {
            self.sequence += 1
            append(&self.events, DIDEVICEOBJECTDATA{
                dwOfs       = e.offset,
                dwData      = e.data,
                dwTimeStamp = e.timestamp,
                dwSequence  = self.sequence,
            })
        }
    }
    if changed && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
    return DI_OK
}

@(private)
dev8_get_caps :: proc "stdcall" (self: ^DirectInputDevice8_Impl, caps: ^DIDEVCAPS) -> HRESULT {
    if caps == nil || caps.dwSize < size_of(DIDEVCAPS) { return DIERR_INVALIDPARAM }
    sz := caps.dwSize
    caps^ = {}
    caps.dwSize = sz
    caps.dwFlags = DIDC_ATTACHED
    switch self.kind {
    case .Keyboard:
        caps.dwDevType = DI8DEVTYPE_KEYBOARD | (DI8DEVTYPEKEYBOARD_PCENH << 8)
        caps.dwButtons = 128
    case .Mouse:
        caps.dwDevType = DI8DEVTYPE_MOUSE | (DI8DEVTYPEMOUSE_TRADITIONAL << 8)
        caps.dwAxes = 3
        caps.dwButtons = 8
    case .Gamepad:
        caps.dwDevType = DI8DEVTYPE_GAMEPAD | (DI8DEVTYPEGAMEPAD_STANDARD << 8)
        caps.dwFlags |= DIDC_FORCEFEEDBACK
        caps.dwAxes = 6
        caps.dwButtons = 14
        caps.dwPOVs = 1
    case .Unknown:
        caps.dwDevType = DI8DEVTYPE_DEVICE
    }
    return DI_OK
}

@(private)
dev8_get_prop :: proc "stdcall" (self: ^DirectInputDevice8_Impl, prop: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT {
    if pdiph == nil || pdiph.dwHeaderSize != size_of(DIPROPHEADER) { return DIERR_INVALIDPARAM }
    switch prop {
    case DIPROP_BUFFERSIZE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.buffer_size
        return DI_OK
    case DIPROP_AXISMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.axis_mode
        return DI_OK
    case DIPROP_GRANULARITY:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = 1
        return DI_OK
    case DIPROP_RANGE, DIPROP_LOGICALRANGE, DIPROP_PHYSICALRANGE:
        if pdiph.dwSize < size_of(DIPROPRANGE) { return DIERR_INVALIDPARAM }
        pr := cast(^DIPROPRANGE)pdiph
        pr.lMin = self.range_min
        pr.lMax = self.range_max
        return DI_OK
    case DIPROP_DEADZONE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.deadzone
        return DI_OK
    case DIPROP_SATURATION:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.saturation
        return DI_OK
    case DIPROP_FFGAIN:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.ff_gain
        return DI_OK
    case DIPROP_JOYSTICKID:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = self.joystick_id
        return DI_OK
    case DIPROP_VIDPID:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        (cast(^DIPROPDWORD)pdiph).dwData = DWORD(self.vid) | (DWORD(self.pid) << 16)
        return DI_OK
    case DIPROP_INSTANCENAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        iname, _, _ := device_names(self.kind, self.ds_model)
        ps := cast(^DIPROPSTRING)pdiph
        copy_utf16_name(ps.wsz[:], iname)
        return DI_OK
    case DIPROP_PRODUCTNAME:
        if pdiph.dwSize < size_of(DIPROPSTRING) { return DIERR_INVALIDPARAM }
        _, pname, _ := device_names(self.kind, self.ds_model)
        ps := cast(^DIPROPSTRING)pdiph
        copy_utf16_name(ps.wsz[:], pname)
        return DI_OK
    case DIPROP_GUIDANDPATH:
        if pdiph.dwSize < size_of(DIPROPGUIDANDPATH) { return DIERR_INVALIDPARAM }
        pg := cast(^DIPROPGUIDANDPATH)pdiph
        pg.guidClass = self.guid
        copy_utf16_name(pg.wszPath[:], self.device_path)
        return DI_OK
    }
    return DIERR_UNSUPPORTED
}

@(private)
dev8_set_prop :: proc "stdcall" (self: ^DirectInputDevice8_Impl, prop: uintptr, pdiph: ^DIPROPHEADER) -> HRESULT {
    if pdiph == nil || pdiph.dwHeaderSize != size_of(DIPROPHEADER) { return DIERR_INVALIDPARAM }
    if self.acquired && prop != DIPROP_FFGAIN { return DIERR_OTHERAPPHASPRIO }
    switch prop {
    case DIPROP_BUFFERSIZE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        self.buffer_size = (cast(^DIPROPDWORD)pdiph).dwData
        return DI_OK
    case DIPROP_AXISMODE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        self.axis_mode = (cast(^DIPROPDWORD)pdiph).dwData
        return DI_OK
    case DIPROP_RANGE:
        if pdiph.dwSize < size_of(DIPROPRANGE) { return DIERR_INVALIDPARAM }
        pr := cast(^DIPROPRANGE)pdiph
        self.range_min = pr.lMin
        self.range_max = pr.lMax
        return DI_OK
    case DIPROP_DEADZONE:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        self.deadzone = min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        return DI_OK
    case DIPROP_SATURATION:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        self.saturation = min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        return DI_OK
    case DIPROP_FFGAIN:
        if pdiph.dwSize < size_of(DIPROPDWORD) { return DIERR_INVALIDPARAM }
        self.ff_gain = min((cast(^DIPROPDWORD)pdiph).dwData, 10000)
        return DI_OK
    }
    return DIERR_UNSUPPORTED
}

@(private)
fill_joystate2 :: proc "contextless" (self: ^DirectInputDevice8_Impl, js: ^DIJOYSTATE2) {
    js^ = {}
    js.lX  = b.scale_axis_u8(self.ds_state.left_x,     self.range_min, self.range_max, self.deadzone, self.saturation)
    js.lY  = b.scale_axis_u8(self.ds_state.left_y,     self.range_min, self.range_max, self.deadzone, self.saturation)
    js.lZ  = b.scale_axis_u8(self.ds_state.right_x,    self.range_min, self.range_max, self.deadzone, self.saturation)
    js.lRz = b.scale_axis_u8(self.ds_state.right_y,    self.range_min, self.range_max, self.deadzone, self.saturation)
    js.lRx = b.scale_axis_u8(self.ds_state.l2_trigger, self.range_min, self.range_max, self.deadzone, self.saturation)
    js.lRy = b.scale_axis_u8(self.ds_state.r2_trigger, self.range_min, self.range_max, self.deadzone, self.saturation)

    js.rgdwPOV[0] = b.dpad_hat_to_di_pov(self.ds_state.dpad_hat)
    js.rgdwPOV[1] = 0xFFFFFFFF
    js.rgdwPOV[2] = 0xFFFFFFFF
    js.rgdwPOV[3] = 0xFFFFFFFF

    for i in 0 ..< len(self.ds_state.buttons) {
        js.rgbButtons[i] = self.ds_state.buttons[i]
    }
}

@(private)
dev8_get_state :: proc(self: ^DirectInputDevice8_Impl, cbData: DWORD, lpvData: LPVOID) -> HRESULT {
    if lpvData == nil { return E_POINTER }
    if !self.acquired { return DIERR_NOTACQUIRED }

    // Refresh live OS device state if open.
    _ = dev8_poll(self)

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
            if self.axis_mode == DIPROPAXISMODE_REL {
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
            if self.axis_mode == DIPROPAXISMODE_REL {
                self.mouse_state.dx = 0
                self.mouse_state.dy = 0
                self.mouse_state.dz = 0
            }
            return DI_OK
        } else if cbData == size_of(DIMOUSESTATE2) {
            ms2 := cast(^DIMOUSESTATE2)lpvData
            ms2.lX, ms2.lY, ms2.lZ = self.mouse_state.dx, self.mouse_state.dy, self.mouse_state.dz
            copy(ms2.rgbButtons[:], self.mouse_state.buttons[:8])
            if self.axis_mode == DIPROPAXISMODE_REL {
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
    if pdwInOut == nil || cbObj != size_of(DIDEVICEOBJECTDATA) { return DIERR_INVALIDPARAM }
    if !self.acquired { return DIERR_NOTACQUIRED }

    _ = dev8_poll(self)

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
    }
    return DI_OK
}

@(private)
dev8_enum_objects_a :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMDEVICEOBJECTSCALLBACKA, ref: LPVOID, fl: DWORD) -> HRESULT {
    if cb == nil { return E_POINTER }
    switch self.kind {
    case .Gamepad:
        if fl == DIDFT_ALL || (fl & DIDFT_AXIS) != 0 {
            for a, i in g_gamepad_axes {
                obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = a.guid, dwOfs = a.ofs, dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))}
                copy_ascii_name(obj.tszName[:], a.name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_POV) != 0 {
            obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = GUID_POV, dwOfs = 32, dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(0)}
            copy_ascii_name(obj.tszName[:], "D-Pad")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_BUTTON) != 0 {
            for name, i in g_ds4_button_names {
                obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = GUID_Button, dwOfs = DWORD(48 + i), dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))}
                copy_ascii_name(obj.tszName[:], name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
    case .Mouse:
        if fl == DIDFT_ALL || (fl & DIDFT_AXIS) != 0 {
            for a, i in g_mouse_axes {
                obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = a.guid, dwOfs = a.ofs, dwType = DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))}
                copy_ascii_name(obj.tszName[:], a.name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_BUTTON) != 0 {
            for i in 0 ..< 8 {
                obj := DIDEVICEOBJECTINSTANCEA{dwSize = size_of(DIDEVICEOBJECTINSTANCEA), guidType = GUID_Button, dwOfs = DWORD(12 + i), dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))}
                copy_ascii_name(obj.tszName[:], "Mouse Button")
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
    case .Keyboard, .Unknown:
    }
    return DI_OK
}

@(private)
dev8_enum_objects_w :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMDEVICEOBJECTSCALLBACKW, ref: LPVOID, fl: DWORD) -> HRESULT {
    if cb == nil { return E_POINTER }
    switch self.kind {
    case .Gamepad:
        if fl == DIDFT_ALL || (fl & DIDFT_AXIS) != 0 {
            for a, i in g_gamepad_axes {
                obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = a.guid, dwOfs = a.ofs, dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))}
                copy_utf16_name(obj.tszName[:], a.name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_POV) != 0 {
            obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_POV, dwOfs = 32, dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(0)}
            copy_utf16_name(obj.tszName[:], "D-Pad")
            if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_BUTTON) != 0 {
            for name, i in g_ds4_button_names {
                obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_Button, dwOfs = DWORD(48 + i), dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))}
                copy_utf16_name(obj.tszName[:], name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
    case .Mouse:
        if fl == DIDFT_ALL || (fl & DIDFT_AXIS) != 0 {
            for a, i in g_mouse_axes {
                obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = a.guid, dwOfs = a.ofs, dwType = DIDFT_RELAXIS | DIDFT_MAKEINSTANCE(u32(i))}
                copy_utf16_name(obj.tszName[:], a.name)
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
        if fl == DIDFT_ALL || (fl & DIDFT_BUTTON) != 0 {
            for i in 0 ..< 8 {
                obj := DIDEVICEOBJECTINSTANCEW{dwSize = size_of(DIDEVICEOBJECTINSTANCEW), guidType = GUID_Button, dwOfs = DWORD(12 + i), dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(i))}
                copy_utf16_name(obj.tszName[:], "Mouse Button")
                if cb(&obj, ref) == DIENUM_STOP { return DI_OK }
            }
        }
    case .Keyboard, .Unknown:
    }
    return DI_OK
}

@(private)
dev8_get_object_info_a :: proc "stdcall" (self: ^DirectInputDevice8_Impl, out: ^DIDEVICEOBJECTINSTANCEA, obj: DWORD, how: DWORD) -> HRESULT {
    if out == nil || out.dwSize < size_of(DIDEVICEOBJECTINSTANCEA) { return DIERR_INVALIDPARAM }
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz
    if self.kind == .Gamepad && how == DIPH_BYOFFSET {
        for a, i in g_gamepad_axes {
            if a.ofs == obj {
                out.guidType = a.guid
                out.dwOfs = a.ofs
                out.dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))
                copy_ascii_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if obj == 32 {
            out.guidType = GUID_POV
            out.dwOfs = 32
            out.dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(0)
            copy_ascii_name(out.tszName[:], "D-Pad")
            return DI_OK
        }
        if obj >= 48 && obj < 48 + u32(len(g_ds4_button_names)) {
            idx := int(obj - 48)
            out.guidType = GUID_Button
            out.dwOfs = obj
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(idx))
            copy_ascii_name(out.tszName[:], g_ds4_button_names[idx])
            return DI_OK
        }
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
dev8_get_object_info_w :: proc "stdcall" (self: ^DirectInputDevice8_Impl, out: ^DIDEVICEOBJECTINSTANCEW, obj: DWORD, how: DWORD) -> HRESULT {
    if out == nil || out.dwSize < size_of(DIDEVICEOBJECTINSTANCEW) { return DIERR_INVALIDPARAM }
    sz := out.dwSize
    out^ = {}
    out.dwSize = sz
    if self.kind == .Gamepad && how == DIPH_BYOFFSET {
        for a, i in g_gamepad_axes {
            if a.ofs == obj {
                out.guidType = a.guid
                out.dwOfs = a.ofs
                out.dwType = DIDFT_ABSAXIS | DIDFT_MAKEINSTANCE(u32(i))
                copy_utf16_name(out.tszName[:], a.name)
                return DI_OK
            }
        }
        if obj == 32 {
            out.guidType = GUID_POV
            out.dwOfs = 32
            out.dwType = DIDFT_POV | DIDFT_MAKEINSTANCE(0)
            copy_utf16_name(out.tszName[:], "D-Pad")
            return DI_OK
        }
        if obj >= 48 && obj < 48 + u32(len(g_ds4_button_names)) {
            idx := int(obj - 48)
            out.guidType = GUID_Button
            out.dwOfs = obj
            out.dwType = DIDFT_PSHBUTTON | DIDFT_MAKEINSTANCE(u32(idx))
            copy_utf16_name(out.tszName[:], g_ds4_button_names[idx])
            return DI_OK
        }
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
dev8_enum_effects_a :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMEFFECTSCALLBACKA, ref: LPVOID, t: DWORD) -> HRESULT {
    if cb == nil { return E_POINTER }
    if self.kind != .Gamepad { return DI_OK }
    effs := [2]struct{ guid: GUID, typ: DWORD, name: string }{
        {GUID_ConstantForce, DIEFT_CONSTANTFORCE, "Constant Force"},
        {GUID_Sine,          DIEFT_PERIODIC,      "Sine Wave"},
    }
    for e in effs {
        if t == 0 || (t & 0xFF) == e.typ {
            info := DIEFFECTINFOA{dwSize = size_of(DIEFFECTINFOA), guid = e.guid, dwEffType = e.typ}
            copy_ascii_name(info.tszName[:], e.name)
            if cb(&info, ref) == DIENUM_STOP { return DI_OK }
        }
    }
    return DI_OK
}

@(private)
dev8_enum_effects_w :: proc "stdcall" (self: ^DirectInputDevice8_Impl, cb: DIENUMEFFECTSCALLBACKW, ref: LPVOID, t: DWORD) -> HRESULT {
    if cb == nil { return E_POINTER }
    if self.kind != .Gamepad { return DI_OK }
    effs := [2]struct{ guid: GUID, typ: DWORD, name: string }{
        {GUID_ConstantForce, DIEFT_CONSTANTFORCE, "Constant Force"},
        {GUID_Sine,          DIEFT_PERIODIC,      "Sine Wave"},
    }
    for e in effs {
        if t == 0 || (t & 0xFF) == e.typ {
            info := DIEFFECTINFOW{dwSize = size_of(DIEFFECTINFOW), guid = e.guid, dwEffType = e.typ}
            copy_utf16_name(info.tszName[:], e.name)
            if cb(&info, ref) == DIENUM_STOP { return DI_OK }
        }
    }
    return DI_OK
}

@(private)
dev8_get_effect_info_a :: proc "stdcall" (out: ^DIEFFECTINFOA, g: REFGUID) -> HRESULT {
    if out == nil || g == nil || out.dwSize < size_of(DIEFFECTINFOA) { return DIERR_INVALIDPARAM }
    if g^ == GUID_ConstantForce {
        out.guid = GUID_ConstantForce
        out.dwEffType = DIEFT_CONSTANTFORCE
        copy_ascii_name(out.tszName[:], "Constant Force")
        return DI_OK
    }
    if g^ == GUID_Sine {
        out.guid = GUID_Sine
        out.dwEffType = DIEFT_PERIODIC
        copy_ascii_name(out.tszName[:], "Sine Wave")
        return DI_OK
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
dev8_get_effect_info_w :: proc "stdcall" (out: ^DIEFFECTINFOW, g: REFGUID) -> HRESULT {
    if out == nil || g == nil || out.dwSize < size_of(DIEFFECTINFOW) { return DIERR_INVALIDPARAM }
    if g^ == GUID_ConstantForce {
        out.guid = GUID_ConstantForce
        out.dwEffType = DIEFT_CONSTANTFORCE
        copy_utf16_name(out.tszName[:], "Constant Force")
        return DI_OK
    }
    if g^ == GUID_Sine {
        out.guid = GUID_Sine
        out.dwEffType = DIEFT_PERIODIC
        copy_utf16_name(out.tszName[:], "Sine Wave")
        return DI_OK
    }
    return DIERR_OBJECTNOTFOUND
}

@(private)
apply_effect_params :: proc "contextless" (eff: ^DirectInputEffect_Impl, p: LPVOID, flags: DWORD) {
    if p == nil {
        return
    }
    pe := cast(^DIEFFECT)p
    if pe.dwSize < size_of(DIEFFECT) {
        return
    }
    if flags == 0 || (flags & DIEP_GAIN) != 0 {
        eff.gain = min(pe.dwGain, 10000)
    }
    if (flags == 0 || (flags & DIEP_TYPESPECIFICPARAMS) != 0) && pe.lpvTypeSpecificParams != nil {
        if eff.guid == GUID_ConstantForce && pe.cbTypeSpecificParams >= size_of(DICONSTANTFORCE) {
            cf := cast(^DICONSTANTFORCE)pe.lpvTypeSpecificParams
            mag := cf.lMagnitude if cf.lMagnitude >= 0 else -cf.lMagnitude
            eff.magnitude = min(DWORD(mag), 10000)
        } else if eff.guid == GUID_Sine && pe.cbTypeSpecificParams >= size_of(DIPERIODIC) {
            per := cast(^DIPERIODIC)pe.lpvTypeSpecificParams
            eff.magnitude = min(per.dwMagnitude, 10000)
        }
    }
}

@(private)
dev8_create_effect :: proc(self: ^DirectInputDevice8_Impl, rguid: REFGUID, params: LPVOID, ppdeff: ^^IDirectInputEffect) -> HRESULT {
    if rguid == nil || ppdeff == nil { return E_POINTER }
    ppdeff^ = nil
    eff := new(DirectInputEffect_Impl)
    eff.iface.lpVtbl = &g_effect_vtbl
    eff.ref_count = 1
    eff.device    = self
    eff.guid      = rguid^
    eff.gain      = 10000
    eff.magnitude = 10000
    if params != nil {
        apply_effect_params(eff, params, 0)
    }
    sync.atomic_add(&self.ref_count, 1)
    sync.atomic_add(&g_live_objects, 1)
    ppdeff^ = &eff.iface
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
@(private) dev8a_get_property :: proc "stdcall" (this: ^IDirectInputDevice8A, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { return dev8_get_prop(dev8_from_a(this), p, h) }
@(private) dev8a_set_property :: proc "stdcall" (this: ^IDirectInputDevice8A, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { return dev8_set_prop(dev8_from_a(this), p, h) }
@(private) dev8a_acquire :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_acquire(dev8_from_a(this)) }
@(private) dev8a_unacquire :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_unacquire(dev8_from_a(this)) }
@(private) dev8a_get_device_state :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, data: LPVOID) -> HRESULT { context = runtime.default_context(); return dev8_get_state(dev8_from_a(this), cb, data) }
@(private) dev8a_get_device_data :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, rg: [^]DIDEVICEOBJECTDATA, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_get_data(dev8_from_a(this), cb, rg, n, fl) }
@(private) dev8a_set_data_format :: proc "stdcall" (this: ^IDirectInputDevice8A, df: ^DIDATAFORMAT) -> HRESULT { context = runtime.default_context(); s := dev8_from_a(this); if s.acquired { return DIERR_OTHERAPPHASPRIO }; return compile_data_format(s.kind, df, &s.data_format) }
@(private)
dev8_send_ff_command :: proc(self: ^DirectInputDevice8_Impl, fl: DWORD) -> HRESULT {
    if (fl & DISFFC_SETACTUATORSON) != 0 { self.ff_actuators = true }
    if (fl & DISFFC_SETACTUATORSOFF) != 0 { self.ff_actuators = false }
    if (fl & (DISFFC_STOPALL | DISFFC_RESET | DISFFC_SETACTUATORSOFF)) != 0 {
        update_ds4_rumble_output(self, false, 0, 0)
        push_ds4_rumble_to_hid(self)
    }
    return DI_OK
}

@(private) dev8a_set_event_notification :: proc "stdcall" (this: ^IDirectInputDevice8A, h: HANDLE) -> HRESULT { context = runtime.default_context(); return dev8_set_event_notification(dev8_from_a(this), h) }
@(private) dev8a_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputDevice8A, hw: HWND, fl: DWORD) -> HRESULT { s := dev8_from_a(this); if s.acquired { return DIERR_OTHERAPPHASPRIO }; s.hwnd = hw; s.coop_flags = fl; return DI_OK }
@(private) dev8a_get_object_info :: proc "stdcall" (this: ^IDirectInputDevice8A, o: ^DIDEVICEOBJECTINSTANCEA, obj: DWORD, how: DWORD) -> HRESULT { return dev8_get_object_info_a(dev8_from_a(this), o, obj, how) }
@(private) dev8a_get_device_info :: proc "stdcall" (this: ^IDirectInputDevice8A, d: ^DIDEVICEINSTANCEA) -> HRESULT { if d == nil || d.dwSize < size_of(DIDEVICEINSTANCEA) { return DIERR_INVALIDPARAM }; s := dev8_from_a(this); fill_device_instance_a(s.guid, s.kind, s.ds_model, d); return DI_OK }
@(private) dev8a_run_control_panel :: proc "stdcall" (this: ^IDirectInputDevice8A, hw: HWND, fl: DWORD) -> HRESULT { return DI_OK }
@(private) dev8a_initialize :: proc "stdcall" (this: ^IDirectInputDevice8A, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT { return DI_OK }
@(private) dev8a_create_effect :: proc "stdcall" (this: ^IDirectInputDevice8A, g: REFGUID, e: LPVOID, pp: ^^IDirectInputEffect, o: ^IUnknown) -> HRESULT { context = runtime.default_context(); return dev8_create_effect(dev8_from_a(this), g, e, pp) }
@(private) dev8a_enum_effects :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DIENUMEFFECTSCALLBACKA, ref: LPVOID, t: DWORD) -> HRESULT { return dev8_enum_effects_a(dev8_from_a(this), cb, ref, t) }
@(private) dev8a_get_effect_info :: proc "stdcall" (this: ^IDirectInputDevice8A, i: ^DIEFFECTINFOA, g: REFGUID) -> HRESULT { return dev8_get_effect_info_a(i, g) }
@(private) dev8a_get_ff_state :: proc "stdcall" (this: ^IDirectInputDevice8A, out: ^DWORD) -> HRESULT { if out == nil { return E_POINTER }; s := dev8_from_a(this); out^ = DIGFFS_EMPTY | (DIGFFS_ACTUATORSON if s.ff_actuators else DIGFFS_ACTUATORSOFF); return DI_OK }
@(private) dev8a_send_ff_command :: proc "stdcall" (this: ^IDirectInputDevice8A, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_ff_command(dev8_from_a(this), fl) }
@(private) dev8a_enum_created_effects :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { return DI_OK }
@(private) dev8a_escape :: proc "stdcall" (this: ^IDirectInputDevice8A, p: LPVOID) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_poll :: proc "stdcall" (this: ^IDirectInputDevice8A) -> HRESULT { context = runtime.default_context(); return dev8_poll(dev8_from_a(this)) }
@(private) dev8a_send_device_data :: proc "stdcall" (this: ^IDirectInputDevice8A, cb: DWORD, r: LPVOID, n: ^DWORD, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_enum_effects_in_file :: proc "stdcall" (this: ^IDirectInputDevice8A, f: LPCSTR, p: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_write_effect_to_file :: proc "stdcall" (this: ^IDirectInputDevice8A, f: LPCSTR, n: DWORD, r: LPVOID, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_build_action_map :: proc "stdcall" (this: ^IDirectInputDevice8A, a: LPVOID, u: LPCSTR, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_set_action_map :: proc "stdcall" (this: ^IDirectInputDevice8A, a: LPVOID, u: LPCSTR, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8a_get_image_info :: proc "stdcall" (this: ^IDirectInputDevice8A, i: LPVOID) -> HRESULT { return E_NOTIMPL }

// ============================================================================
// IDirectInputDevice8W vtable wrappers (slots 0..31)
// ============================================================================

@(private) dev8w_query_interface :: proc "stdcall" (this: ^IDirectInputDevice8W, riid: REFIID, ppv: ^LPVOID) -> HRESULT { return dev8_qi(dev8_from_w(this), riid, ppv) }
@(private) dev8w_add_ref :: proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD { return DWORD(sync.atomic_add(&dev8_from_w(this).ref_count, 1) + 1) }
@(private) dev8w_release :: proc "stdcall" (this: ^IDirectInputDevice8W) -> DWORD { context = runtime.default_context(); return dev8_release(dev8_from_w(this)) }
@(private) dev8w_get_capabilities :: proc "stdcall" (this: ^IDirectInputDevice8W, caps: ^DIDEVCAPS) -> HRESULT { return dev8_get_caps(dev8_from_w(this), caps) }
@(private) dev8w_enum_objects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DIENUMDEVICEOBJECTSCALLBACKW, ref: LPVOID, fl: DWORD) -> HRESULT { return dev8_enum_objects_w(dev8_from_w(this), cb, ref, fl) }
@(private) dev8w_get_property :: proc "stdcall" (this: ^IDirectInputDevice8W, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { return dev8_get_prop(dev8_from_w(this), p, h) }
@(private) dev8w_set_property :: proc "stdcall" (this: ^IDirectInputDevice8W, p: uintptr, h: ^DIPROPHEADER) -> HRESULT { return dev8_set_prop(dev8_from_w(this), p, h) }
@(private) dev8w_acquire :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_acquire(dev8_from_w(this)) }
@(private) dev8w_unacquire :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_unacquire(dev8_from_w(this)) }
@(private) dev8w_get_device_state :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, data: LPVOID) -> HRESULT { context = runtime.default_context(); return dev8_get_state(dev8_from_w(this), cb, data) }
@(private) dev8w_get_device_data :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, rg: [^]DIDEVICEOBJECTDATA, n: ^DWORD, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_get_data(dev8_from_w(this), cb, rg, n, fl) }
@(private) dev8w_set_data_format :: proc "stdcall" (this: ^IDirectInputDevice8W, df: ^DIDATAFORMAT) -> HRESULT { context = runtime.default_context(); s := dev8_from_w(this); if s.acquired { return DIERR_OTHERAPPHASPRIO }; return compile_data_format(s.kind, df, &s.data_format) }
@(private) dev8w_set_event_notification :: proc "stdcall" (this: ^IDirectInputDevice8W, h: HANDLE) -> HRESULT { context = runtime.default_context(); return dev8_set_event_notification(dev8_from_w(this), h) }
@(private) dev8w_set_cooperative_level :: proc "stdcall" (this: ^IDirectInputDevice8W, hw: HWND, fl: DWORD) -> HRESULT { s := dev8_from_w(this); if s.acquired { return DIERR_OTHERAPPHASPRIO }; s.hwnd = hw; s.coop_flags = fl; return DI_OK }
@(private) dev8w_get_object_info :: proc "stdcall" (this: ^IDirectInputDevice8W, o: ^DIDEVICEOBJECTINSTANCEW, obj: DWORD, how: DWORD) -> HRESULT { return dev8_get_object_info_w(dev8_from_w(this), o, obj, how) }
@(private) dev8w_get_device_info :: proc "stdcall" (this: ^IDirectInputDevice8W, d: ^DIDEVICEINSTANCEW) -> HRESULT { if d == nil || d.dwSize < size_of(DIDEVICEINSTANCEW) { return DIERR_INVALIDPARAM }; s := dev8_from_w(this); fill_device_instance_w(s.guid, s.kind, s.ds_model, d); return DI_OK }
@(private) dev8w_run_control_panel :: proc "stdcall" (this: ^IDirectInputDevice8W, hw: HWND, fl: DWORD) -> HRESULT { return DI_OK }
@(private) dev8w_initialize :: proc "stdcall" (this: ^IDirectInputDevice8W, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT { return DI_OK }
@(private) dev8w_create_effect :: proc "stdcall" (this: ^IDirectInputDevice8W, g: REFGUID, e: LPVOID, pp: ^^IDirectInputEffect, o: ^IUnknown) -> HRESULT { context = runtime.default_context(); return dev8_create_effect(dev8_from_w(this), g, e, pp) }
@(private) dev8w_enum_effects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DIENUMEFFECTSCALLBACKW, ref: LPVOID, t: DWORD) -> HRESULT { return dev8_enum_effects_w(dev8_from_w(this), cb, ref, t) }
@(private) dev8w_get_effect_info :: proc "stdcall" (this: ^IDirectInputDevice8W, i: ^DIEFFECTINFOW, g: REFGUID) -> HRESULT { return dev8_get_effect_info_w(i, g) }
@(private) dev8w_get_ff_state :: proc "stdcall" (this: ^IDirectInputDevice8W, out: ^DWORD) -> HRESULT { if out == nil { return E_POINTER }; s := dev8_from_w(this); out^ = DIGFFS_EMPTY | (DIGFFS_ACTUATORSON if s.ff_actuators else DIGFFS_ACTUATORSOFF); return DI_OK }
@(private) dev8w_send_ff_command :: proc "stdcall" (this: ^IDirectInputDevice8W, fl: DWORD) -> HRESULT { context = runtime.default_context(); return dev8_send_ff_command(dev8_from_w(this), fl) }
@(private) dev8w_enum_created_effects :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { return DI_OK }
@(private) dev8w_escape :: proc "stdcall" (this: ^IDirectInputDevice8W, p: LPVOID) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_poll :: proc "stdcall" (this: ^IDirectInputDevice8W) -> HRESULT { context = runtime.default_context(); return dev8_poll(dev8_from_w(this)) }
@(private) dev8w_send_device_data :: proc "stdcall" (this: ^IDirectInputDevice8W, cb: DWORD, r: LPVOID, n: ^DWORD, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_enum_effects_in_file :: proc "stdcall" (this: ^IDirectInputDevice8W, f: LPCWSTR, p: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_write_effect_to_file :: proc "stdcall" (this: ^IDirectInputDevice8W, f: LPCWSTR, n: DWORD, r: LPVOID, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_build_action_map :: proc "stdcall" (this: ^IDirectInputDevice8W, a: LPVOID, u: LPCWSTR, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_set_action_map :: proc "stdcall" (this: ^IDirectInputDevice8W, a: LPVOID, u: LPCWSTR, fl: DWORD) -> HRESULT { return E_NOTIMPL }
@(private) dev8w_get_image_info :: proc "stdcall" (this: ^IDirectInputDevice8W, i: LPVOID) -> HRESULT { return E_NOTIMPL }

// ============================================================================
// IDirectInputEffect implementation (slots 0..12)
// ============================================================================

@(private)
update_ds4_rumble_output :: proc "contextless" (dev: ^DirectInputDevice8_Impl, active: bool, eff_gain: DWORD, eff_mag: DWORD) {
    if dev == nil || dev.kind != .Gamepad {
        return
    }
    mag := u8(0)
    if active && dev.ff_actuators {
        // Combine device ff_gain (0..10000), effect gain (0..10000), and magnitude (0..10000).
        combined := (u64(min(dev.ff_gain, 10000)) * u64(min(eff_gain, 10000))) / 10000
        combined  = (combined * u64(min(eff_mag, 10000))) / 10000
        mag = u8((combined * 255) / 10000)
    }
    switch dev.ds_model {
    case .DualShock4:
        switch dev.ds_state.transport {
        case .USB:
            dev.last_ds4_usb_out = b.build_ds4_usb_output_report(mag, mag, 0, 0, 0, 0, 0, b.DS4_OUTPUT_FLAG_RUMBLE)
            dev.ds4_out_len = len(dev.last_ds4_usb_out)
        case .Bluetooth:
            dev.last_ds4_bt_out = b.build_ds4_bt_output_report(mag, mag, 0, 0, 0, 0, 0, b.DS4_OUTPUT_FLAG_RUMBLE)
            dev.ds4_out_len = len(dev.last_ds4_bt_out)
        }
    case .DualSense:
        dev.last_ds5_out = b.build_dualsense_usb_output_report(mag, mag, 0, 0, 0)
        dev.ds4_out_len = len(dev.last_ds5_out)
    case .Unknown:
    }
}

@(private)
push_ds4_rumble_to_hid :: proc(dev: ^DirectInputDevice8_Impl) {
    if dev == nil || dev.plat_handle == nil || dev.ds4_out_len == 0 {
        return
    }
    if dev.ds4_out_len == len(dev.last_ds4_usb_out) {
        _ = b.platform_write_hid_output(dev.plat_handle, dev.last_ds4_usb_out[:])
    } else if dev.ds4_out_len == len(dev.last_ds4_bt_out) {
        _ = b.platform_write_hid_output(dev.plat_handle, dev.last_ds4_bt_out[:])
    } else if dev.ds4_out_len == len(dev.last_ds5_out) {
        _ = b.platform_write_hid_output(dev.plat_handle, dev.last_ds5_out[:])
    }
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
        free(s)
        sync.atomic_sub(&g_live_objects, 1)
        if dev != nil {
            dev8_release(dev)
        }
        return 0
    }
    return DWORD(rem)
}
@(private) eff_initialize :: proc "stdcall" (this: ^IDirectInputEffect, h: HINSTANCE, v: DWORD, g: REFGUID) -> HRESULT { return DI_OK }
@(private) eff_get_guid :: proc "stdcall" (this: ^IDirectInputEffect, pguid: ^GUID) -> HRESULT { if pguid == nil { return E_POINTER }; pguid^ = (cast(^DirectInputEffect_Impl)this).guid; return DI_OK }
@(private) eff_get_params :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID, f: DWORD) -> HRESULT {
    if p == nil { return E_POINTER }
    pe := cast(^DIEFFECT)p
    if pe.dwSize < size_of(DIEFFECT) { return DIERR_INVALIDPARAM }
    self := cast(^DirectInputEffect_Impl)this
    pe.dwGain = self.gain
    if pe.lpvTypeSpecificParams != nil && self.guid == GUID_ConstantForce && pe.cbTypeSpecificParams >= size_of(DICONSTANTFORCE) {
        (cast(^DICONSTANTFORCE)pe.lpvTypeSpecificParams).lMagnitude = LONG(self.magnitude)
    }
    return DI_OK
}
@(private) eff_set_params :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID, f: DWORD) -> HRESULT {
    if p == nil { return E_POINTER }
    self := cast(^DirectInputEffect_Impl)this
    apply_effect_params(self, p, f)
    if self.playing {
        context = runtime.default_context()
        update_ds4_rumble_output(self.device, true, self.gain, self.magnitude)
        push_ds4_rumble_to_hid(self.device)
    }
    return DI_OK
}
@(private) eff_start :: proc "stdcall" (this: ^IDirectInputEffect, it: DWORD, f: DWORD) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    self.playing = true
    update_ds4_rumble_output(self.device, true, self.gain, self.magnitude)
    push_ds4_rumble_to_hid(self.device)
    return DI_OK
}
@(private) eff_stop :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT {
    context = runtime.default_context()
    self := cast(^DirectInputEffect_Impl)this
    self.playing = false
    update_ds4_rumble_output(self.device, false, 0, 0)
    push_ds4_rumble_to_hid(self.device)
    return DI_OK
}
@(private) eff_get_status :: proc "stdcall" (this: ^IDirectInputEffect, out: ^DWORD) -> HRESULT { if out == nil { return E_POINTER }; out^ = 1 if (cast(^DirectInputEffect_Impl)this).playing else 0; return DI_OK }
@(private) eff_download :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT { return DI_OK }
@(private) eff_unload :: proc "stdcall" (this: ^IDirectInputEffect) -> HRESULT { return DI_OK }
@(private) eff_escape :: proc "stdcall" (this: ^IDirectInputEffect, p: LPVOID) -> HRESULT { return E_NOTIMPL }

// ============================================================================
// Synthetic injection & output inspection helpers for testing / HID writers
// ============================================================================

inject_keyboard_event :: proc(dev: ^IDirectInputDevice8A, dik: BYTE, pressed: bool, timestamp: DWORD) {
    self := dev8_from_a(dev)
    val := BYTE(0x80) if pressed else BYTE(0x00)
    changed := self.kbd_state.keys[dik] != val
    self.kbd_state.keys[dik] = val
    if self.buffer_size > 0 && u32(len(self.events)) < self.buffer_size {
        self.sequence += 1
        append(&self.events, DIDEVICEOBJECTDATA{
            dwOfs       = DWORD(dik),
            dwData      = DWORD(val),
            dwTimeStamp = timestamp,
            dwSequence  = self.sequence,
        })
        changed = true
    }
    if changed && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
}

inject_dualshock_report :: proc(dev: ^IDirectInputDevice8A, report: []u8) -> bool {
    self := dev8_from_a(dev)
    if self.kind != .Gamepad {
        return false
    }
    prev := self.ds_state
    ok := false
    switch self.ds_model {
    case .DualShock4:
        ok = b.parse_ds4_report(report, &self.ds_state)
    case .DualSense:
        ok = b.parse_dualsense_usb_report(report, &self.ds_state)
    case .Unknown:
        return false
    }
    if ok && self.ds_state != prev && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
    return ok
}

get_last_ds4_output_report :: proc(dev: ^IDirectInputDevice8A) -> []u8 {
    self := dev8_from_a(dev)
    if self.ds4_out_len == len(self.last_ds4_usb_out) {
        return self.last_ds4_usb_out[:]
    }
    if self.ds4_out_len == len(self.last_ds4_bt_out) {
        return self.last_ds4_bt_out[:]
    }
    if self.ds4_out_len == len(self.last_ds5_out) {
        return self.last_ds5_out[:]
    }
    return nil
}

inject_mouse_delta :: proc(dev: ^IDirectInputDevice8A, dx, dy, dz: LONG) {
    self := dev8_from_a(dev)
    if self.kind != .Mouse {
        return
    }
    self.mouse_state.dx += dx
    self.mouse_state.dy += dy
    self.mouse_state.dz += dz
    if (dx != 0 || dy != 0 || dz != 0) && self.event_handle != nil {
        b.signal_event(self.event_handle)
    }
}
