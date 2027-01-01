# DualShock 4 (DS4) HID Protocol Specification

Reference notes derived from:
- Chromium `device/gamepad/dualshock4_controller.cc`
- Linux kernel `drivers/hid/hid-playstation.c`
- Game Controller Collective Wiki (`Sony_DualShock_4/Data_Structures`)

## Device IDs (Sony VID `0x054C`)
| Product ID | Model |
| --- | --- |
| `0x05C4` | DualShock 4 v1 (`CUH-ZCT1`) |
| `0x09CC` | DualShock 4 v2 (`CUH-ZCT2`) |
| `0x0BA0` | DualShock 4 USB Wireless Adaptor |

## CRC-32 Checksums (Bluetooth Reports)
Standard IEEE 802.3 CRC-32 (reflected polynomial `0xEDB88320`, init `0xFFFFFFFF`, final XOR `0xFFFFFFFF`), seeded with a 1-byte Bluetooth HID header **not** stored inside the report buffer. Stored little-endian in the final 4 bytes of the report.

| Report Direction | Seed Byte |
| --- | --- |
| Bluetooth Input (`0x11`) | `0xA1` |
| Bluetooth Output (`0x11`) | `0xA2` |
| Bluetooth Feature (`0x05` calibration, etc.) | `0xA3` |

## Common Controller Data Block (30 bytes)
Starts at byte **1** in USB `0x01`, and byte **3** in Bluetooth `0x11`.

| Offset | Size | Field |
| --- | --- | --- |
| `+0` | 1 | Left stick X (`0..255`, `128` center) |
| `+1` | 1 | Left stick Y (`0..255`, `128` center) |
| `+2` | 1 | Right stick X (`0..255`, `128` center) |
| `+3` | 1 | Right stick Y (`0..255`, `128` center) |
| `+4` | 1 | Bits `0..3`: D-pad hat (`0`=N .. `7`=NW, `8`=neutral); bit `4`: Square; `5`: Cross; `6`: Circle; `7`: Triangle |
| `+5` | 1 | Bit `0`: L1; `1`: R1; `2`: L2; `3`: R2; `4`: Share; `5`: Options; `6`: L3; `7`: R3 |
| `+6` | 1 | Bit `0`: PS; `1`: Touchpad click; bits `2..7`: 6-bit sequence counter |
| `+7` | 1 | L2 analog trigger (`0..255`) |
| `+8` | 1 | R2 analog trigger (`0..255`) |
| `+9` | 2 | Sensor timestamp (`u16` LE) |
| `+11` | 1 | Sensor temperature (`u8`) |
| `+12` | 6 | Gyroscope pitch, yaw, roll (`3 × i16` LE) |
| `+18` | 6 | Accelerometer X, Y, Z (`3 × i16` LE) |
| `+24` | 5 | Reserved / padding |
| `+29` | 1 | `status0`: bits `0..3`: battery level; bit `4`: USB/charging cable; bit `5`: headphones; bit `6`: microphone |

## Input Reports

### USB Input Report `0x01` (64 bytes; minimal BT `0x01` is 10 bytes)
- `0`: Report ID `0x01`
- `1..30`: Common controller data block (minimal 10-byte report stops after byte 9)
- `31..32`: Padding
- `33`: `touches_count` (`0..3`)
- `34..60`: `touches[3]` (9 bytes each)
- `61..63`: Padding

### Bluetooth Full Input Report `0x11` (78 bytes)
- `0`: Report ID `0x11`
- `1..2`: Header / padding
- `3..32`: Common controller data block
- `33..34`: Padding
- `35`: `touches_count` (`0..4`)
- `36..71`: `touches[4]` (9 bytes each)
- `72..73`: Padding
- `74..77`: CRC-32 (`u32` LE, seed `0xA1` over bytes `0..73`)

### Touchpad Packet (9 bytes) & Coordinate Packing (`1920 × 942`)
- `pkt[0]`: Touch packet timestamp (`u8`)
- `pkt[1..4]`, `pkt[5..8]`: Two 4-byte `TouchData` entries:
  - `td[0]`: bits `0..6` = tracking ID; bit `7` = invalid flag (`0` = finger active)
  - `td[1]`: X bits `0..7`
  - `td[2]`: bits `0..3` = X bits `8..11`; bits `4..7` = Y bits `0..3`
  - `td[3]`: Y bits `4..11`

## Output Reports (Rumble & Lightbar)

Valid flag bits: `0x01` = rumble motors, `0x02` = lightbar RGB, `0x04` = LED flash.

### USB Output Report `0x05` (32 bytes)
- `0`: `0x05`
- `1`: Valid flags (`0x07` / `0xFF`)
- `4`: Weak (right/high-freq) rumble motor (`0..255`)
- `5`: Strong (left/low-freq) rumble motor (`0..255`)
- `6..8`: Lightbar R, G, B
- `9..10`: Flash on / flash off duration

### Bluetooth Output Report `0x11` (78 bytes)
- `0`: `0x11`
- `1`: `0xC0` (`0x80` HID | `0x40` CRC32)
- `2`: `0x00`
- `3`: Valid flags (`0x07` / `0xF1` etc.)
- `6`: Weak (right) rumble motor (`0..255`)
- `7`: Strong (left) rumble motor (`0..255`)
- `8..10`: Lightbar R, G, B
- `11..12`: Flash on / flash off duration
- `74..77`: CRC-32 (`u32` LE, seed `0xA2` over bytes `0..73`)

## IMU Calibration Feature Reports

Requesting calibration on Bluetooth also switches the DS4 from minimal `0x01` reports to full `0x11` reports.

### USB Feature Report `0x02` (37 bytes)
- `0`: `0x02`
- `1..6`: `gyro_pitch_bias`, `gyro_yaw_bias`, `gyro_roll_bias` (`i16` LE)
- `7..18`: `gyro_pitch_plus`, `gyro_pitch_minus`, `gyro_yaw_plus`, `gyro_yaw_minus`, `gyro_roll_plus`, `gyro_roll_minus` (`i16` LE)
- `19..22`: `gyro_speed_plus`, `gyro_speed_minus` (`i16` LE)
- `23..34`: `accel_x_plus`, `accel_x_minus`, `accel_y_plus`, `accel_y_minus`, `accel_z_plus`, `accel_z_minus` (`i16` LE)
- `35..36`: Reserved

### Bluetooth Feature Report `0x05` (41 bytes)
- `0`: `0x05`
- `1..6`: `gyro_pitch_bias`, `gyro_yaw_bias`, `gyro_roll_bias` (`i16` LE)
- `7..18`: `gyro_pitch_plus`, `gyro_yaw_plus`, `gyro_roll_plus`, `gyro_pitch_minus`, `gyro_yaw_minus`, `gyro_roll_minus` (`i16` LE)
- `19..22`: `gyro_speed_plus`, `gyro_speed_minus` (`i16` LE)
- `23..34`: `accel_x_plus`, `accel_x_minus`, `accel_y_plus`, `accel_y_minus`, `accel_z_plus`, `accel_z_minus` (`i16` LE)
- `35..36`: Reserved
- `37..40`: CRC-32 (`u32` LE, seed `0xA3` over bytes `0..36`)
