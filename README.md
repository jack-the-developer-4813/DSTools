# DSTools v1.2 — Sony DualSense Bluetooth HID Suite for PowerShell

A zero-dependency, pure PowerShell + C# P/Invoke hardware toolkit for controlling and reading telemetry from a **Sony PS5 DualSense (`VID_054C` / `PID_0CE6`)** directly over **Bluetooth (`0x31` HID reports)**—no DS4Windows, Steam Input, or third-party drivers required.

---

## 1. Requirements & Setup

### System Requirements
* **OS:** Windows 10 / Windows 11 with PowerShell 5.1 or PowerShell 7+
* **Connection:** Sony DualSense paired via native Windows Bluetooth (USB connections use a different HID report format and are intentionally ignored)

### Installation
1. Extract or copy the project folder to **`C:\DSTools`**.
2. Add `C:\DSTools` to your User `PATH` so `Win + R` works from anywhere (run once in PowerShell):
   ```powershell
   \$path = [Environment]::GetEnvironmentVariable("Path", "User")
   if (\$path -notlike "*C:\DSTools*") {
       [Environment]::SetEnvironmentVariable("Path", "\$path;C:\DSTools", "User")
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
* **`C:\DSTools\DSTools.ps1`** — Main C# HID engine (`DSToolsCore`) and PowerShell command wrappers.
* **`C:\DSTools\dstools.cmd`** — Windows `PATH` launcher (`Win + R` -> `dstools`).
* **`C:\DSTools\README.md`** — This documentation manual.

---

## 4. Command Reference

### A. Lighting & Indicators

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Set-DSColor`** | `-Hex "#RRGGBB"` | Unlocks Sony's default blue boot lock (`RELEASE_LEDS = 0x08`) and sets the RGB lightbar to any 24-bit hex color. |
| **`Set-DSMicLed`** | `"Off" \| "On" \| "Pulse"` | Controls the orange Mute Mic LED below the PS button (`0x00` Off, `0x01` Solid, `0x02` Breathing). |
| **`Set-DSPlayerLeds`** | `-Mask <byte>` | Sets the 5 white player indicator LEDs under the touchpad (`0x04` = center dot, `0x1F` = all 5 dots). |
| **`Start-DSLedWave`** | `-SpeedMs <int>` *(default `250`)* | Runs a continuous inward/outward chasing wave across the 5 white player indicator LEDs. |
| **`Start-DSPolice`** | `-IntervalMs <int>` *(alias `-ms`, default `750`)* | GTA wanted-level red/blue emergency lightbar flasher (`Ctrl+C` automatically resets). |
| **`Start-DSRave`** | `-Mode "Rainbow" \| "Strobe"`<br>`-IntervalMs <int>` *(alias `-ms`, default `25`)* | Zero-blink liquid HSV rainbow sweep or 6-color strobe using direct `SendRawPacket` framing (`Ctrl+C` automatically resets). |
| **`Reset-DS`** | *(None)* | Safely parks adaptive trigger motors, stops rumble, and resets LEDs to default. |

**Examples:**
```powershell
Set-DSColor "#00FFFB"                # Electric Cyan
Set-DSColor "#FFA61A"                # Fortnite Legendary Gold
Set-DSColor "#000000"                # Lights Off
Set-DSMicLed "Pulse"                 # Slow orange breathing pulse
Set-DSPlayerLeds 0x04                # Single center player dot
Start-DSLedWave -SpeedMs 125         # Fast 8 Hz player LED wave
Start-DSPolice -ms 750               # GTA V wanted-level red/blue siren
Start-DSRave -Mode Rainbow -ms 25    # Smooth zero-blink RGB spectrum wave
Start-DSRave -Mode Strobe -ms 50     # High-speed 6-color rave strobe
```

---

### B. Adaptive Triggers (`L2` & `R2` Motorized Gears)

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Set-DSTriggers`** | `-Preset "Off" \| "Rigid" \| "Weapon" \| "MachineGun"`<br>`-Trigger "Both" \| "L2" \| "R2"` | Applies built-in trigger motor modes (`0x00` Off, `0x01` Rigid, `0x02` Weapon break wall, `0x06` Vibration). |
| **`Set-DSVibrationTrigger`** | `-Hz <1..63>`<br>`-Strength <0..255>`<br>`-StartPos <0..255>`<br>`-Trigger "R2" \| "L2" \| "Both"` | Custom recoil vibration speed (`Hz` = kicks/sec), torque (`1–8` = game feel, `255` = max), and pull depth start point. |
| **`Set-DSAds`** | `-Tension <0..255>`<br>`-StartPos <0..255>` | Sets smooth aiming resistance on `L2` without overwriting `R2`. |

**Weapon Loadout Examples (Fortnite Fire-Rate Matched):**
```powershell
# Pump Shotgun (1 Hz heavy kick at 50% pull) + Smooth L2 ADS
Set-DSAds -Tension 45
Set-DSVibrationTrigger -Hz 1 -Strength 6 -StartPos 127 -Trigger "R2"

# Heavy Assault Rifle / AK (4 Hz)
Set-DSVibrationTrigger -Hz 4 -Strength 4 -StartPos 24 -Trigger "R2"

# Rapid-Fire SMG (15 Hz)
Set-DSVibrationTrigger -Hz 15 -Strength 3 -StartPos 24 -Trigger "R2"

# Reset Both Triggers to Normal
Set-DSTriggers -Preset "Off" -Trigger "Both"
```

---

### C. Interactive Loops & Live Telemetry
*(All interactive loops exit cleanly when you tap **`Circle (O)`** on the controller, press **`Q` / `Esc`**, or hit **`Ctrl + C`**.)*

| Command | Parameters | Description |
| :--- | :--- | :--- |
| **`Get-DSBattery`** | *(None)* | Reads byte `54` (`0x36`) to display exact battery `%`, `Discharging` / `Charging` / `Fully Charged` status, raw fuel-gauge level (`0/10`–`10/10`), and raw hex byte (`0x01`–`0x2A`). |
| **`Start-DSMinigun`** | `-MinHz 4 -MaxHz 63`<br>`-Strength 4 -StartPos 16`<br>`-RampUpSec 3.5 -RampDownSec 2.5` | Reads live `R2` pressure (`byte 7`) and smoothly ramps trigger kick speed from `MinHz` up to `MaxHz` while held, spinning back down on release. |
| **`Start-DSTouchPaint`** | *(None)* | Turns the `1920 × 1080` capacitive touchpad into a live HSV color wheel (`X` = Hue, `Y` = Brightness) and prints the live `#HEX` code. |
| **`Start-DSTrackpad`** | *(None)* | Maps the `1920 × 1080` touchpad 1:1 to a `1920 × 1080` screen (`R1` = Left Click, `L1` = Right Click). |
| **`Watch-DSSticks`** | *(None)* | Streams live `0–255` (center `128`) and `-1.00` to `+1.00` stick coordinates to verify centering and endpoint saturation. |
| **`Watch-DSMotion`** | *(None)* | Streams live 6-axis gyroscope (pitch/yaw/roll angular velocity) and 3-axis accelerometer (`X/Y/Z` G-force) telemetry. |

---

## 5. Bluetooth Protocol Reference (`0x31` Report)
* **Device Discovery:** Queries `HKLM:\SYSTEM\CurrentControlSet\Enum\HID\*00001124*054C*0CE6*` (Bluetooth HID service GUID `00001124`) to target the active wireless interface and ignore offline USB entries (`MI_03`).
* **Extended Mode Handshake:** Reading **Feature Report `0x05`** switches the DualSense out of basic compatibility mode into full 78-byte `0x31` reports.
* **CRC32 Checksum:** Bytes `74–77` store a standard IEEE 802.3 CRC32 computed over prefix byte `0xA2` followed by bytes `0–73`.
* **Lightbar Unlock & Zero-Blink Streaming:** Over Bluetooth, `valid_flag1` (byte `3`) must first receive `0x08` (`RELEASE_LEDS`) before `0x04` (`LIGHTBAR_CONTROL_ENABLE`) + RGB bytes `46, 47, 48` take effect. For continuous animations (`Start-DSRave`), `SendRawPacket` sends `0x04` directly without re-sending the `0x08`/`0x02` fade-out setup byte so transitions never blink.

---

## 6. Troubleshooting & Hardware Notes
* **"DualSense asleep — tap PS button":** The controller powered off after idling or hitting low battery (`0x00`). Tap the **PS button**, wait 2 seconds for Bluetooth to reconnect, and re-run your command.
* **Trigger still feels slightly stiff after `Off`:** The internal worm-gear cam stays parked against the trigger paddle until you squeeze the trigger down once to push the cam back to its home stop.
* **Motor longevity & battery life:** Continuous high-strength trigger vibration draws extra current and warms the trigger motors. Stick to `-Strength 3` through `6` (matching Sony's native game range) for extended sessions.
