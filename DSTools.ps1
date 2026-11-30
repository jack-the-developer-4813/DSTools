<#
.SYNOPSIS
    DSTools - Sony DualSense Bluetooth HID Toolkit for PowerShell
    (Inspired by Sysinternals PsTools — zero drivers, pure BT packets)
#>

if (-not ("DSToolsCore" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Threading;
using System.Diagnostics;
using System.Runtime.InteropServices;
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
    public static extern void mouse_event(uint dwFlags, uint dx, uint dy, uint dwData, int dwExtraInfo);

    public static uint Crc32(byte[] data, int len) {
        uint crc = 0xFFFFFFFF;
        for (int i = 0; i < len; i++) {
            crc ^= (uint)(byte)data.GetValue(i);
            for (int j = 0; j < 8; j++)
                crc = ((crc & 1) != 0) ? (crc >> 1) ^ 0xEDB88320 : (crc >> 1);
        }
        return ~crc;
    }

    public static void WriteBtReport(FileStream fs, byte[] pkt, byte[] crcBuf) {
        pkt.SetValue((byte)0x31, 0);
        pkt.SetValue((byte)0x02, 1);
        crcBuf.SetValue((byte)0xA2, 0);
        Array.Copy(pkt, 0, crcBuf, 1, 74);
        uint crc = Crc32(crcBuf, 75);
        BitConverter.GetBytes(crc).CopyTo(pkt, 74);
        fs.Write(pkt, 0, 78);
        fs.Flush();
    }

    public static bool SendRawPacket(string path, byte[] pkt, bool wakeFirst) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return false;
            if (wakeFirst) {
                byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
                feat.SetValue((byte)0x05, 0);
                HidD_GetFeature(handle, feat, 64);
            }
            byte[] crcBuf = (byte[])Array.CreateInstance(typeof(byte), 75);
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                WriteBtReport(fs, pkt, crcBuf);
            }
            return true;
        }
    }

    public static bool SetRgb(string path, byte r, byte g, byte b) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return false;
            byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
            feat.SetValue((byte)0x05, 0);
            HidD_GetFeature(handle, feat, 64);

            byte[] crcBuf = (byte[])Array.CreateInstance(typeof(byte), 75);
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] rel = (byte[])Array.CreateInstance(typeof(byte), 78);
                rel.SetValue((byte)0x08, 3);
                rel.SetValue((byte)0x02, 41);
                rel.SetValue((byte)0x02, 43);
                WriteBtReport(fs, rel, crcBuf);
                Thread.Sleep(50);

                byte[] col = (byte[])Array.CreateInstance(typeof(byte), 78);
                col.SetValue((byte)0x04, 3);
                col.SetValue(r, 46);
                col.SetValue(g, 47);
                col.SetValue(b, 48);
                WriteBtReport(fs, col, crcBuf);
            }
            return true;
        }
    }

    public static byte[] ReadSinglePacket(string path) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) return null;
            byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
            feat.SetValue((byte)0x05, 0);
            HidD_GetFeature(handle, feat, 64);
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] buf = (byte[])Array.CreateInstance(typeof(byte), 78);
                int read = fs.Read(buf, 0, 78);
                return (read >= 55) ? buf : null;
            }
        }
    }
    private static void HsvToRgb(double h, double s, double v, out byte r, out byte g, out byte b) {
        double c = v * s;
        double x = c * (1.0 - Math.Abs(((h / 60.0) % 2.0) - 1.0));
        double m = v - c;
        double r1 = 0, g1 = 0, b1 = 0;
        if (h < 60)       { r1 = c; g1 = x; b1 = 0; }
        else if (h < 120) { r1 = x; g1 = c; b1 = 0; }
        else if (h < 180) { r1 = 0; g1 = c; b1 = x; }
        else if (h < 240) { r1 = 0; g1 = x; b1 = c; }
        else if (h < 300) { r1 = x; g1 = 0; b1 = c; }
        else              { r1 = c; g1 = 0; b1 = x; }
        r = (byte)Math.Round((r1 + m) * 255.0);
        g = (byte)Math.Round((g1 + m) * 255.0);
        b = (byte)Math.Round((b1 + m) * 255.0);
    }

    public static void RunLedWave(string path, int speedMs) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] outPkt = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] crcBuf = (byte[])Array.CreateInstance(typeof(byte), 75);
                byte[] frames = new byte[] { 0x21, 0x22, 0x24, 0x22 };

                int idx = 0;
                Stopwatch sw = Stopwatch.StartNew();
                double nextTick = 0.0;
                double intervalSec = Math.Max(20, speedMs) / 1000.0;

                Console.WriteLine("DSLedWave LIVE (" + speedMs + " ms) — [Circle (O)] or [Q] to exit.");
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) >= 10) {
                        if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;
                    }

                    double now = sw.Elapsed.TotalSeconds;
                    if (now >= nextTick) {
                        Array.Clear(outPkt, 0, 78);
                        outPkt.SetValue((byte)0x10, 3);
                        outPkt.SetValue((byte)frames.GetValue(idx), 45);
                        WriteBtReport(fs, outPkt, crcBuf);
                        idx = (idx + 1) % frames.Length;
                        nextTick = now + intervalSec;
                    }
                }
                Array.Clear(outPkt, 0, 78);
                outPkt.SetValue((byte)0x10, 3);
                outPkt.SetValue((byte)0x20, 45);
                WriteBtReport(fs, outPkt, crcBuf);
                Console.WriteLine("DSLedWave stopped.");
            }
        }
    }

    public static void RunMinigun(string path, byte minHz, byte maxHz, byte strength, byte startPos, double rampUpSec, double rampDownSec, byte maxRumble) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
            feat.SetValue((byte)0x05, 0);
            HidD_GetFeature(handle, feat, 64);

            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] outPkt = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] crcBuf = (byte[])Array.CreateInstance(typeof(byte), 75);

                outPkt.SetValue((byte)0x08, 3);
                outPkt.SetValue((byte)0x02, 41);
                outPkt.SetValue((byte)0x02, 43);
                WriteBtReport(fs, outPkt, crcBuf);
                Thread.Sleep(50);

                double range = Math.Max(1.0, (double)(maxHz - minHz));
                double upRate = range / Math.Max(0.1, rampUpSec);
                double downRate = range / Math.Max(0.1, rampDownSec);
                double currentHz = minHz;
                byte lastSentHz = 255;
                Stopwatch sw = Stopwatch.StartNew();
                double lastTime = sw.Elapsed.TotalSeconds;
                double lastSendTime = 0.0;

                Console.WriteLine("DSMinigun + Haptics + Heat Gauge LIVE (" + rampUpSec + "s up / " + rampDownSec + "s down) — [Circle (O)] or [Q] to exit.");
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) < 10) continue;
                    if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;

                    double now = sw.Elapsed.TotalSeconds;
                    double dt = now - lastTime;
                    lastTime = now;
                    byte r2 = (byte)inBuf.GetValue(7);

                    currentHz = (r2 > 25)
                        ? Math.Min((double)maxHz, currentHz + (upRate * dt))
                        : Math.Max((double)minHz, currentHz - (downRate * dt));

                    byte targetHz = (r2 > 25 || currentHz > (minHz + 0.5)) ? (byte)Math.Round(currentHz) : (byte)0;
                    bool keepAlive = (targetHz > 0) && ((now - lastSendTime) >= 0.25);
                    if (targetHz != lastSentHz || keepAlive) {
                        Array.Clear(outPkt, 0, 78);
                        outPkt.SetValue((byte)0x07, 2); // 0x01 (Rumble1) | 0x02 (Rumble2) | 0x04 (R2 Trigger)
                        outPkt.SetValue((byte)0x15, 3); // 0x01 (Mic LED) | 0x04 (Lightbar) | 0x10 (Player LEDs)
                        byte red = 0;
                        byte rumble = 0;
                        byte ledMask = 0x20;
                        byte micLed = 0;
                        int pct = 0;

                        if (targetHz > 0) {
                            double ratio = Math.Clamp((currentHz - minHz) / range, 0.0, 1.0);
                            pct = (int)Math.Round(ratio * 100.0);
                            rumble = (byte)Math.Round(ratio * maxRumble);
                            red = (byte)Math.Round(ratio * 255.0);

                            if (ratio >= 0.99)      micLed = 1; // 100% OVERHEAT -> Orange Mic LED ON

                            if (ratio >= 0.75)      ledMask = 0x23;
                            else if (ratio >= 0.50) ledMask = 0x25;
                            else if (ratio >= 0.25) ledMask = 0x22;
                            else if (ratio >= 0.01) ledMask = 0x24;

                            outPkt.SetValue(rumble, 4);
                            outPkt.SetValue(rumble, 5);
                            outPkt.SetValue((byte)0x06, 12);
                            outPkt.SetValue(targetHz, 13);
                            outPkt.SetValue(strength, 14);
                            outPkt.SetValue(startPos, 15);
                            outPkt.SetValue(red, 46);
                        }
                        outPkt.SetValue(micLed, 10);           // Mic Mute LED (100% overheat warning)
                        outPkt.SetValue(ledMask, 45);          // Player LED heat gauge
                        WriteBtReport(fs, outPkt, crcBuf);
                        lastSentHz = targetHz;
                        lastSendTime = now;
                        Console.Write("\rR2: " + r2.ToString().PadLeft(3) + " | " + targetHz.ToString().PadLeft(3) + " Hz | Heat: " + pct.ToString().PadLeft(3) + "% (#" + red.ToString("X2") + "0000)   ");
                    }
                }
                Array.Clear(outPkt, 0, 78);
                outPkt.SetValue((byte)0x07, 2);
                outPkt.SetValue((byte)0x15, 3);
                outPkt.SetValue((byte)0x00, 10);
                outPkt.SetValue((byte)0x20, 45);
                WriteBtReport(fs, outPkt, crcBuf);
                Console.WriteLine("\nDSMinigun stopped.");
            }
        }
    }

    public static void RunTouchPaint(string path) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
            feat.SetValue((byte)0x05, 0);
            HidD_GetFeature(handle, feat, 64);

            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] outPkt = (byte[])Array.CreateInstance(typeof(byte), 78);
                byte[] crcBuf = (byte[])Array.CreateInstance(typeof(byte), 75);

                outPkt.SetValue((byte)0x08, 3);
                outPkt.SetValue((byte)0x02, 41);
                outPkt.SetValue((byte)0x02, 43);
                WriteBtReport(fs, outPkt, crcBuf);
                Thread.Sleep(50);

                Console.WriteLine("DSTouchPaint LIVE — Drag finger on touchpad | [Circle (O)] or [Q] to exit.");
                byte lastR = 255, lastG = 255, lastB = 255;
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) < 40) continue;
                    if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;

                    if (((byte)inBuf.GetValue(34) & 0x80) == 0) {
                        byte b35 = (byte)inBuf.GetValue(35);
                        byte b36 = (byte)inBuf.GetValue(36);
                        byte b37 = (byte)inBuf.GetValue(37);
                        int x = b35 | ((b36 & 0x0F) << 8);
                        int y = ((b36 >> 4) & 0x0F) | (b37 << 4);
                        byte r, g, b;
                        HsvToRgb(Math.Clamp((x / 1919.0) * 360.0, 0.0, 359.9), 1.0, Math.Clamp(1.0 - (y / 1079.0) * 0.90, 0.10, 1.0), out r, out g, out b);
                        if (r != lastR || g != lastG || b != lastB) {
                            Array.Clear(outPkt, 0, 78);
                            outPkt.SetValue((byte)0x04, 3);
                            outPkt.SetValue(r, 46); outPkt.SetValue(g, 47); outPkt.SetValue(b, 48);
                            WriteBtReport(fs, outPkt, crcBuf);
                            lastR = r; lastG = g; lastB = b;
                            Console.Write("\rTouch X:" + x.ToString().PadLeft(4) + " Y:" + y.ToString().PadLeft(4) + " -> #" + r.ToString("X2") + g.ToString("X2") + b.ToString("X2") + "   ");
                        }
                    }
                }
                Console.WriteLine("\nDSTouchPaint closed.");
            }
        }
    }

    public static void RunTrackpad(string path) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                bool lastR1 = false, lastL1 = false;
                Console.WriteLine("DSTrackpad LIVE (1:1 1920x1080) — R1=LClick | L1=RClick | [Circle (O)] or [Q] to exit.");
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) < 40) continue;
                    if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;

                    if (((byte)inBuf.GetValue(34) & 0x80) == 0) {
                        byte b35 = (byte)inBuf.GetValue(35);
                        byte b36 = (byte)inBuf.GetValue(36);
                        byte b37 = (byte)inBuf.GetValue(37);
                        SetCursorPos(b35 | ((b36 & 0x0F) << 8), ((b36 >> 4) & 0x0F) | (b37 << 4));
                    }
                    byte sh = (byte)inBuf.GetValue(10);
                    bool r1 = (sh & 0x02) != 0, l1 = (sh & 0x01) != 0;
                    if (r1 && !lastR1) mouse_event(0x0002, 0, 0, 0, 0);
                    if (!r1 && lastR1) mouse_event(0x0004, 0, 0, 0, 0);
                    if (l1 && !lastL1) mouse_event(0x0008, 0, 0, 0, 0);
                    if (!l1 && lastL1) mouse_event(0x0010, 0, 0, 0, 0);
                    lastR1 = r1; lastL1 = l1;
                }
                Console.WriteLine("DSTrackpad closed.");
            }
        }
    }
    public static void RunStickMonitor(string path) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                Console.WriteLine("DSSticks LIVE (Center = 128) — [Circle (O)] or [Q] to exit.");
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) < 10) continue;
                    if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;

                    byte lx = (byte)inBuf.GetValue(2), ly = (byte)inBuf.GetValue(3);
                    byte rx = (byte)inBuf.GetValue(4), ry = (byte)inBuf.GetValue(5);
                    Console.Write(string.Format("\rL-Stick: ({0,3},{1,3}) [{2:+0.00;-0.00; 0.00},{3:+0.00;-0.00; 0.00}] | R-Stick: ({4,3},{5,3}) [{6:+0.00;-0.00; 0.00},{7:+0.00;-0.00; 0.00}]   ",
                        lx, ly, (lx-128)/127.0, (ly-128)/127.0, rx, ry, (rx-128)/127.0, (ry-128)/127.0));
                }
                Console.WriteLine("\nDSSticks closed.");
            }
        }
    }
    public static void WatchMotion(string path) {
        using (var handle = CreateFile(path, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero)) {
            if (handle.IsInvalid) { Console.WriteLine("DualSense asleep — tap PS button!"); return; }
            byte[] feat = (byte[])Array.CreateInstance(typeof(byte), 64);
            feat.SetValue((byte)0x05, 0);
            HidD_GetFeature(handle, feat, 64);

            using (var fs = new FileStream(handle, FileAccess.ReadWrite, 78, false)) {
                byte[] inBuf = (byte[])Array.CreateInstance(typeof(byte), 78);
                Console.WriteLine("DSMotion LIVE (6-Axis Gyro & Accel) — [Circle (O)] or [Q] to exit.");
                while (true) {
                    if (Console.KeyAvailable) {
                        var k = Console.ReadKey(true).Key;
                        if (k == ConsoleKey.Q || k == ConsoleKey.Escape) break;
                    }
                    if (fs.Read(inBuf, 0, 78) < 30) continue;
                    if (((byte)inBuf.GetValue(9) & 0x40) != 0) break;

                    short gx = BitConverter.ToInt16(inBuf, 17);
                    short gy = BitConverter.ToInt16(inBuf, 19);
                    short gz = BitConverter.ToInt16(inBuf, 21);

                    short ax = BitConverter.ToInt16(inBuf, 23);
                    short ay = BitConverter.ToInt16(inBuf, 25);
                    short az = BitConverter.ToInt16(inBuf, 27);

                    double gForceX = ax / 8192.0;
                    double gForceY = ay / 8192.0;
                    double gForceZ = az / 8192.0;

                    Console.Write(
                        "\rGyro [X:" + gx.ToString().PadLeft(6) + " Y:" + gy.ToString().PadLeft(6) + " Z:" + gz.ToString().PadLeft(6) +
                        "] | Accel (g) [X:" + gForceX.ToString("+0.00;-0.00; 0.00") +
                        " Y:" + gForceY.ToString("+0.00;-0.00; 0.00") +
                        " Z:" + gForceZ.ToString("+0.00;-0.00; 0.00") + "]   "
                    );
                }
                Console.WriteLine("\nDSMotion stopped.");
            }
        }
    }
}
"@
}

function Get-DSPath {
    $key = Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Enum\HID" -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -like "*00001124*054C*0CE6*" } |
        Get-ChildItem | Select-Object -First 1
    if (-not $key) { return $null }
    return "\\?\" + ($key.Name -replace '^HKEY_LOCAL_MACHINE\\SYSTEM\\CurrentControlSet\\Enum\\', '' -replace '\\', '#') + "#{4d1e55b2-f16f-11cf-88cb-001111000030}"
}

function Set-DSColor {
    param([string]$Hex = "#FF0055")
    $Hex = $Hex.TrimStart('#')
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::SetRgb($p, [Convert]::ToByte($Hex.Substring(0,2),16), [Convert]::ToByte($Hex.Substring(2,2),16), [Convert]::ToByte($Hex.Substring(4,2),16)) | Out-Null
    Write-Host "DSColor -> #$Hex" -ForegroundColor Green
}

function Set-DSMicLed {
    param([ValidateSet("Off","On","Pulse")][string]$Mode = "On")
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt.SetValue([byte]0x01, 3)
    $pkt.SetValue([byte](@{"Off"=0;"On"=1;"Pulse"=2}[$Mode]), 10)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    Write-Host "DSMicLed -> $Mode" -ForegroundColor DarkYellow
}

function Set-DSPlayerLeds {
    param([byte]$Mask = 0x1F)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt.SetValue([byte]0x10, 3)
    $pkt.SetValue([byte]($Mask -bor 0x20), 45)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    Write-Host "DSPlayerLeds -> 0x$($Mask.ToString('X2'))" -ForegroundColor White
}
function Set-DSTriggers {
    param(
        [ValidateSet("Off","Rigid","Weapon","MachineGun")][string]$Preset = "Weapon",
        [ValidateSet("Both","L2","R2")][string]$Trigger = "Both"
    )
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [byte[]]$cfg = switch ($Preset) {
        "Off"        { 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 }
        "Rigid"      { 0x01,0x10,0xFF,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 }
        "Weapon"     { 0x02,0x20,0x70,0x08,0x00,0x00,0x00,0x00,0x00,0x00,0x00 }
        "MachineGun" { 0x06,0x1C,0xFF,0x18,0x00,0x00,0x00,0x00,0x00,0x00,0x00 }
    }
    [byte]$flag = @{"R2"=0x04;"L2"=0x08;"Both"=0x0C}[$Trigger]
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt.SetValue($flag, 2)
    if ($flag -band 0x04) { [Array]::Copy($cfg, 0, $pkt, 12, 11) }
    if ($flag -band 0x08) { [Array]::Copy($cfg, 0, $pkt, 23, 11) }
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    Write-Host "DSTriggers ($Trigger) -> $Preset" -ForegroundColor Cyan
}

function Start-DSLedWave {
    param([int]$SpeedMs = 250)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::RunLedWave($p, $SpeedMs)
}

function Set-DSVibrationTrigger {
    param([byte]$Hz = 15, [byte]$Strength = 3, [byte]$StartPos = 127, [ValidateSet("R2","L2","Both")][string]$Trigger = "R2")
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [byte[]]$cfg = 0x06, $Hz, $Strength, $StartPos, 0x00,0x00,0x00,0x00,0x00,0x00,0x00
    [byte]$flag = @{"R2"=0x04;"L2"=0x08;"Both"=0x0C}[$Trigger]
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt.SetValue($flag, 2)
    if ($flag -band 0x04) { [Array]::Copy($cfg, 0, $pkt, 12, 11) }
    if ($flag -band 0x08) { [Array]::Copy($cfg, 0, $pkt, 23, 11) }
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    Write-Host "DSVibration ($Trigger) -> $Hz Hz | Strength: $Strength | Start: $StartPos" -ForegroundColor Cyan
}

function Set-DSAds {
    param([byte]$Tension = 45, [byte]$StartPos = 16)
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [byte[]]$cfg = 0x01, $StartPos, $Tension, 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt.SetValue([byte]0x08, 2)
    [Array]::Copy($cfg, 0, $pkt, 23, 11)
    [DSToolsCore]::SendRawPacket($p, $pkt, $false) | Out-Null
    Write-Host "DSAds (L2) -> Tension: $Tension" -ForegroundColor Cyan
}

function Get-DSBattery {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $pkt = [DSToolsCore]::ReadSinglePacket($p)
    if (-not $pkt) { Write-Warning "DualSense asleep — tap PS button."; return }
    $raw = [byte]$pkt.GetValue(54)
    $lvl = $raw -band 0x0F
    $st = ($raw -shr 4) -band 0x0F
    $pct = if ($st -eq 2) { 100 } elseif ($lvl -eq 0) { 5 } else { [Math]::Min(100, ($lvl * 10) + 5) }
    $status = switch ($st) { 0 {"Discharging"} 1 {"Charging"} 2 {"Fully Charged"} default {"Code 0x$($st.ToString('X'))"} }
    [PSCustomObject]@{ Battery = "$pct%"; Status = $status; RawLevel = "$lvl/10"; Hex = "0x$($raw.ToString('X2'))" }
}

function Start-DSMinigun {
    param(
        [byte]$MinHz = 4,
        [byte]$MaxHz = 63,
        [byte]$Strength = 4,
        [byte]$StartPos = 16,
        [double]$RampUpSec = 3.5,
        [double]$RampDownSec = 2.5,
        [byte]$MaxRumble = 180
    )
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::RunMinigun($p, $MinHz, $MaxHz, $Strength, $StartPos, $RampUpSec, $RampDownSec, $MaxRumble)
}


function Start-DSTouchPaint {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::RunTouchPaint($p)
}

function Start-DSTrackpad {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::RunTrackpad($p)
}

function Watch-DSSticks {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::RunStickMonitor($p)
}

function Watch-DSMotion {
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    [DSToolsCore]::WatchMotion($p)
}

function Get-DSTools {
    Write-Host "`n=== DSTools v1.2 (Sysinternals-Style DualSense Suite) ===" -ForegroundColor Magenta
    Write-Host "  Set-DSColor '#FF0055'             -> Set RGB lightbar hex color"
    Write-Host "  Set-DSMicLed 'On'|'Pulse'|'Off'   -> Set orange mute mic LED"
    Write-Host "  Set-DSPlayerLeds 0x1F             -> Set white player indicator dots"
    Write-Host "  Set-DSTriggers 'Weapon' 'Both'    -> Presets: Off, Rigid, Weapon, MachineGun"
    Write-Host "  Set-DSVibrationTrigger -Hz 15     -> Custom Hz/Strength/StartPos recoil"
    Write-Host "  Set-DSAds -Tension 45             -> Smooth L2 aiming tension"
    Write-Host "  Get-DSBattery                     -> Check live battery % & charge status"
    Write-Host "  Start-DSMinigun                   -> Dynamic R2 spin-up/spin-down loop"
    Write-Host "  Start-DSTouchPaint                -> Touchpad 1920x1080 HSV color mixer"
    Write-Host "  Start-DSTrackpad                  -> 1:1 1080p wireless Windows trackpad"
    Write-Host "  Watch-DSSticks                    -> Live stick drift & endpoint monitor"
    Write-Host "  Watch-DSMotion                    -> Live 6-axis gyro & accelerometer telemetry`n"
    Write-Host "  ---------------------------------NEW--------------------------------------" -ForegroundColor Cyan
    Write-Host "  Start-DSLedWave -SpeedMs 250      -> Inward/outward player LED wave loop"
    Write-Host "  Start-DSPolice -ms 750            -> GTA wanted-level red/blue siren flasher"
    Write-Host "  Start-DSRave -Mode Rainbow -ms 25 -> Zero-blink HSV rainbow & strobe mode"
    Write-Host "  Reset-DS                          -> Park triggers, rumble & LEDs cleanly`n"
}

Get-DSTools


function Start-DSRave {
    param(
        [Alias("ms")]
        [int]$IntervalMs = 20,
        [ValidateSet("Rainbow", "Strobe")]
        [string]$Mode = "Rainbow"
    )
    Write-Host "DSRave ($Mode | ${IntervalMs}ms) active - Press Ctrl+C to stop..." -ForegroundColor Magenta
    try {
        if ($Mode -eq "Strobe") {
            $colors = @("#FF0000", "#00FF00", "#0000FF", "#FF00FF", "#00FFFF", "#FFFF00")
            $i = 0
            while ($true) {
                Set-DSColor $colors[$i % $colors.Count]
                $i++
                if ($IntervalMs -gt 0) { Start-Sleep -Milliseconds $IntervalMs }
            }
        } else {
            $hue = 0
            while ($true) {
                $h = ($hue % 360) / 60.0
                $c = 255
                $x = [int](255 * (1 - [math]::Abs(($h % 2) - 1)))
                $r, $g, $b = switch ([math]::Floor($h)) {
                    0 { $c, $x, 0 }
                    1 { $x, $c, 0 }
                    2 { 0, $c, $x }
                    3 { 0, $x, $c }
                    4 { $x, 0, $c }
                    default { $c, 0, $x }
                }
                Set-DSColor ("#{0:X2}{1:X2}{2:X2}" -f $r, $g, $b)
                $hue += 12
                if ($IntervalMs -gt 0) { Start-Sleep -Milliseconds $IntervalMs }
            }
        }
    } finally {
        Reset-DS
        Write-Host "Rave ended -> DualSense reset." -ForegroundColor Green
    }
}

function Start-DSRave {
    param(
        [Alias("ms")]
        [int]$IntervalMs = 25,
        [ValidateSet("Rainbow", "Strobe")]
        [string]$Mode = "Rainbow"
    )
    $p = Get-DSPath; if (-not $p) { Write-Warning "BT DualSense not found."; return }
    $null = [DSToolsCore]::SetRgb($p, 255, 0, 0)
    Write-Host "DSRave ($Mode | ${IntervalMs}ms | Zero-Blink) - Press Ctrl+C to stop..." -ForegroundColor Magenta
    $hue = 0; $i = 0
    $strobeColors = @(@(255,0,0), @(0,255,0), @(0,0,255), @(255,0,255), @(0,255,255), @(255,255,0))
    $pkt = [byte[]][Array]::CreateInstance([byte], 78)
    $pkt = 0x04
    try {
        while ($true) {
            if ($Mode -eq "Strobe") { $r, $g, $b = $strobeColors[$i % $strobeColors.Count]; $i++ }
            else {
                $h = ($hue % 360) / 60.0
                $x = [int](255 * (1 - [math]::Abs(($h % 2) - 1)))
                $r, $g, $b = switch ([math]::Floor($h)) {
                    0 { 255, $x, 0 } 1 { $x, 255, 0 } 2 { 0, 255, $x }
                    3 { 0, $x, 255 } 4 { $x, 0, 255 } default { 255, 0, $x }
                }
                $hue += 6
            }
            $pkt = [byte]$r; $pkt = [byte]$g; $pkt = [byte]$b
            $null = [DSToolsCore]::SendRawPacket($p, $pkt, $false)
            if ($IntervalMs -gt 0) { Start-Sleep -Milliseconds $IntervalMs }
        }
    } finally {
        Reset-DS
        Write-Host "Rave ended -> DualSense reset." -ForegroundColor Green
    }
}
