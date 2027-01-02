package dinput8

import "core:math"
import "core:os"
import b "../backend"

// ============================================================================
// DirectInput 8 Force Feedback Engine
//
// Full support for all 12 standard DirectInput 8 effect types:
//   - Constant force:  GUID_ConstantForce
//   - Ramp force:      GUID_RampForce
//   - Periodic (5):    GUID_Square, GUID_Sine, GUID_Triangle,
//                      GUID_SawtoothUp, GUID_SawtoothDown
//   - Condition (4):   GUID_Spring, GUID_Damper, GUID_Inertia, GUID_Friction
//   - Custom force:    GUID_CustomForce
//
// Includes envelope (attack/sustain/fade), start delay, finite/infinite
// iterations, solo playback, pause/continue with start-time shift, multi-effect
// mixing with saturation, DualShock 4 (USB/BT) & DualSense (USB/BT) output
// dispatch, vendor Escape commands (lightbar RGB, player LEDs, adaptive
// triggers), and deterministic binary `.ffe` file read/write.
// ============================================================================

@(private)
FF_COMMON_FLAGS :: DIEFT_FFATTACK | DIEFT_FFFADE | DIEFT_STARTDELAY | DIEFT_SATURATION | DIEFT_DEADBAND

@(private)
FFE_MAGIC :: [4]u8{'D', 'X', 'F', 'E'}
@(private)
FFE_VERSION :: u32(1)
@(private)
FFE_MAX_AXES :: u32(8)
@(private)
FFE_MAX_CUSTOM_SAMPLES :: u32(1 << 20) // 1M samples safety cap on file read
@(private)
FFE_MAX_TYPE_PARAMS :: u32(1 << 20) // 1 MiB safety cap on file read

FF_Effect_Meta :: struct {
    guid:     GUID,
    eff_type: DWORD, // base DIEFT_* type
    flags:    DWORD, // capability flags
    name:     string,
}

@(private)
g_ff_effect_table := [12]FF_Effect_Meta{
    {GUID_ConstantForce, DIEFT_CONSTANTFORCE, FF_COMMON_FLAGS, "Constant Force"},
    {GUID_RampForce,     DIEFT_RAMPFORCE,     FF_COMMON_FLAGS, "Ramp Force"},
    {GUID_Square,        DIEFT_PERIODIC,      FF_COMMON_FLAGS, "Square Wave"},
    {GUID_Sine,          DIEFT_PERIODIC,      FF_COMMON_FLAGS, "Sine Wave"},
    {GUID_Triangle,      DIEFT_PERIODIC,      FF_COMMON_FLAGS, "Triangle Wave"},
    {GUID_SawtoothUp,    DIEFT_PERIODIC,      FF_COMMON_FLAGS, "Sawtooth Up"},
    {GUID_SawtoothDown,  DIEFT_PERIODIC,      FF_COMMON_FLAGS, "Sawtooth Down"},
    {GUID_Spring,        DIEFT_CONDITION,     FF_COMMON_FLAGS, "Spring"},
    {GUID_Damper,        DIEFT_CONDITION,     FF_COMMON_FLAGS, "Damper"},
    {GUID_Inertia,       DIEFT_CONDITION,     FF_COMMON_FLAGS, "Inertia"},
    {GUID_Friction,      DIEFT_CONDITION,     FF_COMMON_FLAGS, "Friction"},
    {GUID_CustomForce,   DIEFT_CUSTOMFORCE,   FF_COMMON_FLAGS, "Custom Force"},
}

// ============================================================================
// Internal string / byte helpers (private to avoid colliding with impl.odin)
// ============================================================================

@(private)
ff_copy_ascii :: proc "contextless" (dst: []u8, src: string) {
    if len(dst) == 0 {
        return
    }
    n := min(len(src), len(dst)-1)
    for i in 0 ..< n {
        dst[i] = src[i]
    }
    dst[n] = 0
}

@(private)
ff_copy_utf16 :: proc "contextless" (dst: []WCHAR, src: string) {
    if len(dst) == 0 {
        return
    }
    n := min(len(src), len(dst)-1)
    for i in 0 ..< n {
        dst[i] = WCHAR(src[i])
    }
    dst[n] = 0
}

@(private)
ff_write_u32_le :: #force_inline proc "contextless" (dst: []u8, ofs: int, v: u32) {
    dst[ofs]   = u8(v & 0xFF)
    dst[ofs+1] = u8((v >> 8) & 0xFF)
    dst[ofs+2] = u8((v >> 16) & 0xFF)
    dst[ofs+3] = u8((v >> 24) & 0xFF)
}

@(private)
ff_append_u8 :: proc(buf: ^[dynamic]u8, v: u8) {
    append(buf, v)
}

@(private)
ff_append_u16_le :: proc(buf: ^[dynamic]u8, v: u16) {
    append(buf, u8(v & 0xFF), u8((v >> 8) & 0xFF))
}

@(private)
ff_append_u32_le :: proc(buf: ^[dynamic]u8, v: u32) {
    append(
        buf,
        u8(v & 0xFF),
        u8((v >> 8) & 0xFF),
        u8((v >> 16) & 0xFF),
        u8((v >> 24) & 0xFF),
    )
}

@(private)
ff_append_i32_le :: proc(buf: ^[dynamic]u8, v: i32) {
    ff_append_u32_le(buf, u32(v))
}

@(private)
ff_append_guid :: proc(buf: ^[dynamic]u8, g: GUID) {
    ff_append_u32_le(buf, g.Data1)
    ff_append_u16_le(buf, g.Data2)
    ff_append_u16_le(buf, g.Data3)
    for i in 0 ..< 8 {
        append(buf, g.Data4[i])
    }
}

@(private)
ff_read_u8 :: proc "contextless" (data: []u8, pos: ^int) -> (v: u8, ok: bool) {
    if pos^ + 1 > len(data) {
        return 0, false
    }
    v = data[pos^]
    pos^ += 1
    return v, true
}

@(private)
ff_read_u16_le :: proc "contextless" (data: []u8, pos: ^int) -> (v: u16, ok: bool) {
    if pos^ + 2 > len(data) {
        return 0, false
    }
    p := pos^
    v = u16(data[p]) | (u16(data[p+1]) << 8)
    pos^ = p + 2
    return v, true
}

@(private)
ff_read_u32_le :: proc "contextless" (data: []u8, pos: ^int) -> (v: u32, ok: bool) {
    if pos^ + 4 > len(data) {
        return 0, false
    }
    p := pos^
    v = u32(data[p]) | (u32(data[p+1]) << 8) | (u32(data[p+2]) << 16) | (u32(data[p+3]) << 24)
    pos^ = p + 4
    return v, true
}

@(private)
ff_read_i32_le :: proc "contextless" (data: []u8, pos: ^int) -> (v: i32, ok: bool) {
    u, read_ok := ff_read_u32_le(data, pos)
    return i32(u), read_ok
}

@(private)
ff_read_guid :: proc "contextless" (data: []u8, pos: ^int) -> (g: GUID, ok: bool) {
    g.Data1, ok = ff_read_u32_le(data, pos)
    if !ok { return {}, false }
    g.Data2, ok = ff_read_u16_le(data, pos)
    if !ok { return {}, false }
    g.Data3, ok = ff_read_u16_le(data, pos)
    if !ok { return {}, false }
    if pos^ + 8 > len(data) {
        return {}, false
    }
    for i in 0 ..< 8 {
        g.Data4[i] = data[pos^ + i]
    }
    pos^ += 8
    return g, true
}

@(private)
ff_is_periodic_guid :: proc "contextless" (guid: GUID) -> bool {
    return guid == GUID_Square ||
           guid == GUID_Sine ||
           guid == GUID_Triangle ||
           guid == GUID_SawtoothUp ||
           guid == GUID_SawtoothDown
}

@(private)
ff_is_condition_guid :: proc "contextless" (guid: GUID) -> bool {
    return guid == GUID_Spring ||
           guid == GUID_Damper ||
           guid == GUID_Inertia ||
           guid == GUID_Friction
}

@(private)
ff_has_nonzero_bytes :: proc "contextless" (buf: []u8) -> bool {
    for byte in buf {
        if byte != 0 {
            return true
        }
    }
    return false
}

// ============================================================================
// 1. Metadata lookup & 2. Effect enumeration / GetEffectInfo
// ============================================================================

ff_lookup_effect_meta :: proc "contextless" (guid: GUID) -> (meta: FF_Effect_Meta, ok: bool) {
    for i in 0 ..< len(g_ff_effect_table) {
        if g_ff_effect_table[i].guid == guid {
            return g_ff_effect_table[i], true
        }
    }
    return {}, false
}

@(private)
ff_fill_effect_info_a :: proc "contextless" (meta: FF_Effect_Meta, out: ^DIEFFECTINFOA) {
    sz := out.dwSize
    out^ = {}
    out.dwSize          = sz
    out.guid            = meta.guid
    out.dwEffType       = meta.eff_type | meta.flags
    out.dwStaticParams  = DIEP_ALLPARAMS
    out.dwDynamicParams = DIEP_ALLPARAMS
    ff_copy_ascii(out.tszName[:], meta.name)
}

@(private)
ff_fill_effect_info_w :: proc "contextless" (meta: FF_Effect_Meta, out: ^DIEFFECTINFOW) {
    sz := out.dwSize
    out^ = {}
    out.dwSize          = sz
    out.guid            = meta.guid
    out.dwEffType       = meta.eff_type | meta.flags
    out.dwStaticParams  = DIEP_ALLPARAMS
    out.dwDynamicParams = DIEP_ALLPARAMS
    ff_copy_utf16(out.tszName[:], meta.name)
}

ff_enum_effects_a :: proc "contextless" (cb: DIENUMEFFECTSCALLBACKA, ref: LPVOID, eff_type: DWORD) -> HRESULT {
    if cb == nil {
        return E_POINTER
    }
    filter_type  := eff_type & 0xFF
    filter_flags := eff_type & 0xFFFFFF00
    for i in 0 ..< len(g_ff_effect_table) {
        meta := g_ff_effect_table[i]
        if filter_type != DIEFT_ALL && meta.eff_type != filter_type {
            continue
        }
        if filter_flags != 0 && (meta.flags & filter_flags) != filter_flags {
            continue
        }
        info: DIEFFECTINFOA
        info.dwSize = size_of(DIEFFECTINFOA)
        ff_fill_effect_info_a(meta, &info)
        if cb(&info, ref) == DIENUM_STOP {
            break
        }
    }
    return DI_OK
}

ff_enum_effects_w :: proc "contextless" (cb: DIENUMEFFECTSCALLBACKW, ref: LPVOID, eff_type: DWORD) -> HRESULT {
    if cb == nil {
        return E_POINTER
    }
    filter_type  := eff_type & 0xFF
    filter_flags := eff_type & 0xFFFFFF00
    for i in 0 ..< len(g_ff_effect_table) {
        meta := g_ff_effect_table[i]
        if filter_type != DIEFT_ALL && meta.eff_type != filter_type {
            continue
        }
        if filter_flags != 0 && (meta.flags & filter_flags) != filter_flags {
            continue
        }
        info: DIEFFECTINFOW
        info.dwSize = size_of(DIEFFECTINFOW)
        ff_fill_effect_info_w(meta, &info)
        if cb(&info, ref) == DIENUM_STOP {
            break
        }
    }
    return DI_OK
}

ff_get_effect_info_a :: proc "contextless" (info: ^DIEFFECTINFOA, guid: REFGUID) -> HRESULT {
    if info == nil || guid == nil {
        return E_POINTER
    }
    if info.dwSize < size_of(DIEFFECTINFOA) {
        return DIERR_INVALIDPARAM
    }
    meta, ok := ff_lookup_effect_meta(guid^)
    if !ok {
        return DIERR_DEVICENOTREG
    }
    ff_fill_effect_info_a(meta, info)
    return DI_OK
}

ff_get_effect_info_w :: proc "contextless" (info: ^DIEFFECTINFOW, guid: REFGUID) -> HRESULT {
    if info == nil || guid == nil {
        return E_POINTER
    }
    if info.dwSize < size_of(DIEFFECTINFOW) {
        return DIERR_INVALIDPARAM
    }
    meta, ok := ff_lookup_effect_meta(guid^)
    if !ok {
        return DIERR_DEVICENOTREG
    }
    ff_fill_effect_info_w(meta, info)
    return DI_OK
}

// ============================================================================
// 3. Data structures
// ============================================================================

FF_Effect_Params :: struct {
    guid:                    GUID,
    flags:                   DWORD,
    duration:                DWORD, // microseconds (INFINITE_DURATION default)
    sample_period:           DWORD, // microseconds
    gain:                    DWORD, // 0..10000
    trigger_button:          DWORD,
    trigger_repeat_interval: DWORD,
    axes:                    [8]DWORD,
    directions:              [8]LONG,
    num_axes:                DWORD,
    has_envelope:            bool,
    envelope:                DIENVELOPE,
    start_delay:             DWORD, // microseconds
    constant:                DICONSTANTFORCE,
    ramp:                    DIRAMPFORCE,
    periodic:                DIPERIODIC,
    conditions:              [2]DICONDITION,
    num_conditions:          u8,
    custom_channels:         DWORD,
    custom_sample_period:    DWORD,
    custom_samples:          [dynamic]LONG,
}

FF_Playback_State :: struct {
    playing:           bool,
    solo:              bool,
    downloaded:        bool,
    start_ms:          u32,
    iterations:        DWORD,
    trigger_prev_down: bool,
    last_trigger_ms:   u32,
    params:            FF_Effect_Params,
}

FF_Effect_Handle :: struct {
    iface_ptr: ^IDirectInputEffect,
    state:     ^FF_Playback_State,
}

FF_Engine :: struct {
    effects:           [dynamic]FF_Effect_Handle,
    paused:            bool,
    paused_at_ms:      u32,
    actuators_on:      bool,
    autocenter:        DWORD,
    load_percent:      DWORD,
    led_r:             u8,
    led_g:             u8,
    led_b:             u8,
    player_leds:       u8,
    l2_trigger_effect: [11]u8,
    r2_trigger_effect: [11]u8,
    ds5_bt_seq:        u8,
    last_usb_out:      [32]u8,
    last_bt_out:       [78]u8,
    last_ds5_usb_out:  [48]u8,
    last_ds5_bt_out:   [78]u8,
    last_out_len:      int,
    last_weak:         u8,
    last_strong:       u8,
}

// ============================================================================
// 4. Lifecycle helpers
// ============================================================================

ff_engine_init :: proc "contextless" (eng: ^FF_Engine) {
    if eng == nil {
        return
    }
    eng.paused       = false
    eng.paused_at_ms = 0
    eng.actuators_on = true
    eng.autocenter   = DIPROPAUTOCENTER_ON
    eng.load_percent = 0
    eng.last_out_len = 0
    eng.last_weak    = 0
    eng.last_strong  = 0
}

ff_engine_destroy :: proc(eng: ^FF_Engine) {
    if eng == nil {
        return
    }
    delete(eng.effects)
    eng.effects = nil
}

ff_register_effect :: proc(eng: ^FF_Engine, iface: ^IDirectInputEffect, st: ^FF_Playback_State) {
    if eng == nil || iface == nil || st == nil {
        return
    }
    for h in eng.effects {
        if h.iface_ptr == iface {
            return
        }
    }
    append(&eng.effects, FF_Effect_Handle{iface_ptr = iface, state = st})
}

ff_unregister_effect :: proc(eng: ^FF_Engine, iface: ^IDirectInputEffect) {
    if eng == nil || iface == nil {
        return
    }
    for i := 0; i < len(eng.effects); i += 1 {
        if eng.effects[i].iface_ptr == iface {
            ordered_remove(&eng.effects, i)
            return
        }
    }
}

ff_destroy_playback_state :: proc(st: ^FF_Playback_State) {
    if st == nil {
        return
    }
    delete(st.params.custom_samples)
    st.params.custom_samples = nil
}

// ============================================================================
// 5. Parameter helpers
// ============================================================================

ff_init_default_params :: proc(st: ^FF_Playback_State, guid: GUID) {
    if st == nil {
        return
    }
    if st.params.custom_samples != nil {
        delete(st.params.custom_samples)
    }
    st.params = {}
    st.params.guid                    = guid
    st.params.flags                   = DIEFF_CARTESIAN | DIEFF_OBJECTOFFSETS
    st.params.duration                = INFINITE_DURATION
    st.params.sample_period           = 0
    st.params.gain                    = 10000
    st.params.trigger_button          = DIEB_NOTRIGGER
    st.params.trigger_repeat_interval = 0
    st.params.num_axes                = 2
    st.params.axes[0]                 = 0
    st.params.axes[1]                 = 4
    st.params.directions[0]           = 0
    st.params.directions[1]           = 0
    st.params.envelope.dwSize         = size_of(DIENVELOPE)
    st.params.start_delay             = 0
    st.params.constant.lMagnitude     = 10000
    st.params.periodic.dwMagnitude    = 10000
    st.params.periodic.dwPeriod       = 100000
}

ff_apply_params :: proc(st: ^FF_Playback_State, raw_eff: LPVOID, dwFlags: DWORD) -> HRESULT {
    if st == nil || raw_eff == nil {
        return E_POINTER
    }
    pe := cast(^DIEFFECT)raw_eff
    if pe.dwSize < size_of(DIEFFECT) {
        return DIERR_INVALIDPARAM
    }

    param_flags := dwFlags & DIEP_ALLPARAMS
    if dwFlags == 0 {
        param_flags = DIEP_ALLPARAMS
    }

    if (param_flags & (DIEP_AXES | DIEP_DIRECTION)) != 0 || dwFlags == 0 {
        if pe.dwFlags != 0 {
            st.params.flags = pe.dwFlags
        }
    }

    if (param_flags & DIEP_DURATION) != 0 {
        if dwFlags != 0 || pe.dwDuration != 0 {
            st.params.duration = pe.dwDuration
        }
    }
    if (param_flags & DIEP_SAMPLEPERIOD) != 0 {
        st.params.sample_period = pe.dwSamplePeriod
    }
    if (param_flags & DIEP_GAIN) != 0 {
        st.params.gain = min(pe.dwGain, DWORD(10000))
    }
    if (param_flags & DIEP_TRIGGERBUTTON) != 0 {
        st.params.trigger_button = pe.dwTriggerButton
    }
    if (param_flags & DIEP_TRIGGERREPEATINTERVAL) != 0 {
        st.params.trigger_repeat_interval = pe.dwTriggerRepeatInterval
    }
    if (param_flags & DIEP_STARTDELAY) != 0 {
        st.params.start_delay = pe.dwStartDelay
    }

    if (param_flags & DIEP_AXES) != 0 && pe.rgdwAxes != nil {
        n := min(pe.cAxes, DWORD(len(st.params.axes)))
        st.params.num_axes = n
        for i in 0 ..< n {
            st.params.axes[i] = pe.rgdwAxes[i]
        }
    }

    if (param_flags & DIEP_DIRECTION) != 0 && pe.rglDirection != nil {
        count := pe.cAxes if pe.cAxes > 0 else st.params.num_axes
        n := min(count, DWORD(len(st.params.directions)))
        for i in 0 ..< n {
            st.params.directions[i] = pe.rglDirection[i]
        }
    }

    if (param_flags & DIEP_ENVELOPE) != 0 {
        if pe.lpEnvelope != nil {
            env := cast(^DIENVELOPE)pe.lpEnvelope
            if env.dwSize < size_of(DIENVELOPE) {
                return DIERR_INVALIDPARAM
            }
            st.params.has_envelope = true
            st.params.envelope = env^
        } else if (dwFlags & DIEP_ENVELOPE) != 0 {
            st.params.has_envelope = false
            st.params.envelope = {}
        }
    }

    if (param_flags & DIEP_TYPESPECIFICPARAMS) != 0 && pe.lpvTypeSpecificParams != nil && pe.cbTypeSpecificParams > 0 {
        g := st.params.guid
        if g == GUID_ConstantForce {
            if pe.cbTypeSpecificParams < size_of(DICONSTANTFORCE) {
                return DIERR_INVALIDPARAM
            }
            st.params.constant = (cast(^DICONSTANTFORCE)pe.lpvTypeSpecificParams)^
        } else if g == GUID_RampForce {
            if pe.cbTypeSpecificParams < size_of(DIRAMPFORCE) {
                return DIERR_INVALIDPARAM
            }
            st.params.ramp = (cast(^DIRAMPFORCE)pe.lpvTypeSpecificParams)^
        } else if ff_is_periodic_guid(g) {
            if pe.cbTypeSpecificParams < size_of(DIPERIODIC) {
                return DIERR_INVALIDPARAM
            }
            st.params.periodic = (cast(^DIPERIODIC)pe.lpvTypeSpecificParams)^
        } else if ff_is_condition_guid(g) {
            if pe.cbTypeSpecificParams < size_of(DICONDITION) {
                return DIERR_INVALIDPARAM
            }
            count := int(pe.cbTypeSpecificParams / size_of(DICONDITION))
            if count > len(st.params.conditions) {
                count = len(st.params.conditions)
            }
            src := cast([^]DICONDITION)pe.lpvTypeSpecificParams
            st.params.num_conditions = u8(count)
            for i in 0 ..< count {
                st.params.conditions[i] = src[i]
            }
        } else if g == GUID_CustomForce {
            if pe.cbTypeSpecificParams < size_of(DICUSTOMFORCE) {
                return DIERR_INVALIDPARAM
            }
            cf := cast(^DICUSTOMFORCE)pe.lpvTypeSpecificParams
            st.params.custom_channels = cf.cChannels
            st.params.custom_sample_period = cf.dwSamplePeriod
            clear(&st.params.custom_samples)
            if cf.cSamples > 0 && cf.rglForceData != nil {
                resize(&st.params.custom_samples, int(cf.cSamples))
                for i in 0 ..< int(cf.cSamples) {
                    st.params.custom_samples[i] = cf.rglForceData[i]
                }
            }
        } else {
            return DIERR_DEVICENOTREG
        }
    }

    if (dwFlags & DIEP_NODOWNLOAD) == 0 {
        st.downloaded = true
    }

    return DI_OK
}

ff_get_params :: proc(st: ^FF_Playback_State, raw_eff: LPVOID, dwFlags: DWORD) -> HRESULT {
    if st == nil || raw_eff == nil {
        return E_POINTER
    }
    pe := cast(^DIEFFECT)raw_eff
    if pe.dwSize < size_of(DIEFFECT) {
        return DIERR_INVALIDPARAM
    }

    param_flags := dwFlags & DIEP_ALLPARAMS
    if dwFlags == 0 {
        param_flags = DIEP_ALLPARAMS
    }

    pe.dwFlags = st.params.flags

    if (param_flags & DIEP_DURATION) != 0 {
        pe.dwDuration = st.params.duration
    }
    if (param_flags & DIEP_SAMPLEPERIOD) != 0 {
        pe.dwSamplePeriod = st.params.sample_period
    }
    if (param_flags & DIEP_GAIN) != 0 {
        pe.dwGain = st.params.gain
    }
    if (param_flags & DIEP_TRIGGERBUTTON) != 0 {
        pe.dwTriggerButton = st.params.trigger_button
    }
    if (param_flags & DIEP_TRIGGERREPEATINTERVAL) != 0 {
        pe.dwTriggerRepeatInterval = st.params.trigger_repeat_interval
    }
    if (param_flags & DIEP_STARTDELAY) != 0 {
        pe.dwStartDelay = st.params.start_delay
    }

    if (param_flags & DIEP_AXES) != 0 {
        if pe.rgdwAxes != nil {
            if pe.cAxes < st.params.num_axes {
                pe.cAxes = st.params.num_axes
                return DIERR_MOREDATA
            }
            for i in 0 ..< st.params.num_axes {
                pe.rgdwAxes[i] = st.params.axes[i]
            }
        }
        pe.cAxes = st.params.num_axes
    }

    if (param_flags & DIEP_DIRECTION) != 0 && pe.rglDirection != nil {
        count := pe.cAxes if pe.cAxes > 0 else st.params.num_axes
        n := min(count, st.params.num_axes)
        for i in 0 ..< n {
            pe.rglDirection[i] = st.params.directions[i]
        }
    }

    if (param_flags & DIEP_ENVELOPE) != 0 {
        if st.params.has_envelope {
            if pe.lpEnvelope != nil {
                env := cast(^DIENVELOPE)pe.lpEnvelope
                if env.dwSize < size_of(DIENVELOPE) {
                    return DIERR_INVALIDPARAM
                }
                env^ = st.params.envelope
                env.dwSize = size_of(DIENVELOPE)
            }
        } else {
            pe.lpEnvelope = nil
        }
    }

    if (param_flags & DIEP_TYPESPECIFICPARAMS) != 0 {
        g := st.params.guid
        if g == GUID_ConstantForce {
            needed := DWORD(size_of(DICONSTANTFORCE))
            if pe.lpvTypeSpecificParams != nil {
                if pe.cbTypeSpecificParams < needed {
                    pe.cbTypeSpecificParams = needed
                    return DIERR_MOREDATA
                }
                (cast(^DICONSTANTFORCE)pe.lpvTypeSpecificParams)^ = st.params.constant
            }
            pe.cbTypeSpecificParams = needed
        } else if g == GUID_RampForce {
            needed := DWORD(size_of(DIRAMPFORCE))
            if pe.lpvTypeSpecificParams != nil {
                if pe.cbTypeSpecificParams < needed {
                    pe.cbTypeSpecificParams = needed
                    return DIERR_MOREDATA
                }
                (cast(^DIRAMPFORCE)pe.lpvTypeSpecificParams)^ = st.params.ramp
            }
            pe.cbTypeSpecificParams = needed
        } else if ff_is_periodic_guid(g) {
            needed := DWORD(size_of(DIPERIODIC))
            if pe.lpvTypeSpecificParams != nil {
                if pe.cbTypeSpecificParams < needed {
                    pe.cbTypeSpecificParams = needed
                    return DIERR_MOREDATA
                }
                (cast(^DIPERIODIC)pe.lpvTypeSpecificParams)^ = st.params.periodic
            }
            pe.cbTypeSpecificParams = needed
        } else if ff_is_condition_guid(g) {
            count := int(st.params.num_conditions)
            if count == 0 {
                count = 1
            }
            needed := DWORD(count * size_of(DICONDITION))
            if pe.lpvTypeSpecificParams != nil {
                if pe.cbTypeSpecificParams < DWORD(size_of(DICONDITION)) {
                    pe.cbTypeSpecificParams = needed
                    return DIERR_MOREDATA
                }
                max_out := int(pe.cbTypeSpecificParams / size_of(DICONDITION))
                out_n := min(count, max_out)
                dst := cast([^]DICONDITION)pe.lpvTypeSpecificParams
                for i in 0 ..< out_n {
                    dst[i] = st.params.conditions[i]
                }
                pe.cbTypeSpecificParams = DWORD(out_n * size_of(DICONDITION))
            } else {
                pe.cbTypeSpecificParams = needed
            }
        } else if g == GUID_CustomForce {
            needed := DWORD(size_of(DICUSTOMFORCE))
            if pe.lpvTypeSpecificParams != nil {
                if pe.cbTypeSpecificParams < needed {
                    pe.cbTypeSpecificParams = needed
                    return DIERR_MOREDATA
                }
                cf := cast(^DICUSTOMFORCE)pe.lpvTypeSpecificParams
                cf.cChannels = st.params.custom_channels
                cf.dwSamplePeriod = st.params.custom_sample_period
                if cf.rglForceData != nil && len(st.params.custom_samples) > 0 {
                    out_n := min(int(cf.cSamples), len(st.params.custom_samples))
                    for i in 0 ..< out_n {
                        cf.rglForceData[i] = st.params.custom_samples[i]
                    }
                    cf.cSamples = DWORD(out_n)
                } else {
                    cf.cSamples = DWORD(len(st.params.custom_samples))
                }
            }
            pe.cbTypeSpecificParams = needed
        } else {
            return DIERR_DEVICENOTREG
        }
    }

    return DI_OK
}

// ============================================================================
// 6. Playback control & multi-effect mixer
// ============================================================================

ff_start_effect :: proc "contextless" (eng: ^FF_Engine, st: ^FF_Playback_State, iterations: DWORD, flags: DWORD, now_ms: u32) -> HRESULT {
    if st == nil {
        return E_POINTER
    }
    if (flags & DIES_NODOWNLOAD) != 0 {
        if !st.downloaded {
            return DIERR_NOTDOWNLOADED
        }
    } else {
        st.downloaded = true
    }

    if (flags & DIES_SOLO) != 0 && eng != nil {
        for h in eng.effects {
            if h.state != nil && h.state != st {
                h.state.playing = false
                h.state.solo    = false
            }
        }
    }

    st.playing    = true
    st.solo       = (flags & DIES_SOLO) != 0
    st.start_ms   = now_ms
    st.iterations = 1 if iterations == 0 else iterations
    return DI_OK
}

ff_stop_effect :: proc "contextless" (st: ^FF_Playback_State) {
    if st == nil {
        return
    }
    st.playing = false
    st.solo    = false
}

ff_stop_all :: proc "contextless" (eng: ^FF_Engine) {
    if eng == nil {
        return
    }
    for h in eng.effects {
        if h.state != nil {
            ff_stop_effect(h.state)
        }
    }
    eng.load_percent = 0
}

ff_reset :: proc "contextless" (eng: ^FF_Engine) {
    if eng == nil {
        return
    }
    ff_stop_all(eng)
    eng.paused       = false
    eng.paused_at_ms = 0
    eng.actuators_on = true
    eng.load_percent = 0
}

ff_pause :: proc "contextless" (eng: ^FF_Engine, now_ms: u32) {
    if eng == nil {
        return
    }
    if !eng.paused {
        eng.paused       = true
        eng.paused_at_ms = now_ms
    }
}

ff_continue :: proc "contextless" (eng: ^FF_Engine, now_ms: u32) {
    if eng == nil {
        return
    }
    if eng.paused {
        delta := now_ms - eng.paused_at_ms
        for h in eng.effects {
            if h.state != nil && h.state.playing {
                h.state.start_ms += delta
            }
        }
        eng.paused       = false
        eng.paused_at_ms = 0
    }
}

ff_get_ff_state :: proc "contextless" (eng: ^FF_Engine) -> DWORD {
    if eng == nil {
        return DIGFFS_EMPTY | DIGFFS_ACTUATORSOFF | DIGFFS_POWERON
    }
    state := DWORD(DIGFFS_POWERON)
    if eng.actuators_on {
        state |= DIGFFS_ACTUATORSON
    } else {
        state |= DIGFFS_ACTUATORSOFF
    }
    if len(eng.effects) == 0 {
        state |= DIGFFS_EMPTY
    } else {
        any_playing := false
        for h in eng.effects {
            if h.state != nil && h.state.playing {
                any_playing = true
                break
            }
        }
        if !any_playing {
            state |= DIGFFS_STOPPED
        }
    }
    if eng.paused {
        state |= DIGFFS_PAUSED
    }
    return state
}

ff_enum_created_effects :: proc(eng: ^FF_Engine, cb: LPVOID, ref: LPVOID, fl: DWORD) -> HRESULT {
    _ = fl
    if cb == nil {
        return E_POINTER
    }
    if eng == nil || len(eng.effects) == 0 {
        return DI_OK
    }
    // Snapshot effect interface pointers so callbacks can safely release/create effects.
    snapshot := make([]^IDirectInputEffect, len(eng.effects))
    defer delete(snapshot)
    for i in 0 ..< len(eng.effects) {
        snapshot[i] = eng.effects[i].iface_ptr
    }
    callback := cast(DIENUMCREATEDEFFECTOBJECTSCALLBACK)cb
    for ptr in snapshot {
        if ptr != nil {
            if callback(ptr, ref) == DIENUM_STOP {
                break
            }
        }
    }
    return DI_OK
}

@(private)
ff_eval_envelope :: proc "contextless" (p: ^FF_Effect_Params, eff_time_us: u64, dur_us: u64) -> f64 {
    if !p.has_envelope {
        return 1.0
    }
    env := p.envelope
    attack_time  := u64(env.dwAttackTime)
    fade_time    := u64(env.dwFadeTime)
    attack_level := clamp(f64(env.dwAttackLevel), 0.0, 10000.0) / 10000.0
    fade_level   := clamp(f64(env.dwFadeLevel), 0.0, 10000.0) / 10000.0

    if attack_time > 0 && eff_time_us < attack_time {
        t := f64(eff_time_us) / f64(attack_time)
        return attack_level + (1.0 - attack_level) * t
    }
    if p.duration != INFINITE_DURATION && dur_us > 0 && fade_time > 0 {
        if fade_time < dur_us {
            fade_start := dur_us - fade_time
            if eff_time_us >= fade_start {
                t := clamp(f64(eff_time_us - fade_start) / f64(fade_time), 0.0, 1.0)
                return 1.0 + (fade_level - 1.0) * t
            }
        } else {
            t := clamp(f64(eff_time_us) / f64(dur_us), 0.0, 1.0)
            return 1.0 + (fade_level - 1.0) * t
        }
    }
    return 1.0
}

@(private)
ff_eval_single_condition :: proc "contextless" (c: DICONDITION, input_10k: f64, is_friction: bool) -> f64 {
    diff := input_10k - f64(c.lOffset)
    deadband := math.abs(f64(c.lDeadBand))
    if math.abs(diff) <= deadband {
        return 0.0
    }
    eff_diff := (diff - deadband) if diff > 0 else (diff + deadband)
    coeff := f64(c.lPositiveCoefficient) if eff_diff > 0 else f64(c.lNegativeCoefficient)
    force: f64
    if is_friction {
        force = math.abs(coeff) * (1.0 if eff_diff > 0 else -1.0)
    } else {
        force = (eff_diff / 10000.0) * coeff
    }
    pos_sat := f64(c.dwPositiveSaturation) if c.dwPositiveSaturation > 0 else 10000.0
    neg_sat := f64(c.dwNegativeSaturation) if c.dwNegativeSaturation > 0 else 10000.0
    if force > pos_sat {
        force = pos_sat
    }
    if force < -neg_sat {
        force = -neg_sat
    }
    return force
}

@(private)
ff_eval_periodic_wave :: proc "contextless" (guid: GUID, cycle: f64) -> f64 {
    if guid == GUID_Sine {
        return math.sin(cycle * 2.0 * math.PI)
    } else if guid == GUID_Square {
        return 1.0 if cycle < 0.5 else -1.0
    } else if guid == GUID_Triangle {
        if cycle < 0.25 {
            return cycle * 4.0
        } else if cycle < 0.75 {
            return 2.0 - cycle * 4.0
        } else {
            return cycle * 4.0 - 4.0
        }
    } else if guid == GUID_SawtoothUp {
        return 2.0 * cycle - 1.0
    } else if guid == GUID_SawtoothDown {
        return 1.0 - 2.0 * cycle
    }
    return 0.0
}

// Evaluates all active force feedback effects at `now_ms`, auto-stopping any
// that have completed their finite duration * iterations.
// `stick_x`, `stick_y`, `vel_x`, `vel_y` are normalized to roughly [-1.0, 1.0].
// `device_gain` is in DirectInput range [0, 10000].
ff_evaluate_motors :: proc(
    eng: ^FF_Engine,
    now_ms: u32,
    stick_x, stick_y, vel_x, vel_y: f64,
    device_gain: DWORD,
) -> (weak: u8, strong: u8, active_count: int) {
    if eng == nil {
        return 0, 0, 0
    }
    if eng.paused || !eng.actuators_on {
        eng.load_percent = 0
        eng.last_weak    = 0
        eng.last_strong  = 0
        return 0, 0, 0
    }

    dev_gain := clamp(f64(device_gain), 0.0, 10000.0) / 10000.0
    total_weak   := 0.0
    total_strong := 0.0

    for h in eng.effects {
        st := h.state
        if st == nil || !st.playing {
            continue
        }

        elapsed_us := u64(now_ms - st.start_ms) * 1000
        if elapsed_us < u64(st.params.start_delay) {
            continue
        }
        active_us := elapsed_us - u64(st.params.start_delay)

        dur_us := u64(st.params.duration)
        eff_time_us := active_us
        if st.params.duration != INFINITE_DURATION {
            if dur_us == 0 {
                st.playing = false
                st.solo    = false
                continue
            }
            if st.iterations != INFINITE_DURATION {
                total_us := dur_us * u64(st.iterations)
                if active_us >= total_us {
                    st.playing = false
                    st.solo    = false
                    continue
                }
            }
            eff_time_us = active_us % dur_us
        }

        p := &st.params
        env_mult := ff_eval_envelope(p, eff_time_us, dur_us)
        eff_gain := clamp(f64(p.gain), 0.0, 10000.0) / 10000.0
        scale := eff_gain * dev_gain
        g := p.guid

        eff_weak   := 0.0
        eff_strong := 0.0

        if g == GUID_ConstantForce {
            mag_10k := math.abs(clamp(f64(p.constant.lMagnitude), -10000.0, 10000.0)) * env_mult
            norm := clamp(mag_10k / 10000.0, 0.0, 1.0) * scale
            eff_strong = norm
            eff_weak   = norm
        } else if g == GUID_RampForce {
            raw: f64
            if p.duration != INFINITE_DURATION && p.duration > 0 {
                t := clamp(f64(eff_time_us) / f64(p.duration), 0.0, 1.0)
                raw = f64(p.ramp.lStart) + (f64(p.ramp.lEnd) - f64(p.ramp.lStart)) * t
            } else {
                raw = f64(p.ramp.lStart)
            }
            mag_10k := math.abs(clamp(raw, -10000.0, 10000.0)) * env_mult
            norm := clamp(mag_10k / 10000.0, 0.0, 1.0) * scale
            eff_strong = norm
            eff_weak   = norm
        } else if ff_is_periodic_guid(g) {
            mag := clamp(f64(p.periodic.dwMagnitude), 0.0, 10000.0)
            ofs := clamp(f64(p.periodic.lOffset), -10000.0, 10000.0)
            phase_norm := f64(p.periodic.dwPhase % 36000) / 36000.0
            period_us := u64(p.periodic.dwPeriod)
            cycle := phase_norm
            if period_us > 0 {
                cycle = math.mod_f64(f64(eff_time_us % period_us) / f64(period_us) + phase_norm, 1.0)
            }
            w := ff_eval_periodic_wave(g, cycle)
            raw := clamp(ofs + mag * env_mult * w, -10000.0, 10000.0)
            norm := clamp(math.abs(raw) / 10000.0, 0.0, 1.0) * scale
            if g == GUID_Square || g == GUID_SawtoothUp {
                eff_weak   = norm
                eff_strong = norm * 0.75
            } else {
                eff_strong = norm
                eff_weak   = norm * 0.75
            }
        } else if ff_is_condition_guid(g) {
            in_x := stick_x * 10000.0
            in_y := stick_y * 10000.0
            is_friction := g == GUID_Friction
            if g == GUID_Damper || g == GUID_Inertia || is_friction {
                in_x = vel_x * 10000.0
                in_y = vel_y * 10000.0
            }
            mag_10k := 0.0
            if p.num_conditions >= 2 {
                fx := ff_eval_single_condition(p.conditions[0], in_x, is_friction)
                fy := ff_eval_single_condition(p.conditions[1], in_y, is_friction)
                mag_10k = clamp(math.sqrt(fx*fx + fy*fy), 0.0, 10000.0)
            } else {
                fx := ff_eval_single_condition(p.conditions[0], in_x, is_friction)
                fy := ff_eval_single_condition(p.conditions[0], in_y, is_friction)
                mag_10k = clamp(max(math.abs(fx), math.abs(fy)), 0.0, 10000.0)
            }
            norm := clamp((mag_10k * env_mult) / 10000.0, 0.0, 1.0) * scale
            eff_strong = norm
            eff_weak   = norm * 0.5
        } else if g == GUID_CustomForce {
            if len(p.custom_samples) > 0 {
                ch := max(int(p.custom_channels), 1)
                frames := len(p.custom_samples) / ch
                if frames > 0 {
                    sp := u64(p.custom_sample_period)
                    idx := 0
                    if sp > 0 {
                        idx = int((eff_time_us / sp) % u64(frames))
                    } else if p.duration != INFINITE_DURATION && p.duration > 0 {
                        t := clamp(f64(eff_time_us) / f64(p.duration), 0.0, 1.0)
                        idx = min(int(t * f64(frames)), frames - 1)
                    }
                    if ch >= 2 {
                        s0 := math.abs(clamp(f64(p.custom_samples[idx*ch]), -10000.0, 10000.0)) * env_mult
                        s1 := math.abs(clamp(f64(p.custom_samples[idx*ch + 1]), -10000.0, 10000.0)) * env_mult
                        eff_strong = clamp(s0 / 10000.0, 0.0, 1.0) * scale
                        eff_weak   = clamp(s1 / 10000.0, 0.0, 1.0) * scale
                    } else {
                        s0 := math.abs(clamp(f64(p.custom_samples[idx]), -10000.0, 10000.0)) * env_mult
                        norm := clamp(s0 / 10000.0, 0.0, 1.0) * scale
                        eff_strong = norm
                        eff_weak   = norm
                    }
                }
            }
        }

        total_strong += eff_strong
        total_weak   += eff_weak
        active_count += 1
    }

    clamped_weak   := clamp(total_weak, 0.0, 1.0)
    clamped_strong := clamp(total_strong, 0.0, 1.0)
    w := u8(clamp(int(clamped_weak * 255.0 + 1e-9), 0, 255))
    s := u8(clamp(int(clamped_strong * 255.0 + 1e-9), 0, 255))

    peak := max(clamped_weak, clamped_strong)
    eng.load_percent = DWORD(clamp(int(math.round(peak * 100.0)), 0, 100))
    eng.last_weak    = w
    eng.last_strong  = s
    return w, s, active_count
}

// ============================================================================
// 7. Output dispatch & vendor Escape commands
// ============================================================================

@(private)
ff_build_dualsense_bt_report :: proc "contextless" (eng: ^FF_Engine, weak, strong: u8) -> [78]u8 {
    out: [78]u8
    out[0] = 0x31 // DualSense BT Output Report ID
    out[1] = (eng.ds5_bt_seq & 0x0F) << 4
    out[2] = 0x10 // DS_OUTPUT_TAG

    // Common DualSense payload starts at offset 3 (mirrors USB report bytes 1..47)
    out[3] = 0x03 // valid_flag0: compat vibration + haptics select
    out[4] = 0x04 // valid_flag1: lightbar control enable
    out[5] = weak
    out[6] = strong

    if ff_has_nonzero_bytes(eng.r2_trigger_effect[:]) {
        out[3] |= 0x04
        for i in 0 ..< 11 {
            out[13 + i] = eng.r2_trigger_effect[i]
        }
    }
    if ff_has_nonzero_bytes(eng.l2_trigger_effect[:]) {
        out[3] |= 0x08
        for i in 0 ..< 11 {
            out[24 + i] = eng.l2_trigger_effect[i]
        }
    }
    if eng.player_leds != 0 {
        out[4] |= 0x10
        out[46] = eng.player_leds
    }

    out[47] = eng.led_r
    out[48] = eng.led_g
    out[49] = eng.led_b

    crc := b.ds4_crc32(b.DS4_CRC_SEED_BT_OUTPUT, out[:74])
    ff_write_u32_le(out[:], 74, crc)
    eng.ds5_bt_seq = (eng.ds5_bt_seq + 1) & 0x0F
    return out
}

ff_build_and_push_output :: proc(
    eng: ^FF_Engine,
    model: b.Controller_Model,
    transport: b.DS4_Transport,
    handle: b.Platform_Device_Handle,
    weak, strong: u8,
) {
    if eng == nil {
        return
    }
    eng.last_weak   = weak
    eng.last_strong = strong

    switch model {
    case .DualShock4:
        ds4_flags := b.DS4_OUTPUT_FLAG_RUMBLE
        if eng.led_r != 0 || eng.led_g != 0 || eng.led_b != 0 {
            ds4_flags |= b.DS4_OUTPUT_FLAG_LED
        }
        switch transport {
        case .USB:
            pkt := b.build_ds4_usb_output_report(weak, strong, eng.led_r, eng.led_g, eng.led_b, 0, 0, ds4_flags)
            eng.last_usb_out = pkt
            eng.last_out_len = len(eng.last_usb_out)
            if handle != nil {
                _ = b.write_hid_output(handle, eng.last_usb_out[:])
            }
        case .Bluetooth:
            pkt := b.build_ds4_bt_output_report(weak, strong, eng.led_r, eng.led_g, eng.led_b, 0, 0, ds4_flags)
            eng.last_bt_out = pkt
            eng.last_ds5_bt_out[0] = 0 // Disambiguate 78-byte report buffer
            eng.last_out_len = len(eng.last_bt_out)
            if handle != nil {
                _ = b.write_hid_output(handle, eng.last_bt_out[:])
            }
        }
    case .DualSense:
        switch transport {
        case .USB:
            pkt := b.build_dualsense_usb_output_report(weak, strong, eng.led_r, eng.led_g, eng.led_b)
            if ff_has_nonzero_bytes(eng.r2_trigger_effect[:]) {
                pkt[1] |= 0x04
                for i in 0 ..< 11 {
                    pkt[11 + i] = eng.r2_trigger_effect[i]
                }
            }
            if ff_has_nonzero_bytes(eng.l2_trigger_effect[:]) {
                pkt[1] |= 0x08
                for i in 0 ..< 11 {
                    pkt[22 + i] = eng.l2_trigger_effect[i]
                }
            }
            if eng.player_leds != 0 {
                pkt[2] |= 0x10
                pkt[44] = eng.player_leds
            }
            eng.last_ds5_usb_out = pkt
            eng.last_out_len = len(eng.last_ds5_usb_out)
            if handle != nil {
                _ = b.write_hid_output(handle, eng.last_ds5_usb_out[:])
            }
        case .Bluetooth:
            pkt := ff_build_dualsense_bt_report(eng, weak, strong)
            eng.last_ds5_bt_out = pkt
            eng.last_bt_out[0] = 0 // Disambiguate 78-byte report buffer
            eng.last_out_len = len(eng.last_ds5_bt_out)
            if handle != nil {
                _ = b.write_hid_output(handle, eng.last_ds5_bt_out[:])
            }
        }
    case .GenericHID, .XInputPassthrough, .Unknown:
    }
}

ff_get_last_output_report :: proc "contextless" (eng: ^FF_Engine) -> []u8 {
    if eng == nil || eng.last_out_len == 0 {
        return nil
    }
    switch eng.last_out_len {
    case len(eng.last_usb_out):
        return eng.last_usb_out[:]
    case len(eng.last_ds5_usb_out):
        return eng.last_ds5_usb_out[:]
    case 78:
        if eng.last_ds5_bt_out[0] == 0x31 {
            return eng.last_ds5_bt_out[:]
        }
        return eng.last_bt_out[:]
    case:
        return nil
    }
}

ff_escape :: proc(
    eng: ^FF_Engine,
    model: b.Controller_Model,
    transport: b.DS4_Transport,
    handle: b.Platform_Device_Handle,
    pesc: LPVOID,
) -> HRESULT {
    if eng == nil || pesc == nil {
        return E_POINTER
    }
    esc := cast(^DIEFFESCAPE)pesc
    if esc.dwSize < size_of(DIEFFESCAPE) {
        return DIERR_INVALIDPARAM
    }
    switch esc.dwCommand {
    case 0x01: // Lightbar RGB (3 bytes)
        if esc.lpvInBuffer == nil || esc.cbInBuffer < 3 {
            return DIERR_INVALIDPARAM
        }
        in_buf := cast([^]u8)esc.lpvInBuffer
        eng.led_r = in_buf[0]
        eng.led_g = in_buf[1]
        eng.led_b = in_buf[2]
        ff_build_and_push_output(eng, model, transport, handle, eng.last_weak, eng.last_strong)
        return DI_OK
    case 0x02: // Player LEDs (1 byte)
        if esc.lpvInBuffer == nil || esc.cbInBuffer < 1 {
            return DIERR_INVALIDPARAM
        }
        in_buf := cast([^]u8)esc.lpvInBuffer
        eng.player_leds = in_buf[0]
        ff_build_and_push_output(eng, model, transport, handle, eng.last_weak, eng.last_strong)
        return DI_OK
    case 0x03: // DualSense adaptive triggers (22 bytes: L2[11] + R2[11])
        if esc.lpvInBuffer == nil || esc.cbInBuffer < 22 {
            return DIERR_INVALIDPARAM
        }
        in_buf := cast([^]u8)esc.lpvInBuffer
        for i in 0 ..< 11 {
            eng.l2_trigger_effect[i] = in_buf[i]
            eng.r2_trigger_effect[i] = in_buf[11 + i]
        }
        ff_build_and_push_output(eng, model, transport, handle, eng.last_weak, eng.last_strong)
        return DI_OK
    case:
        return E_NOTIMPL
    }
}

// ============================================================================
// 8. Binary `.ffe` effect file persistence
// ============================================================================

ff_write_effects_to_file :: proc(filename: string, entries: []DIFILEEFFECT, flags: DWORD) -> HRESULT {
    _ = flags
    if filename == "" {
        return DIERR_INVALIDPARAM
    }

    buf := make([dynamic]u8, 0, 12 + len(entries)*320)
    defer delete(buf)

    // Header: magic (4B) + version (u32 LE) + count (u32 LE)
    for b_val in FFE_MAGIC {
        ff_append_u8(&buf, b_val)
    }
    ff_append_u32_le(&buf, FFE_VERSION)
    ff_append_u32_le(&buf, DWORD(len(entries)))

    for i in 0 ..< len(entries) {
        ent := &entries[i]
        ff_append_guid(&buf, ent.GuidEffect)
        for j in 0 ..< MAX_PATH {
            ff_append_u8(&buf, ent.szFriendlyName[j])
        }

        if ent.lpDiEffect == nil {
            ff_append_u8(&buf, 0)
            continue
        }

        eff := ent.lpDiEffect
        ff_append_u8(&buf, 1)
        ff_append_u32_le(&buf, eff.dwFlags)
        ff_append_u32_le(&buf, eff.dwDuration)
        ff_append_u32_le(&buf, eff.dwSamplePeriod)
        ff_append_u32_le(&buf, eff.dwGain)
        ff_append_u32_le(&buf, eff.dwTriggerButton)
        ff_append_u32_le(&buf, eff.dwTriggerRepeatInterval)
        ff_append_u32_le(&buf, eff.dwStartDelay)

        c_axes := min(eff.cAxes, FFE_MAX_AXES)
        if eff.rgdwAxes == nil {
            c_axes = 0
        }
        ff_append_u32_le(&buf, c_axes)
        for a in 0 ..< c_axes {
            ff_append_u32_le(&buf, eff.rgdwAxes[a])
        }

        if c_axes > 0 && eff.rglDirection != nil {
            ff_append_u8(&buf, 1)
            for a in 0 ..< c_axes {
                ff_append_i32_le(&buf, eff.rglDirection[a])
            }
        } else {
            ff_append_u8(&buf, 0)
        }

        if eff.lpEnvelope != nil {
            env := cast(^DIENVELOPE)eff.lpEnvelope
            ff_append_u8(&buf, 1)
            ff_append_u32_le(&buf, env.dwAttackLevel)
            ff_append_u32_le(&buf, env.dwAttackTime)
            ff_append_u32_le(&buf, env.dwFadeLevel)
            ff_append_u32_le(&buf, env.dwFadeTime)
        } else {
            ff_append_u8(&buf, 0)
        }

        if ent.GuidEffect == GUID_CustomForce {
            if eff.lpvTypeSpecificParams != nil && eff.cbTypeSpecificParams >= size_of(DICUSTOMFORCE) {
                cf := cast(^DICUSTOMFORCE)eff.lpvTypeSpecificParams
                ff_append_u8(&buf, 1)
                ff_append_u32_le(&buf, cf.cChannels)
                ff_append_u32_le(&buf, cf.dwSamplePeriod)
                n_samples := cf.cSamples if cf.rglForceData != nil else 0
                ff_append_u32_le(&buf, n_samples)
                for s in 0 ..< n_samples {
                    ff_append_i32_le(&buf, cf.rglForceData[s])
                }
            } else {
                ff_append_u8(&buf, 0)
            }
        } else {
            cb_params := eff.cbTypeSpecificParams if eff.lpvTypeSpecificParams != nil else 0
            ff_append_u32_le(&buf, cb_params)
            if cb_params > 0 {
                src := cast([^]u8)eff.lpvTypeSpecificParams
                for k in 0 ..< cb_params {
                    ff_append_u8(&buf, src[k])
                }
            }
        }
    }

    err := os.write_entire_file(filename, buf[:])
    if err != nil {
        return E_FAIL
    }
    return DI_OK
}

ff_enum_effects_in_file :: proc(
    filename: string,
    cb: DIENUMEFFECTSINFILECALLBACK,
    ref: LPVOID,
    flags: DWORD,
) -> HRESULT {
    _ = flags
    if cb == nil {
        return E_POINTER
    }
    if filename == "" {
        return DIERR_INVALIDPARAM
    }

    data, err := os.read_entire_file(filename, context.allocator)
    if err != nil {
        return DIERR_MAPFILEFAIL
    }
    defer delete(data)

    if len(data) < 12 {
        return DIERR_MAPFILEFAIL
    }
    magic := FFE_MAGIC
    for i in 0 ..< 4 {
        if data[i] != magic[i] {
            return DIERR_MAPFILEFAIL
        }
    }

    pos := 4
    version, ok := ff_read_u32_le(data, &pos)
    if !ok || version != FFE_VERSION {
        return DIERR_MAPFILEFAIL
    }
    count, count_ok := ff_read_u32_le(data, &pos)
    if !count_ok {
        return DIERR_MAPFILEFAIL
    }

    for _ in 0 ..< count {
        guid, g_ok := ff_read_guid(data, &pos)
        if !g_ok {
            return DIERR_MAPFILEFAIL
        }
        if pos + MAX_PATH > len(data) {
            return DIERR_MAPFILEFAIL
        }

        fe: DIFILEEFFECT
        fe.dwSize     = size_of(DIFILEEFFECT)
        fe.GuidEffect = guid
        for j in 0 ..< MAX_PATH {
            fe.szFriendlyName[j] = data[pos + j]
        }
        pos += MAX_PATH

        has_eff, he_ok := ff_read_u8(data, &pos)
        if !he_ok {
            return DIERR_MAPFILEFAIL
        }
        if has_eff == 0 {
            if cb(&fe, ref) == DIENUM_STOP {
                break
            }
            continue
        }

        eff: DIEFFECT
        eff.dwSize = size_of(DIEFFECT)
        eff.dwFlags, ok                 = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwDuration, ok              = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwSamplePeriod, ok          = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwGain, ok                  = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwTriggerButton, ok         = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwTriggerRepeatInterval, ok = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
        eff.dwStartDelay, ok            = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }

        c_axes, ca_ok := ff_read_u32_le(data, &pos)
        if !ca_ok || c_axes > FFE_MAX_AXES {
            return DIERR_MAPFILEFAIL
        }
        axes_buf: [8]DWORD
        dirs_buf: [8]LONG
        for a in 0 ..< c_axes {
            axes_buf[a], ok = ff_read_u32_le(data, &pos)
            if !ok {
                return DIERR_MAPFILEFAIL
            }
        }
        eff.cAxes = c_axes
        if c_axes > 0 {
            eff.rgdwAxes = &axes_buf[0]
        }

        has_dirs, hd_ok := ff_read_u8(data, &pos)
        if !hd_ok {
            return DIERR_MAPFILEFAIL
        }
        if has_dirs != 0 {
            for a in 0 ..< c_axes {
                dirs_buf[a], ok = ff_read_i32_le(data, &pos)
                if !ok {
                    return DIERR_MAPFILEFAIL
                }
            }
            if c_axes > 0 {
                eff.rglDirection = &dirs_buf[0]
            }
        }

        has_env, henv_ok := ff_read_u8(data, &pos)
        if !henv_ok {
            return DIERR_MAPFILEFAIL
        }
        env: DIENVELOPE
        if has_env != 0 {
            env.dwSize = size_of(DIENVELOPE)
            env.dwAttackLevel, ok = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
            env.dwAttackTime, ok  = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
            env.dwFadeLevel, ok   = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
            env.dwFadeTime, ok    = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
            eff.lpEnvelope = &env
        }

        custom_force: DICUSTOMFORCE
        custom_samples: []LONG = nil
        defer if custom_samples != nil { delete(custom_samples) }
        raw_params: []u8 = nil
        defer if raw_params != nil { delete(raw_params) }

        if guid == GUID_CustomForce {
            has_custom, hc_ok := ff_read_u8(data, &pos)
            if !hc_ok {
                return DIERR_MAPFILEFAIL
            }
            if has_custom != 0 {
                custom_force.cChannels, ok      = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
                custom_force.dwSamplePeriod, ok = ff_read_u32_le(data, &pos); if !ok { return DIERR_MAPFILEFAIL }
                n_samples, ns_ok := ff_read_u32_le(data, &pos)
                if !ns_ok || n_samples > FFE_MAX_CUSTOM_SAMPLES {
                    return DIERR_MAPFILEFAIL
                }
                if n_samples > 0 {
                    custom_samples = make([]LONG, int(n_samples))
                    for s in 0 ..< int(n_samples) {
                        custom_samples[s], ok = ff_read_i32_le(data, &pos)
                        if !ok {
                            return DIERR_MAPFILEFAIL
                        }
                    }
                    custom_force.rglForceData = &custom_samples[0]
                }
                custom_force.cSamples = n_samples
                eff.cbTypeSpecificParams  = size_of(DICUSTOMFORCE)
                eff.lpvTypeSpecificParams = &custom_force
            }
        } else {
            cb_params, cp_ok := ff_read_u32_le(data, &pos)
            if !cp_ok || cb_params > FFE_MAX_TYPE_PARAMS || pos + int(cb_params) > len(data) {
                return DIERR_MAPFILEFAIL
            }
            if cb_params > 0 {
                raw_params = make([]u8, int(cb_params))
                for k in 0 ..< int(cb_params) {
                    raw_params[k] = data[pos + k]
                }
                pos += int(cb_params)
                eff.cbTypeSpecificParams  = cb_params
                eff.lpvTypeSpecificParams = &raw_params[0]
            }
        }

        fe.lpDiEffect = &eff
        if cb(&fe, ref) == DIENUM_STOP {
            break
        }
    }

    return DI_OK
}
