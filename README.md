# DSTools v1.3 — Bare-Metal DualSense Bluetooth HID Suite for PowerShell

A zero-dependency, pure PowerShell + C# P/Invoke hardware toolkit for controlling and reading telemetry from **Sony PS5 DualSense (`VID_054C` / `PID_0CE6`)** and **DualSense Edge (`VID_054C` / `PID_0DF2`)** controllers directly over **Bluetooth (`0x31` HID reports)**—no DS4Windows, Steam Input, or third-party drivers required.

**[Interactive Documentation & Cmdlet Reference →](https://github.io)**

---

## 1. Requirements & Setup

### System Requirements
* **OS:** Windows 10 / Windows 11 with **PowerShell 7+** *(if launched in PowerShell 5.1, Smart Bootup can automatically relaunch or install PowerShell 7 via `winget`)*
* **Connection:** Sony DualSense or DualSense Edge paired via native Windows Bluetooth (`Service UUID 00001124`). USB connections use a different HID report format and are intentionally ignored.

### Installation
1. Download or extract the project folder to **`C:\DSTools`**.
2. Add `C:\DSTools` to your User `PATH` so `Win + R` works from anywhere (run once in PowerShell):
   ```powershell
   \$path = [Environment]::GetEnvironmentVariable("Path", "User")
   if (\$path -notlike "*C:\DSTools*") {
       [Environment]::SetEnvironmentVariable("Path", "\$path;C:\DSTools".TrimStart(';'), "User")
   }
   ```
3. *(Optional)* If script execution is restricted on your PC, allow local scripts:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   ```

---

## 2. Quick Launch
* **From Anywhere (`Win + R`):** Press `Win + R`, type **`dstools`**, and hit **Enter**.
* **Inside Any Existing PowerShell Tab:**
  ```powershell
  . C:\DSTools\DSTools.ps1
  ```
* **Show Command Menu Anytime:**
  ```powershell
  Get-DSTools
  ```

---

## 3. File Layout (`C:\DSTools`)
* **`C:\DSTools\DSTools.ps1`** — Main inline C# Win32 HID engine (`DSToolsCore`) and 16 PowerShell cmdlets.
* **`C:\DSTools\dstools.cmd`** — Windows `PATH` launcher (`Win + R` → `dstools`) with Smart Bootup.
* **`C:\DSTools\Eula.txt`** — MIT License terms, electromechanical actuator safety guidelines, and photosensitivity warnings.
* **`C:\DSTools\README.md`** — Documentation manual.

---

## 4. Command Reference (16 Cmdlets)

### A. Lighting & LEDs

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Set-DSColor`** | `-Hex "#RRGGBB"` | Unlocks Sony's default blue boot lock (`RELEASE_LEDS = 0x08`) and sets the RGB lightbar to any 24-bit hex color. |
| **`Set-DSRgb`** | `-R <0..255> -G <0..255> -B <0..255>` | Sets the RGB lightbar directly using individual 8-bit red, green, and blue channels. |
| **`Set-DSMicLed`** | `"Off" \| "On" \| "Pulse"` | Controls the orange Mute Mic LED below the PS button (`0x00` Off, `0x01` Solid, `0x02` Breathing). |
| **`Set-DSPlayerLeds`** | `-Mask <byte>` `[-Instant]` | Sets the 5 white player indicator LEDs under the touchpad (`0x04` = center dot, `0x1F` = all 5 dots; `-Instant` disables fade). |
| **`Start-DSLedWave`** | `-SpeedMs <int>` *(default `250`)* | Runs a continuous inward/outward chasing wave across the 5 white player indicator LEDs. |
| **`Start-DSPolice`** | `-IntervalMs <int>` *(alias `-ms`, default `750`)* | GTA wanted-level red/blue emergency lightbar flasher (`Circle`, `Q`, `Esc`, or `Ctrl+C` automatically resets). |
| **`Start-DSRave`** | `-Mode "Rainbow" \| "Strobe"`<br>`-IntervalMs <int>` *(alias `-ms`, default `25`)* | Zero-blink liquid HSV rainbow sweep or 6-color strobe using direct `SendRawPacket` framing (`Circle`, `Q`, `Esc`, or `Ctrl+C` resets). |

**Examples:**
```powershell
Set-DSColor "#00FFFB"                # Electric Cyan
Set-DSColor "#FFA61A"                # Fortnite Legendary Gold
Set-DSRgb 255 0 128                  # Direct RGB channels
Set-DSMicLed "Pulse"                 # Slow orange breathing pulse
Set-DSPlayerLeds 0x04 -Instant       # Instant single center player dot
Start-DSLedWave -SpeedMs 125         # Fast 8 Hz player LED wave
Start-DSPolice -ms 750               # GTA V wanted-level red/blue siren
Start-DSRave -Mode Rainbow -ms 25    # Smooth zero-blink RGB spectrum wave
Start-DSRave -Mode Strobe -ms 50     # High-speed 6-color rave strobe
```

---

### B. Triggers & Haptics (`L2` / `R2` Gears & Rumble)

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Set-DSTrigger`** | `-Trigger "R2" \| "L2" \| "Both"`<br>`-Mode "Off" \| "Continuous" \| "Section" \| "MachineGun"`<br>`-StartPos -EndPos -Force -Frequency` | Configures adaptive trigger resistance profiles, start/end travel bounds, force strength, and vibration frequency. |
| **`Set-DSRumble`** | `-Left <0..255> -Right <0..255>`<br>`[-DurationMs <int>]` | Drives the left (heavy low-frequency) and right (high-frequency) eccentric rumble motors, with optional timed auto-stop. |
| **`Start-DSMinigun`** | `-MinHz 4 -MaxHz 63`<br>`-Strength 4 -StartPos 16`<br>`-RampUpSec 3.5 -RampDownSec 2.5` | Interactive rotary minigun simulation: reads live `R2` pressure to spin up trigger recoil, rumble, LED heat gradient, and overheat alert. |

**Weapon Loadout & Haptic Examples:**
```powershell
# Pump Shotgun (heavy kick at 50% pull) + Smooth L2 ADS
Set-DSTrigger L2 Continuous -StartPos 20 -Force 45
Set-DSTrigger R2 MachineGun -StartPos 127 -Force 6 -Frequency 1

# Heavy Assault Rifle / AK (4 Hz)
Set-DSTrigger R2 MachineGun -StartPos 24 -Force 4 -Frequency 4

# Rapid-Fire SMG / Rotary Minigun (24 Hz)
Set-DSTrigger R2 MachineGun -StartPos 35 -Force 5 -Frequency 24

# Timed Dual-Motor Rumble Pulse (Left=200, Right=100 for 500ms)
Set-DSRumble 200 100 500

# Interactive Rotary Minigun Loop (Hold R2 to spin up, Circle/Q/Esc to exit)
Start-DSMinigun
```

---

### C. Telemetry & Touch
*(All interactive loops exit cleanly when you tap **`Circle (O)`** on the controller, press **`Q` / `Esc`**, or hit **`Ctrl + C`**.)*

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Get-DSBattery`** | *(None)* | Returns a structured PowerShell object with exact battery `%`, `Discharging` / `Charging` / `Fully Charged` status, fuel-gauge level (`0/10`–`10/10`), and raw hex byte (`0x36`). |
| **`Start-DSTouchPaint`** | *(None)* | Turns the `1920 × 1080` capacitive touchpad into a live HSV color wheel (`X` = Hue, `Y` = Brightness) and prints the live `#HEX` code. |
| **`Start-DSTrackpad`** | *(None)* | Maps the `1920 × 1080` touchpad across multi-monitor Windows setups (`R1` = Left Click, `L1` = Right Click). |
| **`Watch-DSSticks`** | *(None)* | Streams live `0–255` (center `128`) and `-1.00` to `+1.00` stick coordinates to verify centering and endpoint saturation. |
| **`Watch-DSMotion`** | *(None)* | Streams live 6-axis gyroscope (pitch/yaw/roll angular velocity) and 3-axis accelerometer (`X/Y/Z` G-force) telemetry. |

---

### D. System & Safety

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Test-DSController`** | *(None)* | Scans Windows HID device paths for active Bluetooth DualSense / DualSense Edge controllers and verifies live handle connectivity. |
| **`Get-DSVersion`** | *(None)* | Displays DSTools build version, active controller model/PID, and HID protocol info. |
| **`Reset-DS`** | *(None)* | Safely sends mode `0x00` with valid trigger flags to park adaptive trigger worm-gear cams at home rest, stops rumble, and resets LEDs. |

---

## 5. Bluetooth Protocol Reference (`0x31` Report)
* **Device Discovery & Live Handle Verification:** Queries `HKLM:\SYSTEM\CurrentControlSet\Enum\HID` for Bluetooth HID Service UUID `00001124` (`PID_0CE6` & `PID_0DF2`) and verifies a live `CreateFile` handle so offline paired entries and USB interfaces are skipped.
* **Extended Mode Handshake:** Reading **Feature Report `0x05`** switches the controller out of basic compatibility mode into full 78-byte `0x31` reports.
* **78-Byte Signed Reports (CRC-32):** Every outgoing Bluetooth output report is prefixed with `0x31 0x02` and signed at bytes `74–77` using an IEEE 802.3 CRC-32 seeded with `0xA2` over bytes `0–73`.
* **Lightbar Unlock & Zero-Blink Streaming:** Over Bluetooth, `valid_flag1` (byte `3`) must first receive `0x08` (`RELEASE_LEDS`) before `0x04` (`LIGHTBAR_CONTROL_ENABLE`) + RGB bytes `46, 47, 48` take effect. For continuous animations (`Start-DSRave`), `SendRawPacket` streams `0x04` directly without re-sending the fade-out byte so transitions never blink.
* **Worm-Gear Cam Parking:** `Reset-DS` sends mode `0x00` with valid trigger flags so internal worm-gear cams actively drive back to home rest rather than stalling mid-travel.

---

## 6. Hardware Safety & Troubleshooting
* **Hardware & Photosensitivity Safety:** Always exit interactive loops cleanly using **`Circle (O)`**, **`Q`**, **`Esc`**, or **`Ctrl+C`** so the `try/finally` block runs `Reset-DS`. Never pry triggers against active motor resistance, and see [`Eula.txt`](Eula.txt) for full actuator wear and photosensitive epilepsy warnings.
* **"DualSense asleep — tap PS button":** The controller powered off after idling or hitting low battery (`0x00`). Tap the **PS button**, wait 2 seconds for Bluetooth to reconnect, and re-run your command.
* **Motor longevity & battery life:** Continuous high-force trigger vibration draws extra current and warms the trigger motors. Stick to moderate force values (`3`–`6`, matching Sony's native game range) for extended sessions.

---

## License
Released under the **MIT License** — see [`Eula.txt`](Eula.txt) for full license terms and safety notices.