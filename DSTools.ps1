if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host "`n[!] DSTools v1.3 requires PowerShell 7+ (you are running PowerShell $($PSVersionTable.PSVersion))." -ForegroundColor Yellow
    $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($pwsh) {
        $ans = Read-Host "PowerShell 7 is installed! Relaunch DSTools in pwsh now? (Y/N)"
        if ($ans -match '^[Yy]') {
            & $pwsh.Source -NoExit -ExecutionPolicy Bypass -Command ". '$PSCommandPath'"
        }
    } else {
        $ans = Read-Host "PowerShell 7 (pwsh) was not found. Download & install it via winget now? (Y/N)"
        if ($ans -match '^[Yy]') {
            winget install --id Microsoft.PowerShell --source winget --accept-package-agreements --accept-source-agreements
            $pwsh = Get-Command pwsh.exe -ErrorAction SilentlyContinue
            if (-not $pwsh -and (Test-Path "$env:ProgramFiles\PowerShell\7\pwsh.exe")) {
                $pwsh = Get-Command "$env:ProgramFiles\PowerShell\7\pwsh.exe"
            }
            if ($pwsh) {
                Write-Host "[OK] PowerShell 7 installed! Launching DSTools..." -ForegroundColor Green
                & $pwsh.Source -NoExit -ExecutionPolicy Bypass -Command ". '$PSCommandPath'"
            } else {
                Write-Host "Installed! Please open a new terminal and run 'pwsh' -> 'dstools'." -ForegroundColor Cyan
            }
        }
    }
    return
}
# ==============================================================================
# DSTools v1.3 - Sony DualSense & DualSense Edge Bluetooth HID Suite
# Zero-Dependency Pure PowerShell + C# P/Invoke Hardware Toolkit
# ==============================================================================

$CSharpSource = @"
using System;
using System.Runtime.InteropServices;
using System.Threading;
using Microsoft.Win32.SafeHandles;

public class DSToolsCore {
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern SafeFileHandle CreateFile(
        string lpFileName, uint dwDesiredAccess, uint dwShareMode,
        IntPtr lpSecurityAttributes, uint dwCreationDisposition,
        uint dwFlagsAndAttributes, IntPtr hTemplateFile);

    [DllImport("hid.dll", SetLastError = true)]
    public static extern bool HidD_GetFeature(SafeFileHandle HidDeviceObject, byte[] ReportBuffer, int ReportBufferLength);

    [DllImport("user32.dll")]
    public static extern bool SetCursorPos(int X, int Y);

    [DllImport("user32.dll")]
    public static extern void mouse_event(uint dwFlags, int dx, int dy, uint dwData, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    public static extern int GetSystemMetrics(int nIndex);

    private static byte[] NewBytes(int len) { return (byte[])Array.CreateInstance(typeof(byte), len); }
    private static uint[] NewUInts(int len) { return (uint[])Array.CreateInstance(typeof(uint), len); }
    private static byte Get(byte[] b, int idx) { return b[idx]; }
    private static void Set(byte[] b, int idx, byte val) { b[idx] = val; }

    private static readonly uint[] CrcTable = NewUInts(256);
    static DSToolsCore() {
        for (uint i = 0; i < 256; i++) {
            uint c = i;
            for (int k = 0; k < 8; k++) c = ((c & 1) != 0) ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
            CrcTable[i] = c;
        }
    }

    public static uint ComputeCrc32(byte[] data, int length) {
        uint crc = 0xFFFFFFFF;
        for (int i = 0; i < length; i++) crc = CrcTable[(crc ^ data[i]) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFF;
    }

    private static byte ClampByte(double v, int min, int max) {
        if (v < min) return (byte)min;
        if (v > max) return (byte)max;
        return (byte)v;
    }

    private static double ClampDouble(double v, double min, double max) {
        if (v < min) return min;
        if (v > max) return max;
        return v;
    }

    public static bool HasQuitKey() {
        try {
            while (Console.KeyAvailable) {
                var key = Console.ReadKey(true).Key;
                if (key == ConsoleKey.Q || key == ConsoleKey.Escape) return true;
            }
        } catch { }
        return false;
    }

    public static bool SendRawPacket(string devicePath, byte[] pkt, bool releaseLeds) {
        using (var handle = CreateFile(devicePath, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return false;
            byte[] feat = NewBytes(64); Set(feat, 0, 0x05);
            HidD_GetFeature(handle, feat, 64);

            byte[] outBuf = NewBytes(78);
            Set(outBuf, 0, 0x31); Set(outBuf, 1, 0x02);
            Array.Copy(pkt, 0, outBuf, 2, 72);

            if (releaseLeds) {
                byte[] unlock = NewBytes(78);
                Set(unlock, 0, 0x31); Set(unlock, 1, 0x02); Set(unlock, 2, 0x08);
                byte[] uCrc = NewBytes(75); Set(uCrc, 0, 0xA2);
                Array.Copy(unlock, 0, uCrc, 1, 74);
                uint uc = ComputeCrc32(uCrc, 75);
                Set(unlock, 74, (byte)(uc & 0xFF)); Set(unlock, 75, (byte)((uc >> 8) & 0xFF));
                Set(unlock, 76, (byte)((uc >> 16) & 0xFF)); Set(unlock, 77, (byte)((uc >> 24) & 0xFF));
                using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                    fs.Write(unlock, 0, 78); fs.Flush();
                }
                Thread.Sleep(15);
            }

            byte[] crcBuf = NewBytes(75); Set(crcBuf, 0, 0xA2);
            Array.Copy(outBuf, 0, crcBuf, 1, 74);
            uint crc = ComputeCrc32(crcBuf, 75);
            Set(outBuf, 74, (byte)(crc & 0xFF)); Set(outBuf, 75, (byte)((crc >> 8) & 0xFF));
            Set(outBuf, 76, (byte)((crc >> 16) & 0xFF)); Set(outBuf, 77, (byte)((crc >> 24) & 0xFF));

            using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                fs.Write(outBuf, 0, 78); fs.Flush();
            }
            return true;
        }
    }

    public static bool SetRgb(string devicePath, byte r, byte g, byte b) {
        byte[] pkt = NewBytes(72);
        Set(pkt, 1, 0x04); Set(pkt, 44, r); Set(pkt, 45, g); Set(pkt, 46, b);
        return SendRawPacket(devicePath, pkt, true);
    }

    public static bool SetTrigger(string devicePath, string side, byte mode, byte p1, byte p2, byte p3, byte p4, byte p5, byte p6) {
        byte[] pkt = NewBytes(72);
        int offset = (side.ToUpper() == "L2") ? 22 : 11;
        Set(pkt, 0, (byte)((side.ToUpper() == "L2") ? 0x08 : 0x04));
        Set(pkt, offset, mode); Set(pkt, offset + 1, p1); Set(pkt, offset + 2, p2);
        Set(pkt, offset + 3, p3); Set(pkt, offset + 4, p4); Set(pkt, offset + 5, p5); Set(pkt, offset + 6, p6);
        return SendRawPacket(devicePath, pkt, false);
    }

    public static byte[] ReadSinglePacket(string devicePath) {
        using (var handle = CreateFile(devicePath, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return null;
            byte[] feat = NewBytes(64); Set(feat, 0, 0x05);
            HidD_GetFeature(handle, feat, 64);
            using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = NewBytes(78);
                int read = fs.Read(inBuf, 0, 78);
                return (read >= 56) ? inBuf : null;
            }
        }
    }
    public static void RunTrackpad(string devicePath) {
        using (var handle = CreateFile(devicePath, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return;
            byte[] feat = NewBytes(64); Set(feat, 0, 0x05);
            HidD_GetFeature(handle, feat, 64);
            int screenW = Math.Max(1, GetSystemMetrics(0));
            int screenH = Math.Max(1, GetSystemMetrics(1));
            using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = NewBytes(78);
                bool wasDown = false;
                while (!HasQuitKey()) {
                    int read = fs.Read(inBuf, 0, 78);
                    if (read < 40) continue;
                    if ((Get(inBuf, 9) & 0x40) != 0) break;
                    bool touching = (Get(inBuf, 34) & 0x80) == 0;
                    if (touching) {
                        int tx = Get(inBuf, 35) | ((Get(inBuf, 36) & 0x0F) << 8);
                        int ty = ((Get(inBuf, 36) & 0xF0) >> 4) | (Get(inBuf, 37) << 4);
                        SetCursorPos((int)((tx / 1920.0) * screenW), (int)((ty / 1080.0) * screenH));
                    }
                    bool isDown = (Get(inBuf, 10) & 0x02) != 0;
                    if (isDown && !wasDown) mouse_event(0x02, 0, 0, 0, UIntPtr.Zero);
                    else if (!isDown && wasDown) mouse_event(0x04, 0, 0, 0, UIntPtr.Zero);
                    wasDown = isDown;
                }
            }
        }
    }

    public static void RunMinigun(string devicePath) {
        using (var handle = CreateFile(devicePath, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return;
            byte[] feat = NewBytes(64); Set(feat, 0, 0x05);
            HidD_GetFeature(handle, feat, 64);

            using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                byte[] unlock = NewBytes(78);
                Set(unlock, 0, 0x31); Set(unlock, 1, 0x02); Set(unlock, 2, 0x08);
                byte[] uCrc = NewBytes(75); Set(uCrc, 0, 0xA2);
                Array.Copy(unlock, 0, uCrc, 1, 74);
                uint uc = ComputeCrc32(uCrc, 75);
                Set(unlock, 74, (byte)(uc & 0xFF)); Set(unlock, 75, (byte)((uc >> 8) & 0xFF));
                Set(unlock, 76, (byte)((uc >> 16) & 0xFF)); Set(unlock, 77, (byte)((uc >> 24) & 0xFF));
                fs.Write(unlock, 0, 78); fs.Flush();

                byte[] inBuf = NewBytes(78);
                byte[] outBuf = NewBytes(78);
                byte[] crcBuf = NewBytes(75);
                double spin = 0.0;
                long lastTicks = DateTime.UtcNow.Ticks;

                while (!HasQuitKey()) {
                    int read = fs.Read(inBuf, 0, 78);
                    if (read < 50) continue;
                    if ((Get(inBuf, 9) & 0x40) != 0) break;

                    long nowTicks = DateTime.UtcNow.Ticks;
                    double dt = (nowTicks - lastTicks) / 10000000.0;
                    lastTicks = nowTicks;
                    if (dt > 0.1) dt = 0.1;

                    byte r2 = Get(inBuf, 7);
                    double target = (r2 > 15) ? ((r2 - 15) / 240.0) : 0.0;

                    if (target > spin) spin = Math.Min(target, spin + dt * 0.85);
                    else spin = Math.Max(0.0, spin - dt * 0.50);

                    Array.Clear(outBuf, 0, 78);
                    Set(outBuf, 0, 0x31); Set(outBuf, 1, 0x02);
                    Set(outBuf, 2, 0x07); Set(outBuf, 3, 0x15);

                    byte heavyRumble = ClampByte(spin * 235, 0, 255);
                    byte lightRumble = ClampByte((spin > 0.1) ? (40 + spin * 215) : 0, 0, 255);
                    Set(outBuf, 4, heavyRumble); Set(outBuf, 5, lightRumble);
                    Set(outBuf, 40, (spin >= 0.99) ? (byte)0x01 : (byte)0x00);

                    if (spin > 0.05) {
                        Set(outBuf, 13, 0x06);
                        Set(outBuf, 14, ClampByte(spin * 7, 1, 7));
                        Set(outBuf, 15, ClampByte(2 + spin * 6, 2, 8));
                        Set(outBuf, 16, ClampByte(4 + spin * 58, 4, 63));
                    } else {
                        Set(outBuf, 13, 0x00);
                    }

                    byte pLeds = 0x20;
                    if (spin > 0.05) pLeds |= 0x01;
                    if (spin > 0.25) pLeds |= 0x02;
                    if (spin > 0.50) pLeds |= 0x04;
                    if (spin > 0.75) pLeds |= 0x08;
                    if (spin > 0.95) pLeds |= 0x10;
                    Set(outBuf, 45, pLeds);

                    if (spin >= 0.99) {
                        Set(outBuf, 46, 255); Set(outBuf, 47, 45); Set(outBuf, 48, 0);
                    } else {
                        Set(outBuf, 46, ClampByte(spin * 255, 0, 255));
                        Set(outBuf, 47, ClampByte((1.0 - spin) * 180, 0, 255));
                        Set(outBuf, 48, ClampByte((1.0 - spin) * 255, 0, 255));
                    }

                    Set(crcBuf, 0, 0xA2);
                    Array.Copy(outBuf, 0, crcBuf, 1, 74);
                    uint crc = ComputeCrc32(crcBuf, 75);
                    Set(outBuf, 74, (byte)(crc & 0xFF)); Set(outBuf, 75, (byte)((crc >> 8) & 0xFF));
                    Set(outBuf, 76, (byte)((crc >> 16) & 0xFF)); Set(outBuf, 77, (byte)((crc >> 24) & 0xFF));

                    fs.Write(outBuf, 0, 78); fs.Flush();
                }
            }
        }
    }
    public static void RunTouchPaint(string devicePath) {
        using (var handle = CreateFile(devicePath, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return;
            byte[] feat = NewBytes(64); Set(feat, 0, 0x05);
            HidD_GetFeature(handle, feat, 64);

            using (var fs = new System.IO.FileStream(handle, System.IO.FileAccess.ReadWrite, 78, false)) {
                byte[] unlock = NewBytes(78);
                Set(unlock, 0, 0x31); Set(unlock, 1, 0x02); Set(unlock, 2, 0x08);
                byte[] uCrc = NewBytes(75); Set(uCrc, 0, 0xA2);
                Array.Copy(unlock, 0, uCrc, 1, 74);
                uint uc = ComputeCrc32(uCrc, 75);
                Set(unlock, 74, (byte)(uc & 0xFF)); Set(unlock, 75, (byte)((uc >> 8) & 0xFF));
                Set(unlock, 76, (byte)((uc >> 16) & 0xFF)); Set(unlock, 77, (byte)((uc >> 24) & 0xFF));
                fs.Write(unlock, 0, 78); fs.Flush();

                byte[] inBuf = NewBytes(78);
                byte[] outBuf = NewBytes(78);
                byte[] crcBuf = NewBytes(75);
                byte lastR = 0, lastG = 120, lastB = 255;

                while (!HasQuitKey()) {
                    int read = fs.Read(inBuf, 0, 78);
                    if (read < 40) continue;
                    if ((Get(inBuf, 9) & 0x40) != 0) break;

                    bool touching = (Get(inBuf, 34) & 0x80) == 0;
                    if (touching) {
                        int tx = Get(inBuf, 35) | ((Get(inBuf, 36) & 0x0F) << 8);
                        int ty = ((Get(inBuf, 36) & 0xF0) >> 4) | (Get(inBuf, 37) << 4);
                        double hue = ClampDouble((tx / 1920.0) * 360.0, 0.0, 360.0);
                        double val = ClampDouble(1.0 - (ty / 1080.0) * 0.85, 0.15, 1.0);

                        double c = val;
                        double x = c * (1.0 - Math.Abs((hue / 60.0) % 2.0 - 1.0));
                        double r1 = 0, g1 = 0, b1 = 0;
                        if (hue < 60) { r1 = c; g1 = x; }
                        else if (hue < 120) { r1 = x; g1 = c; }
                        else if (hue < 180) { g1 = c; b1 = x; }
                        else if (hue < 240) { g1 = x; b1 = c; }
                        else if (hue < 300) { r1 = x; b1 = c; }
                        else { r1 = c; b1 = x; }

                        lastR = (byte)(r1 * 255); lastG = (byte)(g1 * 255); lastB = (byte)(b1 * 255);
                    }

                    Array.Clear(outBuf, 0, 78);
                    Set(outBuf, 0, 0x31); Set(outBuf, 1, 0x02);
                    Set(outBuf, 2, 0x03); Set(outBuf, 3, 0x04);
                    Set(outBuf, 4, touching ? (byte)25 : (byte)0);
                    Set(outBuf, 5, touching ? (byte)45 : (byte)0);
                    Set(outBuf, 46, lastR); Set(outBuf, 47, lastG); Set(outBuf, 48, lastB);

                    Set(crcBuf, 0, 0xA2);
                    Array.Copy(outBuf, 0, crcBuf, 1, 74);
                    uint crc = ComputeCrc32(crcBuf, 75);
                    Set(outBuf, 74, (byte)(crc & 0xFF)); Set(outBuf, 75, (byte)((crc >> 8) & 0xFF));
                    Set(outBuf, 76, (byte)((crc >> 16) & 0xFF)); Set(outBuf, 77, (byte)((crc >> 24) & 0xFF));

                    fs.Write(outBuf, 0, 78); fs.Flush();
                }
            }
        }
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'DSToolsCore').Type) {
    Add-Type -TypeDefinition $CSharpSource -ErrorAction Stop
}

# ==============================================================================
# Core Device Discovery & Bootup Health Check
# ==============================================================================
function Get-DSDeviceInfo {
    $regDevices = Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Enum\HID" -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "00001124" -and ($_.Name -match "054C" -or $_.Name -match "0CE6" -or $_.Name -match "0DF2") }

    $fallback = $null
    foreach ($dev in $regDevices) {
        $leaf = $dev.PSChildName
        $parent = Split-Path (Split-Path $dev.Name) -Leaf
        $path = "\\?\HID#$parent#$leaf#{4d1e55b2-f16f-11cf-88cb-001111000030}"
        $isEdge = ($dev.Name -match "0DF2")
        $model = if ($isEdge) { "DualSense Edge (PID_0DF2)" } else { "DualSense (PID_0CE6)" }

        $handle = [DSToolsCore]::CreateFile($path, [uint32]::Parse('C0000000','HexNumber'), [uint32]3, [IntPtr]::Zero, [uint32]3, [uint32]0, [IntPtr]::Zero)
        if (-not $handle.IsInvalid) {
            if ($handle) { $handle.Dispose() }
            return [PSCustomObject]@{ Path = $path; Model = $model; IsEdge = $isEdge; State = "Connected" }
        }
        if ($handle) { $handle.Dispose() }
        if (-not $fallback) {
            $fallback = [PSCustomObject]@{ Path = $path; Model = $model; IsEdge = $isEdge; State = "Asleep" }
        }
    }
    return $fallback
}

function Get-DSPath {
    $info = Get-DSDeviceInfo
    if ($info) { return $info.Path }
    return $null
}

function Test-DSController {
    $info = Get-DSDeviceInfo
    if (-not $info) {
        return [PSCustomObject]@{
            State   = "NotPaired"
            Model   = "None"
            Message = "No Bluetooth DualSense paired (VID_054C / PID_0CE6 or PID_0DF2)."
        }
    }
    if ($info.State -eq "Asleep") {
        return [PSCustomObject]@{
            State   = "Asleep"
            Model   = $info.Model
            Message = "$($info.Model) paired, but asleep/offline - tap the PS button to wake."
        }
    }
    return [PSCustomObject]@{
        State   = "Connected"
        Model   = $info.Model
        Message = "$($info.Model) connected & ready over Bluetooth (0x31 HID)."
    }
}
# ==============================================================================
# Reset, Lighting, Haptics & Adaptive Triggers
# ==============================================================================
function Reset-DS {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x0F, 0) # Rumble1 | Rumble2 | R2 | L2
    $pkt.SetValue([byte]0x15, 1) # Mic LED | Lightbar | Player LEDs
    $pkt.SetValue([byte]0x20, 42) # Clear player LEDs
    [DSToolsCore]::SendRawPacket($p, $pkt, $true) | Out-Null
    [DSToolsCore]::SetRgb($p, 0, 0, 255) | Out-Null
    Write-Host "DSReset -> Motors parked, rumble stopped, LEDs restored." -ForegroundColor Green
}

function Set-DSColor {
    param([Parameter(Mandatory)][string]$Hex)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $clean = $Hex.TrimStart('#')
    if ($clean.Length -ne 6) { Write-Warning "Provide a 6-digit hex code like #00FFFB"; return }
    $r = [Convert]::ToByte($clean.Substring(0,2), 16)
    $g = [Convert]::ToByte($clean.Substring(2,2), 16)
    $b = [Convert]::ToByte($clean.Substring(4,2), 16)
    [DSToolsCore]::SetRgb($p, $r, $g, $b) | Out-Null
    Write-Host "DSColor -> #$clean (RGB: $r, $g, $b)" -ForegroundColor Cyan
}

function Set-DSRgb {
    param([byte]$R, [byte]$G, [byte]$B)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::SetRgb($p, $R, $G, $B) | Out-Null
    Write-Host "DSRgb -> RGB($R, $G, $B)" -ForegroundColor Cyan
}

function Set-DSRumble {
    param([byte]$Heavy = 128, [byte]$Light = 128, [int]$DurationMs = 500)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x03, 0)
    $pkt.SetValue([byte]$Heavy, 2)
    $pkt.SetValue([byte]$Light, 3)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    if ($DurationMs -gt 0) {
        Start-Sleep -Milliseconds $DurationMs
        $pkt.SetValue([byte]0, 2)
        $pkt.SetValue([byte]0, 3)
        [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    }
}

function Set-DSPlayerLeds {
    param([ValidateRange(0,5)][int]$Count = 1, [switch]$Instant)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $masks = @{ 0 = 0x00; 1 = 0x04; 2 = 0x0A; 3 = 0x15; 4 = 0x1B; 5 = 0x1F }
    $val = $masks[$Count]
    if ($Instant) { $val = $val -bor 0x20 }
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x10, 1)
    $pkt.SetValue([byte]$val, 42)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
}

function Set-DSMicLed {
    param([ValidateSet("Off","On","Pulse")][string]$State = "Off")
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $map = @{ "Off" = 0; "On" = 1; "Pulse" = 2 }
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x01, 1)
    $pkt.SetValue([byte]$map[$State], 8)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
}

function Set-DSTrigger {
    param(
        [ValidateSet("L2","R2")][string]$Side = "R2",
        [ValidateSet("Off","Continuous","Section","MachineGun")][string]$Mode = "Off",
        [byte]$StartPos = 40, [byte]$EndPos = 220, [byte]$Force = 4, [byte]$Frequency = 15
    )
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    switch ($Mode) {
        "Off"        { [DSToolsCore]::SetTrigger($p, $Side, 0x00, 0, 0, 0, 0, 0, 0) | Out-Null }
        "Continuous" { [DSToolsCore]::SetTrigger($p, $Side, 0x01, $StartPos, $Force, 0, 0, 0, 0) | Out-Null }
        "Section"    { [DSToolsCore]::SetTrigger($p, $Side, 0x02, $StartPos, $EndPos, $Force, 0, 0, 0) | Out-Null }
        "MachineGun" { [DSToolsCore]::SetTrigger($p, $Side, 0x06, $StartPos, $Force, $Frequency, 0, 0, 0) | Out-Null }
    }
    Write-Host "DSTrigger [$Side] -> $Mode (Start=$StartPos, End=$EndPos, Force=$Force, Freq=${Frequency}Hz)" -ForegroundColor Yellow
}
# ==============================================================================
# Telemetry & Interactive Modes (All support Q / Esc / Ctrl+C / Circle exit)
# ==============================================================================
function Get-DSBattery {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $buf = [DSToolsCore]::ReadSinglePacket($p)
    if (-not $buf) { Write-Warning "Failed to read HID report."; return }
    $raw = [byte]$buf.GetValue(54)
    $level = ($raw -band 0x0F)
    $pct = [Math]::Min(100, ($level * 10) + 5)
    $stateCode = ($raw -shr 4) -band 0x0F
    $state = switch ($stateCode) {
        0 { "Discharging" } 1 { "Charging" } 2 { "Full" }
        10 { "Voltage/Temp Error" } 11 { "Charging Error" } default { "Unknown ($stateCode)" }
    }
    [PSCustomObject]@{ Battery = "$pct%"; Status = $state; RawHex = ("0x{0:X2}" -f $raw) }
}

function Watch-DSMotion {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    Write-Host "Streaming 6-Axis IMU (Press Q, Esc, or Ctrl+C to stop)..." -ForegroundColor Cyan
    try {
        while (-not [DSToolsCore]::HasQuitKey()) {
            $b = [DSToolsCore]::ReadSinglePacket($p)
            if (-not $b) { continue }
            if (([byte]$b.GetValue(9) -band 0x40) -ne 0) { break }
            $gx = [BitConverter]::ToInt16($b, 17); $gy = [BitConverter]::ToInt16($b, 19); $gz = [BitConverter]::ToInt16($b, 21)
            $ax = [BitConverter]::ToInt16($b, 23); $ay = [BitConverter]::ToInt16($b, 25); $az = [BitConverter]::ToInt16($b, 27)
            Write-Host ("`rGyro: X={0,6} Y={1,6} Z={2,6} | Accel: X={3,6} Y={4,6} Z={5,6}   " -f $gx,$gy,$gz,$ax,$ay,$az) -NoNewline
            Start-Sleep -Milliseconds 30
        }
    } finally { Write-Host "" }
}

function Start-DSTrackpad {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    Write-Host "DSTrackpad active! Touchpad = Mouse, R1 = Left-Click. Press Q, Esc, Ctrl+C, or Circle to exit." -ForegroundColor Green
    [DSToolsCore]::RunTrackpad($p)
    Write-Host "DSTrackpad exited." -ForegroundColor Green
}

function Start-DSMinigun {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    Write-Host "DSMinigun Armed! Hold R2 to spin up barrels. Press Q, Esc, Ctrl+C, or Circle to exit." -ForegroundColor Yellow
    try {
        [DSToolsCore]::RunMinigun($p)
    } finally {
        Reset-DS
        Write-Host "DSMinigun disarmed -> Motors parked." -ForegroundColor Green
    }
}

function Start-DSTouchPaint {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    Write-Host "DSTouchPaint active! Slide finger on touchpad to mix colors. Press Q, Esc, Ctrl+C, or Circle to exit." -ForegroundColor Cyan
    try {
        [DSToolsCore]::RunTouchPaint($p)
    } finally {
        Reset-DS
        Write-Host "DSTouchPaint exited." -ForegroundColor Green
    }
}

function Start-DSPolice {
    param([Alias("ms")][int]$IntervalMs = 750)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::SetRgb($p, 255, 0, 0) | Out-Null
    Write-Host "DSPolice (${IntervalMs}ms) active - Press Q, Esc, or Ctrl+C to stop..." -ForegroundColor Red
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x04, 1)
    $blue = $false
    try {
        while (-not [DSToolsCore]::HasQuitKey()) {
            $pkt.SetValue([byte]($(if ($blue) { 0 } else { 255 })), 44)
            $pkt.SetValue([byte]0, 45)
            $pkt.SetValue([byte]($(if ($blue) { 255 } else { 0 })), 46)
            [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
            $blue = -not $blue
            if ($IntervalMs -gt 0) { Start-Sleep -Milliseconds $IntervalMs }
        }
    } finally {
        Reset-DS
    }
}

function Start-DSRave {
    param(
        [Alias("ms")][int]$IntervalMs = 25,
        [ValidateSet("Rainbow", "Strobe")][string]$Mode = "Rainbow"
    )
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::SetRgb($p, 255, 0, 0) | Out-Null
    Write-Host "DSRave ($Mode | ${IntervalMs}ms | Zero-Blink) - Press Q, Esc, or Ctrl+C to stop..." -ForegroundColor Magenta
    $hue = 0; $i = 0
    $strobeColors = @(@(255,0,0), @(0,255,0), @(0,0,255), @(255,0,255), @(0,255,255), @(255,255,0))
    $pkt = [byte[]][Array]::CreateInstance([byte], 72)
    $pkt.SetValue([byte]0x04, 1)
    try {
        while (-not [DSToolsCore]::HasQuitKey()) {
            if ($Mode -eq "Strobe") {
                $c = $strobeColors[$i % $strobeColors.Count]; $i++
                $r = $c.GetValue(0); $g = $c.GetValue(1); $b = $c.GetValue(2)
            } else {
                $h = ($hue % 360) / 60.0
                $x = [int](255 * (1 - [math]::Abs(($h % 2) - 1)))
                $r, $g, $b = switch ([math]::Floor($h)) {
                    0 { 255, $x, 0 } 1 { $x, 255, 0 } 2 { 0, 255, $x }
                    3 { 0, $x, 255 } 4 { $x, 0, 255 } default { 255, 0, $x }
                }
                $hue += 6
            }
            $pkt.SetValue([byte]$r, 44)
            $pkt.SetValue([byte]$g, 45)
            $pkt.SetValue([byte]$b, 46)
            [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
            if ($IntervalMs -gt 0) { Start-Sleep -Milliseconds $IntervalMs }
        }
    } finally {
        Reset-DS
        Write-Host "Rave ended -> DualSense reset." -ForegroundColor Green
    }
}
# ==============================================================================
# Help & Bootup Banner
# ==============================================================================
$script:DSToolsVersion = "1.3"

function Get-DSVersion {
    $ctrl = Test-DSController
    [PSCustomObject]@{
        Version    = $script:DSToolsVersion
        PowerShell = "$($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"
        Controller = $ctrl.Model
        Status     = $ctrl.State
    }
}

$script:DSToolsVersion = "1.3"

function Get-DSVersion {
    $ctrl = Test-DSController
    [PSCustomObject]@{
        Version    = $script:DSToolsVersion
        PowerShell = "$($PSVersionTable.PSEdition) $($PSVersionTable.PSVersion)"
        Controller = $ctrl.Model
        Status     = $ctrl.State
    }
}

function Get-DSTools {
    $status = Test-DSController
    Write-Host "`n=== DSTools v1.3 (Sysinternals-Style DualSense Suite) ===" -ForegroundColor Magenta
    switch ($status.State) {
        "Connected" {
            $bat = Get-DSBattery
            $batInfo = if ($bat) { " | Battery: $($bat.Battery) ($($bat.Status))" } else { "" }
            Write-Host "  [OK] $($status.Message)$batInfo" -ForegroundColor Green
        }
        "Asleep"    { Write-Host "  [!] $($status.Message)" -ForegroundColor Yellow }
        "NotPaired" { Write-Host "  [X] $($status.Message)" -ForegroundColor Red }
    }
    Write-Host ""
    Write-Host "  Test-DSController                 " -NoNewline -ForegroundColor Cyan; Write-Host "- Check BT connection, model & wake state"
    Write-Host "  Set-DSColor '#FF00AA'             " -NoNewline -ForegroundColor Cyan; Write-Host "- Set lightbar via Hex code"
    Write-Host "  Set-DSRgb 0 255 128               " -NoNewline -ForegroundColor Cyan; Write-Host "- Set lightbar via RGB values"
    Write-Host "  Start-DSRave [-ms 25] [-Mode ...] " -NoNewline -ForegroundColor Cyan; Write-Host "- Zero-blink Rainbow or Strobe (Q/Esc to stop)"
    Write-Host "  Start-DSPolice [-ms 750]          " -NoNewline -ForegroundColor Cyan; Write-Host "- Flashing red/blue siren (Q/Esc to stop)"
    Write-Host "  Set-DSPlayerLeds 3 [-Instant]     " -NoNewline -ForegroundColor Cyan; Write-Host "- Toggle the 5 white bottom LEDs (0-5)"
    Write-Host "  Set-DSMicLed On|Off|Pulse         " -NoNewline -ForegroundColor Cyan; Write-Host "- Control the orange mute LED"
    Write-Host "  Set-DSRumble 200 100 500          " -NoNewline -ForegroundColor Cyan; Write-Host "- Dual-motor vibration (Heavy, Light, ms)"
    Write-Host "  Set-DSTrigger R2 MachineGun ...   " -NoNewline -ForegroundColor Cyan; Write-Host "- Custom L2/R2 adaptive resistance & recoil"
    Write-Host "  Start-DSMinigun                   " -NoNewline -ForegroundColor Cyan; Write-Host "- Interactive rotary cannon on R2 (Q/Esc/Circle)"
    Write-Host "  Start-DSTouchPaint                " -NoNewline -ForegroundColor Cyan; Write-Host "- Paint lightbar colors on touchpad (Q/Esc/Circle)"
    Write-Host "  Get-DSBattery                     " -NoNewline -ForegroundColor Cyan; Write-Host "- Read battery % and charging status"
    Write-Host "  Watch-DSMotion                    " -NoNewline -ForegroundColor Cyan; Write-Host "- Live 6-Axis Gyro & Accelerometer (Q/Esc)"
    Write-Host "  Start-DSTrackpad                  " -NoNewline -ForegroundColor Cyan; Write-Host "- Turn touchpad into a PC mouse (Q/Esc/Circle)"
    Write-Host "  Get-DSVersion                     " -NoNewline -ForegroundColor Cyan; Write-Host "- Show loaded DSTools & PowerShell version"
    Write-Host "  Reset-DS                          " -NoNewline -ForegroundColor Cyan; Write-Host "- Park motors, stop rumble & restore LEDs`n"
}

Get-DSTools
