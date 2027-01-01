# dinput8-odin

A unified, drop-in, **ABI-compatible DirectInput 8 + XInput (`1_3` / `1_4` / `9_1_0`)** DLL written in **Odin**, using **raw OS APIs** (zero SDL, zero external runtime DLLs), with native **Sony DualShock 4 (USB + Bluetooth)** and **DualSense** support.

## Prebuilt / Cross-Compiled Artifacts

Run `./scripts/build_windows.sh` to cross-compile both Windows PE architectures directly on Linux:

- **64-bit games (`build/win64/` / `bin/win64/`):** `dinput8.dll`, `xinput1_3.dll`, `xinput1_4.dll`, `xinput9_1_0.dll` (`PE32+ x86-64`, ~142 KB)
- **32-bit games (`build/win32/` / `bin/win32/`):** `dinput8.dll`, `xinput1_3.dll`, `xinput1_4.dll`, `xinput9_1_0.dll` (`PE32 Intel 80386`, ~180 KB)
- **Linux testing shared library:** `build/libdinput8.so`

All four DLL names in each architecture folder are identical copies of the same unified binary, which exports **both** DirectInput 8 and XInput APIs (with exact Microsoft `xinput1_3.dll` ordinals `@2`–`@8`, `@9`, and `@100` `XInputGetStateEx`).

Both Windows builds import **only** standard system libraries: `KERNEL32.dll`, `USER32.dll`, `HID.DLL`, `bcrypt.dll`, and `msvcrt.dll`.

## Drop-In Usage on Windows

Copy the matching DLL filename into the game's directory (next to the game `.exe`):

- **Sonic Adventure 2 (32-bit):** copy `dinput8.dll` and `xinput1_3.dll` from `bin/win32/` (or `build/win32/`) next to `Launcher.exe` and `sonic2app.exe`. Because `Launcher.exe` filters devices with Microsoft's WMI `IG_` check, set `InputWay="1"` in `Config\Keyboard.cfg` and launch `sonic2app.exe` directly.
- **Modern XInput games:** `xinput1_4.dll` (or `xinput9_1_0.dll`) in the matching `win32`/`win64` folder.
- **DirectInput 8 games** (e.g., *Sonic Adventure DX*, *GTA: San Andreas*, *NFS Underground 2*, *DMC3*, *Dark Souls: PTDE*): `dinput8.dll` in the matching `win32`/`win64` folder.

Connect your **DualShock 4** via **USB** or **Bluetooth** (disable Steam Input for the game if launching through Steam so the DLL reads the controller directly). On Bluetooth, opening the device automatically sends calibration feature report `0x05` (41 bytes) to switch from minimal `0x01` reports into full `0x11` reports.

*(Note: Do not use on online games with kernel anti-cheat such as EAC/BattlEye.)*

## Implemented Features

- **XInput 1.3 / 1.4 / 9.1.0 (`src/dinput8/xinput.odin`, `dinput8.def`)**:
  - Exports exact Microsoft ordinals for ordinal-based imports: `XInputGetState` (`@2`), `XInputSetState` (`@3`), `XInputGetCapabilities` (`@4`), `XInputEnable` (`@5`), `XInputGetDSoundAudioDeviceGuids` (`@6`), `XInputGetBatteryInformation` (`@7`), `XInputGetKeystroke` (`@8`), `XInputGetAudioDeviceIds` (`@9`), and `XInputGetStateEx` (`@100`, exposes PS button as `XINPUT_GAMEPAD_GUIDE`).
  - Translates DS4 → Xbox 360 layout: Cross→A, Circle→B, Square→X, Triangle→Y, L1/R1→LB/RB, Share→Back, Options→Start, L3/R3→LS/RS, PS→Guide, D-pad diagonals, independent 8-bit triggers, Y-inverted 16-bit sticks, battery level, and USB/BT rumble.
  - Up to 4 simultaneous controller slots with lazy hardware discovery and cleanup on `DLL_PROCESS_DETACH`.
- **DirectInput 8 & JoyConfig8 COM / ABI Surface (`src/dinput8/`)**:
  - Thread-safe atomic refcounting (`core:sync`) for `IClassFactory`, `IDirectInput8A/W`, `IDirectInputJoyConfig8`, `IDirectInputDevice8A/W`, `IDirectInputEffect`, `g_live_objects`, and `g_server_locks`.
  - Exact `"stdcall"` vtables matching `dinput.h` and `dinputd.h` slot-for-slot.
  - Implements `IDirectInputJoyConfig8` (`0xEB0D7DFA-1990-4F27-B4D6-EDF2EEC4A44C`) for game launchers (`Acquire`/`Unacquire`, `EnumTypes`, `GetTypeInfo`, `GetConfig` backed by live enumeration, and `GetUserValues`).
  - Exported `DllMain`, `DirectInput8Create` (`@10`, supports `IID_IDirectInput8A`, `IID_IDirectInput8W`, and `IID_IUnknown`), `DllCanUnloadNow`, `DllGetClassObject`, `DllRegisterServer`, and `DllUnregisterServer`.
  - Arbitrary `SetDataFormat` offset remapping (`dataformat.odin`) supporting custom `DIOBJECTDATAFORMAT` structs.
  - `EnumDevices` A/W (properly masks `dwDevType & 0xFF`, matches `DI8DEVTYPE_JOYSTICK`, populates HID `wUsagePage`/`wUsage`), `EnumObjects` / `GetObjectInfo` A/W, `EnumEffects` / `GetEffectInfo` A/W.
  - Extended properties: `DIPROP_BUFFERSIZE`, `DIPROP_AXISMODE`, `DIPROP_GRANULARITY`, `DIPROP_RANGE`, `DIPROP_LOGICALRANGE`, `DIPROP_PHYSICALRANGE`, `DIPROP_DEADZONE`, `DIPROP_SATURATION`, `DIPROP_FFGAIN`, `DIPROP_JOYSTICKID`, `DIPROP_VIDPID`, `DIPROP_INSTANCENAME`, `DIPROP_PRODUCTNAME`, and `DIPROP_GUIDANDPATH`.
- **Raw Windows Backend (`src/backend/windows_rawinput.odin`)**:
  - Discovers Sony DS4 (`0x05C4`, `0x09CC`, `0x0BA0`) and DualSense (`0x0CE6`, `0x0DF2`) HID devices via `GetRawInputDeviceList` / `GetRawInputDeviceInfoW`, filtering strictly to Generic Desktop Joystick (`0x04`) / Gamepad (`0x05`) collections on `UsagePage 0x01` to skip DS4 v2 audio/vendor interfaces.
  - Opens HID handles with `CreateFileW`, triggers DS4 calibration/mode switch via `HidD_GetFeature`, runs a background overlapped `ReadFile` reader thread protected by a `CRITICAL_SECTION`, and sends rumble/LED output via overlapped `WriteFile` (with `HidD_SetOutputReport` fallback).
  - Writes lightweight diagnostic logs to `ds4_input_debug.log`.
  - Live keyboard (`GetAsyncKeyState` + `VK_*` → `DIK_*` table) and mouse (`GetCursorPos` deltas + button transitions) polling with buffered `GetDeviceData`.
- **DualShock 4 Protocol (`src/backend/dualshock.odin`, `docs/dualshock4_spec.md`)**:
  - Full USB `0x01` and Bluetooth `0x11` (`0xA1` CRC-32) input parsing, 12-bit dual-finger touchpad decoding (`1920 × 942`), gyro/accel/temp/status flags, USB `0x02` / BT `0x05` calibration parsing (`0xA3` CRC-32), and USB `0x05` / BT `0x11` (`0xA2` CRC-32) output report builders.

## Building & Testing

```bash
# Run full unit & ABI test suite
odin test tests -collection:dinput8=src -define:ODIN_TEST_THREADS=1

# Cross-compile unified win64 and win32 DLLs (requires mingw-w64 & lld)
./scripts/build_windows.sh

# Build Linux shared library
odin build src/dinput8 -build-mode:shared -out:build/libdinput8.so -collection:dinput8=src
```
