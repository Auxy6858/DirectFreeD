# Roadmap: ABI-Compatible `dinput8.dll` in Odin

## Phase 1 — COM ABI Skeleton & DLL Exports (Current)
- [x] Exact `GUID`s (`IID_IUnknown`, `IID_IDirectInput8A/W`, `GUID_SysKeyboard`, `GUID_SysMouse`, `c_dfDIKeyboard`, etc.)
- [x] Exact `IDirectInput8A` / `IDirectInput8W` vtable slot ordering (slots 0–10)
- [x] Exact `IDirectInputDevice8A` / `IDirectInputDevice8W` vtable slot ordering (slots 0–31)
- [x] Exact C-layout structs (`DIDEVICEINSTANCEA/W`, `DIDEVCAPS`, `DIDATAFORMAT`, `DIOBJECTDATAFORMAT`, `DIDEVICEOBJECTDATA`, `DIMOUSESTATE`, `DIMOUSESTATE2`, `DIJOYSTATE`, `DIJOYSTATE2`, `DIPROPHEADER`, `DIPROPDWORD`, `DIPROPRANGE`)
- [x] Exported DLL entry points: `DirectInput8Create`, `DllCanUnloadNow`, `DllGetClassObject`, `DllRegisterServer`, `DllUnregisterServer`
- [x] Raw Linux `evdev` backend scaffold (enumerating `/dev/input/event*` and polling `input_event` structs with zero SDL)
- [x] Automated ABI & lifecycle tests (`odin test`)

## Phase 2 — Real Linux `evdev` Decoding & Key Mapping
- [ ] Full `EVIOCGBIT` capability probing (distinguish keyboards, mice, joysticks/gamepads)
- [ ] Complete Linux `KEY_*` -> DirectInput `DIK_*` scancode table
- [ ] Buffered event ring buffer (`DIPROP_BUFFERSIZE`) and `GetDeviceData` sequence numbering
- [ ] `SetCooperativeLevel` & `Acquire` / `Unacquire` semantics

## Phase 3 — Data Formats & Properties
- [ ] Full `SetDataFormat` parsing (map `DIOBJECTDATAFORMAT` offsets to arbitrary app structs)
- [ ] `GetProperty` / `SetProperty` (`DIPROP_BUFFERSIZE`, `DIPROP_AXISMODE`, `DIPROP_RANGE`, `DIPROP_DEADZONE`, `DIPROP_SATURATION`)
- [ ] `EnumObjects` for keyboard keys, mouse axes/buttons, and joystick axes/POVs/buttons

## Phase 4 — Force Feedback & Action Mapping
- [ ] `CreateEffect` / `EnumEffects` / `SendForceFeedbackCommand` (Linux `evdev` `FF_*` ioctls)
- [ ] `BuildActionMap` / `SetActionMap`

## Phase 5 — Windows PE `dinput8.dll` Build for Wine/Proton
- [ ] Win32 RawInput / XInput / HID backend for Windows PE builds
- [ ] Cross-compile `dinput8.dll` (`x86_64` and `i386` with `.def` export table)
- [ ] Test drop-in `WINEDLLOVERRIDES="dinput8=n,b"` inside Wine/Proton
