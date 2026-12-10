using System;
using System.Runtime.InteropServices;

// GHOST-SETUP helper: read / set the primary display's resolution + refresh rate (Windows display mode).
public static class DisplayMode {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, int flags, IntPtr param);

    static DEVMODE New() { var d = new DEVMODE(); d.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE)); return d; }
    // "width|height|hz|bits"
    public static string Get() {
        var d = New(); if (!EnumDisplaySettings(null, -1, ref d)) return "";
        return d.dmPelsWidth + "|" + d.dmPelsHeight + "|" + d.dmDisplayFrequency + "|" + d.dmBitsPerPel;
    }
    // true if the monitor supports that mode
    public static bool Supports(int w, int h, int hz) {
        var d = New();
        for (int i = 0; EnumDisplaySettings(null, i, ref d); i++) if (d.dmPelsWidth == w && d.dmPelsHeight == h && d.dmDisplayFrequency == hz) return true;
        return false;
    }
    // Best mode the monitor offers: largest resolution (native), then highest refresh at it. "width|height|hz"
    public static string Best() {
        var d = New(); int bw = 0, bh = 0, bhz = 0;
        for (int i = 0; EnumDisplaySettings(null, i, ref d); i++) {
            if (d.dmBitsPerPel != 32) continue;
            long px = (long)d.dmPelsWidth * d.dmPelsHeight, bpx = (long)bw * bh;
            if (px > bpx || (px == bpx && d.dmDisplayFrequency > bhz)) { bw = d.dmPelsWidth; bh = d.dmPelsHeight; bhz = d.dmDisplayFrequency; }
        }
        return bw + "|" + bh + "|" + bhz;
    }
    // 0 = OK. Saves to the registry (CDS_UPDATEREGISTRY) so it sticks after reboot.
    public static int Set(int w, int h, int hz) {
        var d = New(); EnumDisplaySettings(null, -1, ref d);
        d.dmPelsWidth = w; d.dmPelsHeight = h; d.dmDisplayFrequency = hz;
        d.dmFields = 0x80000 | 0x100000 | 0x400000; // width | height | frequency
        return ChangeDisplaySettingsEx(null, ref d, IntPtr.Zero, 0x01, IntPtr.Zero);
    }
}
