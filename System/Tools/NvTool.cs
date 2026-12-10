using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

// GHOST-SETUP helper: talks to the NVIDIA driver (nvapi64.dll) directly.
//  - Digital vibrance per display (read / set)
//  - Global 3D settings in the driver profile database (read / set DWORD values)
public static class NvTool {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QI(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int D0();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DEnumDisp(int i, out IntPtr h);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDvcGet(IntPtr h, int outId, byte[] info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDvcSet(IntPtr h, int outId, int level);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDvcSetEx(IntPtr h, int outId, byte[] info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDispName(IntPtr h, StringBuilder name);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSess(out IntPtr s);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSessOnly(IntPtr s);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DProf(IntPtr s, out IntPtr p);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DEnumSet(IntPtr s, IntPtr p, uint start, ref uint count, IntPtr settings);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSetSet(IntPtr s, IntPtr p, IntPtr setting);

    static T F<T>(uint id) where T : class {
        IntPtr p = QI(id);
        if (p == IntPtr.Zero) throw new Exception("nvapi function 0x" + id.ToString("X8") + " not available");
        return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
    }
    static void Ok(int r, string what) { if (r != 0) throw new Exception(what + " failed (nvapi " + r + ")"); }

    static bool inited;
    static void Init() { if (!inited) { Ok(F<D0>(0x0150E828)(), "NvAPI_Initialize"); inited = true; } }

    // ---------- digital vibrance ----------
    static List<IntPtr> Displays() {
        Init(); var l = new List<IntPtr>(); var en = F<DEnumDisp>(0x9ABDD40D);
        for (int i = 0; i < 16; i++) { IntPtr h; if (en(i, out h) != 0) break; l.Add(h); }
        return l;
    }
    static string DisplayName(IntPtr h) {
        var sb = new StringBuilder(64);
        try { F<DDispName>(0x22A78B05)(h, sb); } catch { }
        return sb.ToString();
    }
    // NV_DISPLAY_DVC_INFO_EX v1: version, current, min, max, default (percent-style, same numbers as the Control Panel slider)
    static int[] DvcEx(IntPtr h) {
        byte[] b = new byte[20]; BitConverter.GetBytes(20 | (1 << 16)).CopyTo(b, 0);
        Ok(F<DDvcGet>(0x0E45002D)(h, 0, b), "GetDVCInfoEx");
        return new int[] { BitConverter.ToInt32(b, 4), BitConverter.ToInt32(b, 8), BitConverter.ToInt32(b, 12), BitConverter.ToInt32(b, 16) };
    }
    // Returns lines: index|name|current|min|max|default   (current/default are Control Panel percent values)
    public static string[] GetVibrance() {
        var res = new List<string>(); var ds = Displays();
        for (int i = 0; i < ds.Count; i++) {
            int[] v = DvcEx(ds[i]);
            res.Add(i + "|" + DisplayName(ds[i]) + "|" + v[0] + "|" + v[1] + "|" + v[2] + "|" + v[3]);
        }
        return res.ToArray();
    }
    public static void SetVibrance(int index, int percent) {
        var ds = Displays(); if (index >= ds.Count) throw new Exception("display " + index + " not found");
        int[] v = DvcEx(ds[index]);
        byte[] b = new byte[20]; BitConverter.GetBytes(20 | (1 << 16)).CopyTo(b, 0);
        BitConverter.GetBytes(percent).CopyTo(b, 4); BitConverter.GetBytes(v[1]).CopyTo(b, 8);
        BitConverter.GetBytes(v[2]).CopyTo(b, 12); BitConverter.GetBytes(v[3]).CopyTo(b, 16);
        Ok(F<DDvcSetEx>(0x4A82C2B1)(ds[index], 0, b), "SetDVCLevelEx");
    }

    // ---------- 3D settings (driver profile database) ----------
    const int SZ = 12320; // NVDRS_SETTING v1
    const int OFF_ID = 4100, OFF_TYPE = 4104, OFF_LOC = 4108, OFF_CURPRE = 4112, OFF_PRE = 4120, OFF_CUR = 8220;

    // Returns lines: id(hex)|name|type|location|isPredefined|value  for every setting in the global profile.
    // location 0 = set in this profile; isPredefined 0 = changed by the user.
    public static string[] GetGlobal3D() {
        Init(); IntPtr s; Ok(F<DSess>(0x0694D52E)(out s), "DRS_CreateSession");
        var res = new List<string>();
        try {
            Ok(F<DSessOnly>(0x375DBD6B)(s), "DRS_LoadSettings");
            IntPtr p; Ok(F<DProf>(0x617BFF9F)(s, out p), "DRS_GetCurrentGlobalProfile");
            var en = F<DEnumSet>(0xAE3039DA);
            uint start = 0;
            while (true) {
                uint count = 32; IntPtr buf = Marshal.AllocHGlobal(SZ * (int)count);
                try {
                    for (int i = 0; i < count; i++) { for (int k = 0; k < SZ; k += 4) Marshal.WriteInt32(buf, i * SZ + k, 0); Marshal.WriteInt32(buf, i * SZ, SZ | (1 << 16)); }
                    int r = en(s, p, start, ref count, buf);
                    if (r != 0 || count == 0) break;
                    for (int i = 0; i < count; i++) {
                        IntPtr e = new IntPtr(buf.ToInt64() + (long)i * SZ);
                        string name = Marshal.PtrToStringUni(new IntPtr(e.ToInt64() + 4));
                        uint id = (uint)Marshal.ReadInt32(e, OFF_ID);
                        int type = Marshal.ReadInt32(e, OFF_TYPE), loc = Marshal.ReadInt32(e, OFF_LOC), pre = Marshal.ReadInt32(e, OFF_CURPRE);
                        string val = type == 0 ? ((uint)Marshal.ReadInt32(e, OFF_CUR)).ToString() : (type == 3 ? Marshal.PtrToStringUni(new IntPtr(e.ToInt64() + OFF_CUR)) : "(binary)");
                        res.Add(id.ToString("X8") + "|" + name + "|" + type + "|" + loc + "|" + pre + "|" + val);
                    }
                    start += count;
                    if (count < 32) break;
                } finally { Marshal.FreeHGlobal(buf); }
            }
        } finally { F<DSessOnly>(0xDAD9CFF8)(s); }
        return res.ToArray();
    }
    // ---------- program profiles ----------
    const int PSZ = 4116; // NVDRS_PROFILE v1: version, name[2048 wchar], gpuSupport, isPredefined, numOfApps, numOfSettings
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DEnumProf(IntPtr s, uint idx, out IntPtr p);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DProfInfo(IntPtr s, IntPtr p, IntPtr info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DFindProf(IntPtr s, [MarshalAs(UnmanagedType.LPWStr)] string name, out IntPtr p);

    static string ProfName(IntPtr s, IntPtr p) {
        IntPtr b = Marshal.AllocHGlobal(PSZ);
        try { for (int k = 0; k < PSZ; k += 4) Marshal.WriteInt32(b, k, 0); Marshal.WriteInt32(b, 0, PSZ | (1 << 16));
              if (F<DProfInfo>(0x61CD6FD6)(s, p, b) != 0) return "?"; return Marshal.PtrToStringUni(new IntPtr(b.ToInt64() + 4)); }
        finally { Marshal.FreeHGlobal(b); }
    }
    // Every setting YOU changed (not a driver default) in EVERY profile, global included.
    // Lines: profile|id(hex)|name|type|value   (type 0 = number, 3 = text)
    public static string[] GetAllUserSettings() {
        Init(); IntPtr s; Ok(F<DSess>(0x0694D52E)(out s), "DRS_CreateSession");
        var res = new List<string>();
        try {
            Ok(F<DSessOnly>(0x375DBD6B)(s), "DRS_LoadSettings");
            var enp = F<DEnumProf>(0xBC371EE0); var ens = F<DEnumSet>(0xAE3039DA);
            IntPtr buf = Marshal.AllocHGlobal(SZ * 64);
            try {
                for (uint pi = 0; ; pi++) {
                    IntPtr p; if (enp(s, pi, out p) != 0) break;
                    string pname = null; uint start = 0;
                    while (true) {
                        uint count = 64;
                        for (int i = 0; i < count; i++) { Marshal.WriteInt32(buf, i * SZ, SZ | (1 << 16)); }
                        if (ens(s, p, start, ref count, buf) != 0 || count == 0) break;
                        for (int i = 0; i < count; i++) {
                            IntPtr e = new IntPtr(buf.ToInt64() + (long)i * SZ);
                            int type = Marshal.ReadInt32(e, OFF_TYPE), loc = Marshal.ReadInt32(e, OFF_LOC), pre = Marshal.ReadInt32(e, OFF_CURPRE);
                            if (loc != 0 || pre != 0) continue;
                            if (pname == null) pname = ProfName(s, p);
                            string val = type == 0 ? ((uint)Marshal.ReadInt32(e, OFF_CUR)).ToString() : (type == 3 ? Marshal.PtrToStringUni(new IntPtr(e.ToInt64() + OFF_CUR)) : "(binary)");
                            res.Add(pname + "|" + ((uint)Marshal.ReadInt32(e, OFF_ID)).ToString("X8") + "|" + Marshal.PtrToStringUni(new IntPtr(e.ToInt64() + 4)) + "|" + type + "|" + val);
                        }
                        start += count; if (count < 64) break;
                    }
                }
            } finally { Marshal.FreeHGlobal(buf); }
        } finally { F<DSessOnly>(0xDAD9CFF8)(s); }
        return res.ToArray();
    }
    // Sets DWORD settings on a named profile ("" = current global profile) and saves.
    public static void SetProfile3D(string profile, uint[] ids, uint[] values) {
        Init(); IntPtr s; Ok(F<DSess>(0x0694D52E)(out s), "DRS_CreateSession");
        try {
            Ok(F<DSessOnly>(0x375DBD6B)(s), "DRS_LoadSettings");
            IntPtr p;
            if (string.IsNullOrEmpty(profile)) Ok(F<DProf>(0x617BFF9F)(s, out p), "DRS_GetCurrentGlobalProfile");
            else Ok(F<DFindProf>(0x7E4A9A0B)(s, profile, out p), "DRS_FindProfileByName '" + profile + "'");
            var set = F<DSetSet>(0x577DD202);
            IntPtr buf = Marshal.AllocHGlobal(SZ);
            try {
                for (int n = 0; n < ids.Length; n++) {
                    for (int k = 0; k < SZ; k += 4) Marshal.WriteInt32(buf, k, 0);
                    Marshal.WriteInt32(buf, 0, SZ | (1 << 16)); Marshal.WriteInt32(buf, OFF_ID, (int)ids[n]);
                    Marshal.WriteInt32(buf, OFF_TYPE, 0); Marshal.WriteInt32(buf, OFF_CUR, (int)values[n]);
                    Ok(set(s, p, buf), "DRS_SetSetting 0x" + ids[n].ToString("X8"));
                }
            } finally { Marshal.FreeHGlobal(buf); }
            Ok(F<DSessOnly>(0xFCBC7E14)(s), "DRS_SaveSettings");
        } finally { F<DSessOnly>(0xDAD9CFF8)(s); }
    }
    // Sets DWORD settings on the global profile and saves. ids/values are parallel arrays.
    public static void SetGlobal3D(uint[] ids, uint[] values) {
        Init(); IntPtr s; Ok(F<DSess>(0x0694D52E)(out s), "DRS_CreateSession");
        try {
            Ok(F<DSessOnly>(0x375DBD6B)(s), "DRS_LoadSettings");
            IntPtr p; Ok(F<DProf>(0x617BFF9F)(s, out p), "DRS_GetCurrentGlobalProfile");
            var set = F<DSetSet>(0x577DD202);
            IntPtr buf = Marshal.AllocHGlobal(SZ);
            try {
                for (int n = 0; n < ids.Length; n++) {
                    for (int k = 0; k < SZ; k += 4) Marshal.WriteInt32(buf, k, 0);
                    Marshal.WriteInt32(buf, 0, SZ | (1 << 16));
                    Marshal.WriteInt32(buf, OFF_ID, (int)ids[n]);
                    Marshal.WriteInt32(buf, OFF_TYPE, 0);
                    Marshal.WriteInt32(buf, OFF_CUR, (int)values[n]);
                    Ok(set(s, p, buf), "DRS_SetSetting 0x" + ids[n].ToString("X8"));
                }
            } finally { Marshal.FreeHGlobal(buf); }
            Ok(F<DSessOnly>(0xFCBC7E14)(s), "DRS_SaveSettings");
        } finally { F<DSessOnly>(0xDAD9CFF8)(s); }
    }
}
