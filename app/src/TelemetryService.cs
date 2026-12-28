using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using System.Xml;

namespace FuryBenchApp
{
    public sealed class TelemetryService : IDisposable
    {
        private readonly string _kitRoot;
        private readonly object _cacheLock = new object();
        private Dictionary<string, object> _cachedSnapshot;
        private DateTime _cacheStampUtc = DateTime.MinValue;
        private Dictionary<string, object> _cachedInventory;
        private DateTime _invStampUtc = DateTime.MinValue;

        private readonly object _counterLock = new object();
        private PerformanceCounter _pcCpuUtil;
        private PerformanceCounter _pcCpuPerf;
        private PerformanceCounter _pcCpuTime;
        private PerformanceCounter _pcDiskRead;
        private PerformanceCounter _pcDiskWrite;
        private PerformanceCounter _pcDiskTime;
        private volatile bool _countersReady;
        private volatile bool _countersFailed;
        private int _baseCpuMaxMhz;
        private double _ramInstalledGb;
        private double _lastCpuPct;
        private double _lastClockGhz;
        private DateTime _lastAcpiProbeUtc = DateTime.MinValue;
        private double _lastAcpiTempC = -1.0;

        private readonly object _lhmLock = new object();
        private object _lhmComputer;
        private bool _lhmAttempted;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
        private struct MEMORYSTATUSEX
        {
            public uint dwLength;
            public uint dwMemoryLoad;
            public ulong ullTotalPhys;
            public ulong ullAvailPhys;
            public ulong ullTotalPageFile;
            public ulong ullAvailPageFile;
            public ulong ullTotalVirtual;
            public ulong ullAvailVirtual;
            public ulong ullAvailExtendedVirtual;
        }

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Ansi)]
        private struct DEVMODE
        {
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string dmDeviceName;
            public short dmSpecVersion;
            public short dmDriverVersion;
            public short dmSize;
            public short dmDriverExtra;
            public int dmFields;
            public int dmPositionX;
            public int dmPositionY;
            public int dmDisplayOrientation;
            public int dmDisplayFixedOutput;
            public short dmColor;
            public short dmDuplex;
            public short dmYResolution;
            public short dmTTOption;
            public short dmCollate;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)]
            public string dmFormName;
            public short dmLogPixels;
            public int dmBitsPerPel;
            public int dmPelsWidth;
            public int dmPelsHeight;
            public int dmDisplayFlags;
            public int dmDisplayFrequency;
            public int dmICMMethod;
            public int dmICMIntent;
            public int dmMediaType;
            public int dmDitherType;
            public int dmReserved1;
            public int dmReserved2;
            public int dmPanningWidth;
            public int dmPanningHeight;
        }

        [DllImport("user32.dll", CharSet = CharSet.Ansi)]
        private static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);

        public TelemetryService(string kitRoot)
        {
            _kitRoot = kitRoot;
        }

        public bool IsAdministrator()
        {
            try
            {
                WindowsIdentity id = WindowsIdentity.GetCurrent();
                WindowsPrincipal pr = new WindowsPrincipal(id);
                return pr.IsInRole(WindowsBuiltInRole.Administrator);
            }
            catch { return false; }
        }

        public void InitializeLiveCountersAsync()
        {
            Thread t = new Thread(InitCountersWorker);
            t.IsBackground = true;
            t.Name = "FuryCountersInit";
            t.Start();
        }

        private void InitCountersWorker()
        {
            EnsureBaseHardwareConstants();
            lock (_counterLock)
            {
                if (_countersReady || _countersFailed) return;
                try
                {
                    _pcCpuUtil = TryCreateCounter("Processor Information", "% Processor Utility", "_Total");
                    _pcCpuPerf = TryCreateCounter("Processor Information", "% Processor Performance", "_Total");
                    _pcCpuTime = TryCreateCounter("Processor", "% Processor Time", "_Total");
                    _pcDiskRead = TryCreateCounter("PhysicalDisk", "Disk Read Bytes/sec", "_Total");
                    _pcDiskWrite = TryCreateCounter("PhysicalDisk", "Disk Write Bytes/sec", "_Total");
                    _pcDiskTime = TryCreateCounter("PhysicalDisk", "% Disk Time", "_Total");

                    if (_pcCpuUtil != null) _pcCpuUtil.NextValue();
                    if (_pcCpuPerf != null) _pcCpuPerf.NextValue();
                    if (_pcCpuTime != null) _pcCpuTime.NextValue();
                    if (_pcDiskRead != null) _pcDiskRead.NextValue();
                    if (_pcDiskWrite != null) _pcDiskWrite.NextValue();
                    if (_pcDiskTime != null) _pcDiskTime.NextValue();

                    Thread.Sleep(250);

                    if (_pcCpuUtil != null)
                    {
                        _lastCpuPct = ClampDouble((double)_pcCpuUtil.NextValue(), 0.0, 100.0);
                    }
                    else if (_pcCpuTime != null)
                    {
                        _lastCpuPct = ClampDouble((double)_pcCpuTime.NextValue(), 0.0, 100.0);
                    }
                    if (_pcCpuPerf != null && _baseCpuMaxMhz > 0)
                    {
                        double perfPct = (double)_pcCpuPerf.NextValue();
                        _lastClockGhz = Math.Round((_baseCpuMaxMhz * (perfPct / 100.0)) / 1000.0, 2);
                    }
                    _countersReady = true;
                }
                catch
                {
                    _countersFailed = true;
                }
            }
        }

        private void EnsureBaseHardwareConstants()
        {
            if (_baseCpuMaxMhz <= 0)
            {
                try
                {
                    using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT MaxClockSpeed FROM Win32_Processor"))
                    {
                        foreach (ManagementObject mo in s.Get())
                        {
                            int mm = ToInt(mo["MaxClockSpeed"], 0);
                            if (mm > _baseCpuMaxMhz) _baseCpuMaxMhz = mm;
                        }
                    }
                }
                catch { }
            }
            if (_ramInstalledGb <= 0.0)
            {
                try
                {
                    ulong bytes = 0;
                    using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Capacity FROM Win32_PhysicalMemory"))
                    {
                        foreach (ManagementObject mo in s.Get())
                        {
                            if (mo["Capacity"] != null) bytes += Convert.ToUInt64(mo["Capacity"], CultureInfo.InvariantCulture);
                        }
                    }
                    if (bytes > 0) _ramInstalledGb = Math.Round(bytes / (1024.0 * 1024.0 * 1024.0), 1);
                }
                catch { }
            }
        }

        private static PerformanceCounter TryCreateCounter(string category, string counter, string instance)
        {
            try
            {
                return new PerformanceCounter(category, counter, instance, true);
            }
            catch { return null; }
        }

        public Dictionary<string, object> GetSystemSnapshot(bool forceRefresh)
        {
            lock (_cacheLock)
            {
                if (!forceRefresh && _cachedSnapshot != null && (DateTime.UtcNow - _cacheStampUtc).TotalSeconds < 6.0)
                {
                    return _cachedSnapshot;
                }
            }

            Dictionary<string, object> snap = BuildSystemSnapshot();
            lock (_cacheLock)
            {
                _cachedSnapshot = snap;
                _cacheStampUtc = DateTime.UtcNow;
            }
            return snap;
        }

        private Dictionary<string, object> BuildSystemSnapshot()
        {
            EnsureBaseHardwareConstants();
            bool isAdmin = IsAdministrator();
            string appMode = File.Exists(Path.Combine(_kitRoot, "Uninstall.exe")) ? "INSTALADO" : "PORTATIL";
            string osCaption = "Windows 10 / 11";
            double usableRamGb = 0.0;
            double freeRamGb = 0.0;
            double usedRamGb = 0.0;
            int ramUsedPct = 0;

            try
            {
                MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
                mem.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref mem) && mem.ullTotalPhys > 0)
                {
                    ulong usedBytes = mem.ullTotalPhys - mem.ullAvailPhys;
                    usableRamGb = Math.Round(mem.ullTotalPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    freeRamGb = Math.Round(mem.ullAvailPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    usedRamGb = Math.Round(usedBytes / (1024.0 * 1024.0 * 1024.0), 1);
                    ramUsedPct = ClampInt((int)Math.Round(((double)usedBytes / mem.ullTotalPhys) * 100.0), 0, 100);
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Caption FROM Win32_OperatingSystem"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        if (mo["Caption"] != null) osCaption = mo["Caption"].ToString().Trim();
                        break;
                    }
                }
            }
            catch { }

            // 1. CPU
            string cpuName = "Processador Windows";
            int cpuCores = 0;
            int cpuThreads = 0;
            int cpuCurMhz = 0;
            int cpuMaxMhz = 0;
            double cpuLoad = _lastCpuPct;
            List<int> loadSamples = new List<int>();

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Name, NumberOfCores, NumberOfLogicalProcessors, CurrentClockSpeed, MaxClockSpeed, LoadPercentage FROM Win32_Processor"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        if (cpuName == "Processador Windows" && mo["Name"] != null)
                        {
                            cpuName = Regex.Replace(mo["Name"].ToString(), @"\s+", " ").Trim();
                        }
                        cpuCores += ToInt(mo["NumberOfCores"], 0);
                        cpuThreads += ToInt(mo["NumberOfLogicalProcessors"], 0);
                        int cm = ToInt(mo["CurrentClockSpeed"], 0);
                        int mm = ToInt(mo["MaxClockSpeed"], 0);
                        if (cm > cpuCurMhz) cpuCurMhz = cm;
                        if (mm > cpuMaxMhz) cpuMaxMhz = mm;
                        int lp = ToInt(mo["LoadPercentage"], -1);
                        if (lp >= 0) loadSamples.Add(lp);
                    }
                }
            }
            catch { }
            if (cpuMaxMhz > _baseCpuMaxMhz) _baseCpuMaxMhz = cpuMaxMhz;

            if (!_countersReady && loadSamples.Count > 0)
            {
                double sum = 0.0;
                for (int i = 0; i < loadSamples.Count; i++) sum += loadSamples[i];
                cpuLoad = Math.Round(sum / loadSamples.Count, 1);
            }

            string cpuStatus = "OPERACIONAL";
            string cpuStatusColor = "#047857";
            if (cpuLoad >= 85.0)
            {
                cpuStatus = string.Format(CultureInfo.InvariantCulture, "CARGA ELEVADA ({0:0}%)", cpuLoad);
                cpuStatusColor = "#B45309";
            }

            string cpuTempTxt = "Monitorada durante o ensaio";
            double acpiC = isAdmin ? ProbeAcpiTempCelsius() : -1.0;
            if (acpiC >= 15.0)
            {
                cpuTempTxt = string.Format(CultureInfo.InvariantCulture, "{0:0.0} C (ACPI)", acpiC);
            }

            Dictionary<string, object> cpuObj = new Dictionary<string, object>();
            cpuObj["name"] = cpuName;
            cpuObj["cores"] = cpuCores;
            cpuObj["threads"] = cpuThreads;
            cpuObj["curMhz"] = cpuCurMhz;
            cpuObj["maxMhz"] = cpuMaxMhz;
            cpuObj["clockGhz"] = _lastClockGhz > 0 ? _lastClockGhz : Math.Round(cpuCurMhz / 1000.0, 2);
            cpuObj["loadPct"] = Math.Round(cpuLoad, 1);
            cpuObj["tempTxt"] = cpuTempTxt;
            cpuObj["status"] = cpuStatus;
            cpuObj["statusColor"] = cpuStatusColor;

            // 2. RAM (alinhada 1:1 com Gerenciador de Tarefas)
            int sticks = 0;
            int totalSlots = 0;
            int ramSpeedMhz = 0;
            ulong physBytes = 0;
            string ramType = "RAM";
            string ramTopology = "Topologia nao identificada";
            string ramStatus = "SAUDAVEL";
            string ramStatusColor = "#047857";

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Capacity, ConfiguredClockSpeed, Speed, SMBIOSMemoryType FROM Win32_PhysicalMemory"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        sticks++;
                        if (mo["Capacity"] != null) physBytes += Convert.ToUInt64(mo["Capacity"], CultureInfo.InvariantCulture);
                        int ccs = ToInt(mo["ConfiguredClockSpeed"], 0);
                        int spd = ToInt(mo["Speed"], 0);
                        if (ccs > ramSpeedMhz) ramSpeedMhz = ccs;
                        else if (spd > ramSpeedMhz) ramSpeedMhz = spd;
                        int mt = ToInt(mo["SMBIOSMemoryType"], 0);
                        if (mt > 0 && ramType == "RAM") ramType = DecodeMemoryType(mt);
                    }
                }
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT MemoryDevices FROM Win32_PhysicalMemoryArray"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        int md = ToInt(mo["MemoryDevices"], 0);
                        if (md > totalSlots) totalSlots = md;
                    }
                }
            }
            catch { }

            double installedGb = physBytes > 0 ? Math.Round(physBytes / (1024.0 * 1024.0 * 1024.0), 1) : usableRamGb;
            _ramInstalledGb = installedGb;

            if (sticks == 1 && totalSlots >= 2)
            {
                ramTopology = string.Format("SINGLE-CHANNEL (1/{0} slots)", totalSlots);
                ramStatus = "SINGLE-CHANNEL";
                ramStatusColor = "#B45309";
            }
            else if (sticks >= 2)
            {
                string slotsStr = totalSlots > 0 ? string.Format("{0}/{1}", sticks, totalSlots) : sticks.ToString(CultureInfo.InvariantCulture);
                ramTopology = string.Format("DUAL/MULTI-CHANNEL ({0} slots)", slotsStr);
                ramStatus = "DUAL-CHANNEL";
            }
            else if (sticks == 1)
            {
                ramTopology = string.Format("1 modulo ({0} slot)", totalSlots > 0 ? totalSlots : 1);
            }

            if (installedGb > 0.0 && installedGb < 7.5)
            {
                ramStatus = "CAPACIDADE LIMITADA (<8 GB)";
                ramStatusColor = "#B91C1C";
            }
            else if (ramUsedPct >= 88 && (ramStatus == "SAUDAVEL" || ramStatus == "DUAL-CHANNEL"))
            {
                ramStatus = string.Format("USO ELEVADO ({0}%)", ramUsedPct);
                ramStatusColor = "#B45309";
            }

            Dictionary<string, object> ramObj = new Dictionary<string, object>();
            ramObj["installedGb"] = installedGb;
            ramObj["totalGb"] = usableRamGb;
            ramObj["usedGb"] = usedRamGb;
            ramObj["freeGb"] = freeRamGb;
            ramObj["usedPct"] = ramUsedPct;
            ramObj["ramType"] = ramType;
            ramObj["speedMhz"] = ramSpeedMhz;
            ramObj["sticks"] = sticks;
            ramObj["totalSlots"] = totalSlots;
            ramObj["topology"] = ramTopology;
            ramObj["status"] = ramStatus;
            ramObj["statusColor"] = ramStatusColor;

            // 3. Disco / SSD SMART
            string diskName = "Unidade Principal (C:)";
            string diskBus = "N/D";
            string diskSmartHealth = "SAUDAVEL";
            int diskLifePct = -1;
            int diskSmartErrs = 0;
            double diskTotalGb = 0.0;
            double diskFreeGb = 0.0;
            int diskUsedPct = 0;
            string diskStatus = "SAUDAVEL";
            string diskStatusColor = "#047857";

            try
            {
                DriveInfo drv = new DriveInfo("C:\\");
                if (drv.IsReady && drv.TotalSize > 0)
                {
                    diskTotalGb = Math.Round(drv.TotalSize / (1024.0 * 1024.0 * 1024.0), 0);
                    diskFreeGb = Math.Round(drv.AvailableFreeSpace / (1024.0 * 1024.0 * 1024.0), 1);
                    diskUsedPct = ClampInt((int)Math.Round(((double)(drv.TotalSize - drv.AvailableFreeSpace) / drv.TotalSize) * 100.0), 0, 100);
                }
            }
            catch { }

            try
            {
                ManagementScope stScope = new ManagementScope(@"\\.\root\Microsoft\Windows\Storage");
                stScope.Connect();
                using (ManagementObjectSearcher s = new ManagementObjectSearcher(stScope, new ObjectQuery("SELECT FriendlyName, BusType, HealthStatus, MediaType FROM MSFT_PhysicalDisk")))
                {
                    bool first = true;
                    foreach (ManagementObject pd in s.Get())
                    {
                        if (first)
                        {
                            first = false;
                            if (pd["FriendlyName"] != null && !string.IsNullOrEmpty(pd["FriendlyName"].ToString().Trim()))
                            {
                                diskName = pd["FriendlyName"].ToString().Trim();
                            }
                            diskBus = MapStorageBusType(ToInt(pd["BusType"], -1), ToInt(pd["MediaType"], -1));
                        }
                        int hs = ToInt(pd["HealthStatus"], 0);
                        if (hs == 1)
                        {
                            diskSmartHealth = "ALERTA (WARNING)";
                            diskStatus = "ATENCAO (SMART)";
                            diskStatusColor = "#B45309";
                        }
                        else if (hs == 2)
                        {
                            diskSmartHealth = "CRITICO (UNHEALTHY)";
                            diskStatus = "CRITICO";
                            diskStatusColor = "#B91C1C";
                        }

                        try
                        {
                            foreach (ManagementObject rc in pd.GetRelated("MSFT_StorageReliabilityCounter"))
                            {
                                int wear = ToInt(rc["Wear"], -1);
                                if (wear >= 0 && wear <= 100)
                                {
                                    int lp = ClampInt(100 - wear, 0, 100);
                                    if (diskLifePct < 0 || lp < diskLifePct) diskLifePct = lp;
                                }
                                diskSmartErrs += ToInt(rc["ReadErrorsTotal"], 0);
                                diskSmartErrs += ToInt(rc["WriteErrorsTotal"], 0);
                            }
                        }
                        catch { }
                    }
                }
            }
            catch { }

            if (diskSmartErrs > 0 || (diskLifePct >= 0 && diskLifePct < 20))
            {
                diskStatus = "CRITICO";
                diskStatusColor = "#B91C1C";
            }
            else if (diskLifePct >= 0 && diskLifePct < 45 && diskStatus != "CRITICO")
            {
                diskStatus = string.Format("ATENCAO ({0}% VIDA)", diskLifePct);
                diskStatusColor = "#B45309";
            }
            else if (diskLifePct >= 45 && diskStatus == "SAUDAVEL")
            {
                diskStatus = string.Format("{0}% VIDA UTIL", diskLifePct);
            }
            else if (diskUsedPct >= 90 && diskStatus == "SAUDAVEL")
            {
                diskStatus = string.Format("ESPACO CRITICO ({0}%)", diskUsedPct);
                diskStatusColor = "#B45309";
            }

            Dictionary<string, object> diskObj = new Dictionary<string, object>();
            diskObj["name"] = diskName;
            diskObj["bus"] = diskBus;
            diskObj["totalGb"] = diskTotalGb;
            diskObj["freeGb"] = diskFreeGb;
            diskObj["usedPct"] = diskUsedPct;
            diskObj["smartHealth"] = diskSmartHealth;
            diskObj["lifePct"] = diskLifePct;
            diskObj["smartErrs"] = diskSmartErrs;
            diskObj["status"] = diskStatus;
            diskObj["statusColor"] = diskStatusColor;

            // 4. GPU & Plano de Energia
            string gpuName = "Controlador Grafico";
            try
            {
                List<string> gpuNames = new List<string>();
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Name FROM Win32_VideoController"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        if (mo["Name"] != null && !string.IsNullOrEmpty(mo["Name"].ToString().Trim()))
                        {
                            gpuNames.Add(mo["Name"].ToString().Trim());
                        }
                    }
                }
                if (gpuNames.Count > 0)
                {
                    gpuName = gpuNames[0];
                    for (int i = 0; i < gpuNames.Count; i++)
                    {
                        if (Regex.IsMatch(gpuNames[i], @"NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|Intel Arc", RegexOptions.IgnoreCase))
                        {
                            gpuName = gpuNames[i];
                            break;
                        }
                    }
                }
            }
            catch { }

            string powerPlan = GetActivePowerPlanName();

            // 5. Bateria & Chassi
            string detectedStation = "Desktop";
            bool hasBattery = false;
            bool batOnAc = true;
            int batChargePct = -1;
            double batHealthPct = -1.0;
            int batCycles = -1;
            int batDesignMwh = 0;
            int batFullMwh = 0;
            string batHeadline = "ALIMENTACAO AC DIRETA";
            string batDetail = string.Format("Estacao fixa | Plano: {0}", powerPlan);
            string batStatus = "AC DIRETO";
            string batStatusColor = "#1D6FE2";
            int batBarPct = 100;
            bool isLaptopChassis = false;

            try
            {
                PowerStatus ps = SystemInformation.PowerStatus;
                if (ps.BatteryChargeStatus != BatteryChargeStatus.NoSystemBattery && ps.BatteryChargeStatus != BatteryChargeStatus.Unknown)
                {
                    hasBattery = true;
                }
                batOnAc = (ps.PowerLineStatus == PowerLineStatus.Online);
                if (ps.BatteryLifePercent >= 0.0f && ps.BatteryLifePercent <= 1.0f)
                {
                    batChargePct = ClampInt((int)Math.Round(ps.BatteryLifePercent * 100.0f), 0, 100);
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT EstimatedChargeRemaining, BatteryStatus FROM Win32_Battery"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        hasBattery = true;
                        int chg = ToInt(mo["EstimatedChargeRemaining"], -1);
                        if (chg >= 0) batChargePct = ClampInt(chg, 0, 100);
                        int st = ToInt(mo["BatteryStatus"], 0);
                        batOnAc = (st == 2 || st == 6 || st == 7 || st == 8 || st == 9);
                        break;
                    }
                }
                int[] laptopCodes = new int[] { 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 };
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ChassisTypes FROM Win32_SystemEnclosure"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        Array cts = mo["ChassisTypes"] as Array;
                        if (cts != null)
                        {
                            for (int i = 0; i < cts.Length; i++)
                            {
                                int code = ToInt(cts.GetValue(i), -1);
                                if (Array.IndexOf(laptopCodes, code) >= 0)
                                {
                                    isLaptopChassis = true;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            catch { }

            if (hasBattery || isLaptopChassis)
            {
                detectedStation = "Notebook";
                if (hasBattery)
                {
                    ReadBatteryHealthDetails(out batDesignMwh, out batFullMwh, out batHealthPct, out batCycles);
                    string acStr = batOnAc ? "Conectado (AC)" : "Em Bateria (DC)";
                    if (batHealthPct >= 80.0)
                    {
                        batStatus = string.Format(CultureInfo.InvariantCulture, "SAUDAVEL ({0:0.0}%)", batHealthPct);
                        batStatusColor = "#047857";
                    }
                    else if (batHealthPct >= 60.0)
                    {
                        batStatus = "DESGASTE MODERADO";
                        batStatusColor = "#B45309";
                    }
                    else if (batHealthPct >= 0.0)
                    {
                        batStatus = "SUBSTITUICAO RECOMENDADA";
                        batStatusColor = "#B91C1C";
                    }
                    else
                    {
                        batStatus = batOnAc
                            ? string.Format("CARGA {0}% (AC)", batChargePct >= 0 ? batChargePct : 0)
                            : string.Format("EM BATERIA ({0}%)", batChargePct >= 0 ? batChargePct : 0);
                        batStatusColor = "#1D6FE2";
                    }

                    batHeadline = batHealthPct >= 0.0
                        ? string.Format(CultureInfo.InvariantCulture, "{0:0.0}% DE SAUDE | CARGA {1}%", batHealthPct, batChargePct >= 0 ? batChargePct : 0)
                        : string.Format("CARGA ATUAL: {0}% ({1})", batChargePct >= 0 ? batChargePct : 0, acStr);
                    string capStr = batDesignMwh > 0 ? string.Format("{0} / {1} mWh", batFullMwh, batDesignMwh) : "Capacidade N/D";
                    string cycStr = batCycles >= 0 ? string.Format("{0} ciclos", batCycles) : "Ciclos N/D";
                    batDetail = string.Format("{0} | {1} | {2} | Plano: {3}", acStr, capStr, cycStr, powerPlan);
                    batBarPct = batHealthPct >= 0.0
                        ? ClampInt((int)Math.Round(batHealthPct), 0, 100)
                        : (batChargePct >= 0 ? batChargePct : 50);
                }
                else
                {
                    batHeadline = "CHASSI PORTATIL (BATERIA AUSENTE)";
                    batDetail = string.Format("Sem bateria detectada | Plano: {0}", powerPlan);
                    batStatus = "BATERIA NAO DETECTADA";
                    batStatusColor = "#B45309";
                    batBarPct = 0;
                }
            }

            Dictionary<string, object> batObj = new Dictionary<string, object>();
            batObj["hasBattery"] = hasBattery;
            batObj["onAc"] = batOnAc;
            batObj["chargePct"] = batChargePct;
            batObj["healthPct"] = batHealthPct;
            batObj["cycles"] = batCycles;
            batObj["designMwh"] = batDesignMwh;
            batObj["fullMwh"] = batFullMwh;
            batObj["headline"] = batHeadline;
            batObj["detail"] = batDetail;
            batObj["status"] = batStatus;
            batObj["statusColor"] = batStatusColor;
            batObj["barPct"] = batBarPct;

            Dictionary<string, object> result = new Dictionary<string, object>();
            result["product"] = "FURYBENCH PRO";
            result["hostname"] = Environment.MachineName;
            result["osCaption"] = osCaption;
            result["isAdmin"] = isAdmin;
            result["appMode"] = appMode;
            result["kitRoot"] = _kitRoot;
            result["detectedStation"] = detectedStation;
            result["gpuName"] = gpuName;
            result["powerPlan"] = powerPlan;
            result["cpu"] = cpuObj;
            result["ram"] = ramObj;
            result["disk"] = diskObj;
            result["battery"] = batObj;
            return result;
        }

        public Dictionary<string, object> GetLiveSample(JobRunner runner)
        {
            long ts = (long)(DateTime.UtcNow - new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc)).TotalMilliseconds;
            double cpuPct = _lastCpuPct;
            double cpuClockGhz = _lastClockGhz;
            double diskMBs = 0.0;
            double diskPct = 0.0;

            if (_countersReady)
            {
                lock (_counterLock)
                {
                    try
                    {
                        if (_pcCpuUtil != null)
                        {
                            cpuPct = Math.Round(ClampDouble((double)_pcCpuUtil.NextValue(), 0.0, 100.0), 1);
                            _lastCpuPct = cpuPct;
                        }
                        else if (_pcCpuTime != null)
                        {
                            cpuPct = Math.Round(ClampDouble((double)_pcCpuTime.NextValue(), 0.0, 100.0), 1);
                            _lastCpuPct = cpuPct;
                        }

                        if (_pcCpuPerf != null && _baseCpuMaxMhz > 0)
                        {
                            double perfPct = Math.Max(0.0, (double)_pcCpuPerf.NextValue());
                            cpuClockGhz = Math.Round((_baseCpuMaxMhz * (perfPct / 100.0)) / 1000.0, 2);
                            _lastClockGhz = cpuClockGhz;
                        }

                        double rd = _pcDiskRead != null ? Math.Max(0.0, (double)_pcDiskRead.NextValue()) : 0.0;
                        double wr = _pcDiskWrite != null ? Math.Max(0.0, (double)_pcDiskWrite.NextValue()) : 0.0;
                        diskMBs = Math.Round((rd + wr) / (1024.0 * 1024.0), 2);
                        if (_pcDiskTime != null)
                        {
                            diskPct = Math.Round(ClampDouble((double)_pcDiskTime.NextValue(), 0.0, 100.0), 1);
                        }
                    }
                    catch { }
                }
            }

            double ramPct = 0.0;
            double ramUsedGb = 0.0;
            double ramFreeGb = 0.0;
            double ramTotalGb = 0.0;
            try
            {
                MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
                mem.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref mem) && mem.ullTotalPhys > 0)
                {
                    ulong usedBytes = mem.ullTotalPhys - mem.ullAvailPhys;
                    ramTotalGb = Math.Round(mem.ullTotalPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    ramFreeGb = Math.Round(mem.ullAvailPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    ramUsedGb = Math.Round(usedBytes / (1024.0 * 1024.0 * 1024.0), 1);
                    ramPct = Math.Round(((double)usedBytes / mem.ullTotalPhys) * 100.0, 1);
                }
            }
            catch { }

            double tempC = -1.0;
            string tempSource = "Indisponivel";
            if (runner != null && runner.IsRunning && runner.LastJobTempC >= 15.0)
            {
                tempC = Math.Round(runner.LastJobTempC, 1);
                tempSource = "Job";
            }
            else if (IsAdministrator())
            {
                if ((DateTime.UtcNow - _lastAcpiProbeUtc).TotalSeconds >= 3.0)
                {
                    _lastAcpiTempC = ProbeAcpiTempCelsius();
                    _lastAcpiProbeUtc = DateTime.UtcNow;
                }
                if (_lastAcpiTempC >= 15.0)
                {
                    tempC = Math.Round(_lastAcpiTempC, 1);
                    tempSource = "ACPI";
                }
            }

            int batPct = -1;
            bool batOnAc = true;
            try
            {
                PowerStatus ps = SystemInformation.PowerStatus;
                batOnAc = (ps.PowerLineStatus == PowerLineStatus.Online);
                if (ps.BatteryChargeStatus != BatteryChargeStatus.NoSystemBattery && ps.BatteryChargeStatus != BatteryChargeStatus.Unknown)
                {
                    batPct = ClampInt((int)Math.Round(ps.BatteryLifePercent * 100.0f), 0, 100);
                }
            }
            catch { }

            bool throttling = (cpuClockGhz > 0.0 && cpuClockGhz < 0.75 && cpuPct >= 30.0);

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["ts"] = ts;
            res["cpuPct"] = cpuPct;
            res["cpuClockGhz"] = cpuClockGhz;
            res["powerThrottlingAlert"] = throttling;
            res["ramInstalledGb"] = _ramInstalledGb > 0 ? _ramInstalledGb : ramTotalGb;
            res["ramPct"] = ramPct;
            res["ramUsedGb"] = ramUsedGb;
            res["ramFreeGb"] = ramFreeGb;
            res["ramTotalGb"] = ramTotalGb;
            res["diskMBs"] = diskMBs;
            res["diskPct"] = diskPct;
            res["tempC"] = tempC;
            res["tempSource"] = tempSource;
            res["batPct"] = batPct;
            res["batOnAc"] = batOnAc;
            res["fanRpm"] = runner != null ? runner.LastJobFanRpm : -1;
            res["cpuWatts"] = runner != null ? runner.LastJobCpuWatts : -1.0;
            res["gpuWatts"] = runner != null ? runner.LastJobGpuWatts : -1.0;
            res["job"] = runner != null ? runner.GetBriefStatus() : null;
            return res;
        }

        public Dictionary<string, object> GetDeepInventory(bool forceRefresh)
        {
            lock (_cacheLock)
            {
                if (!forceRefresh && _cachedInventory != null && (DateTime.UtcNow - _invStampUtc).TotalSeconds < 20.0)
                {
                    return _cachedInventory;
                }
            }

            Dictionary<string, object> inv = BuildDeepInventory();
            lock (_cacheLock)
            {
                _cachedInventory = inv;
                _invStampUtc = DateTime.UtcNow;
            }
            return inv;
        }

        private Dictionary<string, object> BuildDeepInventory()
        {
            // 1. Identidade & BIOS
            string vendor = "N/D";
            string model = "Estacao Windows";
            string serviceTag = "N/D";
            string uuid = "N/D";
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Vendor, Name, IdentifyingNumber, UUID FROM Win32_ComputerSystemProduct"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        if (mo["Vendor"] != null) vendor = mo["Vendor"].ToString().Trim();
                        if (mo["Name"] != null) model = mo["Name"].ToString().Trim();
                        if (mo["IdentifyingNumber"] != null && !string.IsNullOrEmpty(mo["IdentifyingNumber"].ToString().Trim()))
                        {
                            serviceTag = mo["IdentifyingNumber"].ToString().Trim();
                        }
                        if (mo["UUID"] != null) uuid = mo["UUID"].ToString().Trim();
                        break;
                    }
                }
            }
            catch { }

            string biosMfg = "";
            string biosVer = "N/D";
            string biosDateStr = "N/D";
            double biosAgeYears = 0.0;
            bool biosOutdated = false;
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Manufacturer, SMBIOSBIOSVersion, ReleaseDate, SerialNumber FROM Win32_BIOS"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        if (mo["Manufacturer"] != null) biosMfg = mo["Manufacturer"].ToString().Trim();
                        if (mo["SMBIOSBIOSVersion"] != null) biosVer = mo["SMBIOSBIOSVersion"].ToString().Trim();
                        if ((serviceTag == "N/D" || string.IsNullOrEmpty(serviceTag)) && mo["SerialNumber"] != null)
                        {
                            serviceTag = mo["SerialNumber"].ToString().Trim();
                        }
                        if (mo["ReleaseDate"] != null)
                        {
                            try
                            {
                                DateTime dt = ManagementDateTimeConverter.ToDateTime(mo["ReleaseDate"].ToString());
                                biosDateStr = dt.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
                                biosAgeYears = Math.Max(0.0, Math.Round((DateTime.Now - dt).TotalDays / 365.25, 1));
                                biosOutdated = (biosAgeYears > 2.0);
                            }
                            catch { }
                        }
                        break;
                    }
                }
            }
            catch { }

            string boardName = "Placa-Mae";
            string boardSerial = "N/D";
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Manufacturer, Product, Version, SerialNumber FROM Win32_BaseBoard"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        string bm = mo["Manufacturer"] != null ? mo["Manufacturer"].ToString().Trim() : "";
                        string bp = mo["Product"] != null ? mo["Product"].ToString().Trim() : "";
                        string bv = mo["Version"] != null ? mo["Version"].ToString().Trim() : "";
                        boardName = string.Format("{0} {1}{2}", bm, bp, string.IsNullOrEmpty(bv) ? "" : (" Rev " + bv)).Trim();
                        if (mo["SerialNumber"] != null) boardSerial = mo["SerialNumber"].ToString().Trim();
                        break;
                    }
                }
            }
            catch { }

            Dictionary<string, object> prodObj = new Dictionary<string, object>();
            prodObj["vendor"] = vendor;
            prodObj["model"] = model;
            prodObj["serviceTag"] = serviceTag;
            prodObj["uuid"] = uuid;
            prodObj["boardName"] = boardName;
            prodObj["boardSerial"] = boardSerial;
            prodObj["biosVersion"] = biosVer;
            prodObj["biosManufacturer"] = biosMfg;
            prodObj["biosDate"] = biosDateStr;
            prodObj["biosAgeYears"] = biosAgeYears;
            prodObj["biosOutdated"] = biosOutdated;

            // 2. Mapa Slot-a-Slot de Memoria RAM
            int totalSlots = 0;
            double maxCapacityGb = 0.0;
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT MemoryDevices, MaxCapacity, MaxCapacityEx FROM Win32_PhysicalMemoryArray"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        totalSlots += ToInt(mo["MemoryDevices"], 0);
                        double capKb = ToDouble(mo["MaxCapacityEx"], 0.0);
                        if (capKb <= 0.0) capKb = ToDouble(mo["MaxCapacity"], 0.0);
                        if (capKb > 0.0) maxCapacityGb += Math.Round(capKb / (1024.0 * 1024.0), 0);
                    }
                }
            }
            catch { }

            List<Dictionary<string, object>> slots = new List<Dictionary<string, object>>();
            double installedTotalGb = 0.0;
            int occupiedSlots = 0;
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT DeviceLocator, BankLabel, Capacity, SMBIOSMemoryType, ConfiguredClockSpeed, Speed, Manufacturer, PartNumber, SerialNumber FROM Win32_PhysicalMemory"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        occupiedSlots++;
                        double capGb = mo["Capacity"] != null
                            ? Math.Round(Convert.ToDouble(mo["Capacity"], CultureInfo.InvariantCulture) / (1024.0 * 1024.0 * 1024.0), 1)
                            : 0.0;
                        installedTotalGb += capGb;

                        string locator = mo["DeviceLocator"] != null ? mo["DeviceLocator"].ToString().Trim() : ("DIMM" + occupiedSlots);
                        string bank = mo["BankLabel"] != null ? mo["BankLabel"].ToString().Trim() : "";
                        int mtype = ToInt(mo["SMBIOSMemoryType"], 0);
                        int spd = ToInt(mo["ConfiguredClockSpeed"], 0);
                        if (spd <= 0) spd = ToInt(mo["Speed"], 0);
                        string rawMfg = mo["Manufacturer"] != null ? mo["Manufacturer"].ToString().Trim() : "N/D";
                        string pn = mo["PartNumber"] != null ? mo["PartNumber"].ToString().Trim() : "N/D";
                        string sn = mo["SerialNumber"] != null ? mo["SerialNumber"].ToString().Trim() : "N/D";

                        Dictionary<string, object> slot = new Dictionary<string, object>();
                        slot["occupied"] = true;
                        slot["locator"] = locator;
                        slot["bankLabel"] = bank;
                        slot["capacityGb"] = capGb;
                        slot["type"] = DecodeMemoryType(mtype);
                        slot["speedMhz"] = spd;
                        slot["manufacturer"] = DecodeJedecManufacturer(rawMfg);
                        slot["partNumber"] = pn;
                        slot["serialNumber"] = sn;
                        slots.Add(slot);
                    }
                }
            }
            catch { }

            if (totalSlots < occupiedSlots) totalSlots = occupiedSlots;
            int freeSlots = Math.Max(0, totalSlots - occupiedSlots);
            for (int f = 1; f <= freeSlots; f++)
            {
                Dictionary<string, object> empty = new Dictionary<string, object>();
                empty["occupied"] = false;
                empty["locator"] = string.Format("SLOT {0} (LIVRE)", occupiedSlots + f);
                empty["bankLabel"] = "";
                empty["capacityGb"] = 0.0;
                empty["type"] = slots.Count > 0 ? slots[0]["type"] : "RAM";
                empty["speedMhz"] = 0;
                empty["manufacturer"] = "";
                empty["partNumber"] = "";
                empty["serialNumber"] = "";
                slots.Add(empty);
            }

            Dictionary<string, object> memObj = new Dictionary<string, object>();
            memObj["totalSlots"] = totalSlots;
            memObj["occupiedSlots"] = occupiedSlots;
            memObj["freeSlots"] = freeSlots;
            memObj["installedTotalGb"] = Math.Round(installedTotalGb, 1);
            memObj["maxCapacityGb"] = maxCapacityGb;
            memObj["slots"] = slots;

            // 3. Monitores Conectados (EDID + Displays ativos)
            List<string> activeResolutions = new List<string>();
            List<int> activeRates = new List<int>();
            try
            {
                Screen[] screens = Screen.AllScreens;
                for (int i = 0; i < screens.Length; i++)
                {
                    DEVMODE dm = new DEVMODE();
                    dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
                    if (EnumDisplaySettings(screens[i].DeviceName, -1, ref dm) && dm.dmPelsWidth > 0)
                    {
                        activeResolutions.Add(string.Format("{0} x {1}", dm.dmPelsWidth, dm.dmPelsHeight));
                        activeRates.Add(dm.dmDisplayFrequency);
                    }
                    else
                    {
                        activeResolutions.Add(string.Format("{0} x {1}", screens[i].Bounds.Width, screens[i].Bounds.Height));
                        activeRates.Add(0);
                    }
                }
            }
            catch { }

            List<Dictionary<string, object>> monitors = new List<Dictionary<string, object>>();
            try
            {
                ManagementScope wmiScope = new ManagementScope(@"\\.\root\wmi");
                wmiScope.Connect();
                using (ManagementObjectSearcher s = new ManagementObjectSearcher(wmiScope, new ObjectQuery("SELECT ManufacturerName, UserFriendlyName, SerialNumberID, InstanceName FROM WmiMonitorID")))
                {
                    int idx = 0;
                    foreach (ManagementObject mo in s.Get())
                    {
                        string pnp = DecodeUshortAscii(mo["ManufacturerName"] as Array);
                        string friendly = DecodeUshortAscii(mo["UserFriendlyName"] as Array);
                        string serial = DecodeUshortAscii(mo["SerialNumberID"] as Array);
                        string mfgName = MapMonitorManufacturer(pnp);

                        string resTxt = idx < activeResolutions.Count ? activeResolutions[idx] : (activeResolutions.Count > 0 ? activeResolutions[0] : "N/D");
                        int hz = idx < activeRates.Count ? activeRates[idx] : 0;

                        Dictionary<string, object> mon = new Dictionary<string, object>();
                        mon["manufacturer"] = string.IsNullOrEmpty(mfgName) ? "Generico" : mfgName;
                        mon["pnpCode"] = pnp;
                        mon["model"] = string.IsNullOrEmpty(friendly) ? "Monitor PnP" : friendly;
                        mon["serialNumber"] = string.IsNullOrEmpty(serial) ? "N/D" : serial;
                        mon["resolution"] = resTxt;
                        mon["refreshHz"] = hz;
                        monitors.Add(mon);
                        idx++;
                    }
                }
            }
            catch { }

            // 4. Drivers & Erros do Gerenciador de Dispositivos
            List<Dictionary<string, object>> pnpErrors = new List<Dictionary<string, object>>();
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Name, ConfigManagerErrorCode, DeviceID FROM Win32_PnPEntity WHERE ConfigManagerErrorCode != 0"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        Dictionary<string, object> pe = new Dictionary<string, object>();
                        pe["name"] = mo["Name"] != null ? mo["Name"].ToString().Trim() : "Dispositivo desconhecido";
                        pe["errorCode"] = ToInt(mo["ConfigManagerErrorCode"], -1);
                        pe["deviceId"] = mo["DeviceID"] != null ? mo["DeviceID"].ToString() : "";
                        pnpErrors.Add(pe);
                    }
                }
            }
            catch { }

            List<Dictionary<string, object>> keyDrivers = new List<Dictionary<string, object>>();
            HashSet<string> seenDrivers = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Name, DriverVersion, DriverDate FROM Win32_VideoController"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        string dn = mo["Name"] != null ? mo["Name"].ToString().Trim() : "";
                        if (string.IsNullOrEmpty(dn) || seenDrivers.Contains(dn)) continue;
                        seenDrivers.Add(dn);
                        Dictionary<string, object> kd = new Dictionary<string, object>();
                        kd["subsystem"] = "Video / GPU";
                        kd["deviceName"] = dn;
                        kd["version"] = mo["DriverVersion"] != null ? mo["DriverVersion"].ToString().Trim() : "N/D";
                        kd["date"] = FormatWmiDate(mo["DriverDate"]);
                        keyDrivers.Add(kd);
                    }
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT DeviceName, DeviceClass, DriverVersion, DriverDate FROM Win32_PnPSignedDriver WHERE DeviceClass = 'NET' OR DeviceClass = 'SCSIAdapter' OR DeviceClass = 'DiskDrive'"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        string dn = mo["DeviceName"] != null ? mo["DeviceName"].ToString().Trim() : "";
                        if (string.IsNullOrEmpty(dn) || seenDrivers.Contains(dn)) continue;
                        if (Regex.IsMatch(dn, @"WAN Miniport|Kernel Debug|Microsoft.*Virtual|Hyper-V", RegexOptions.IgnoreCase)) continue;
                        seenDrivers.Add(dn);
                        string cls = mo["DeviceClass"] != null ? mo["DeviceClass"].ToString().Trim() : "Sistema";
                        string sub = cls == "NET" ? "Rede" : "Armazenamento";
                        Dictionary<string, object> kd = new Dictionary<string, object>();
                        kd["subsystem"] = sub;
                        kd["deviceName"] = dn;
                        kd["version"] = mo["DriverVersion"] != null ? mo["DriverVersion"].ToString().Trim() : "N/D";
                        kd["date"] = FormatWmiDate(mo["DriverDate"]);
                        keyDrivers.Add(kd);
                        if (keyDrivers.Count >= 12) break;
                    }
                }
            }
            catch { }

            Dictionary<string, object> drvObj = new Dictionary<string, object>();
            drvObj["errorCount"] = pnpErrors.Count;
            drvObj["errors"] = pnpErrors;
            drvObj["keyDrivers"] = keyDrivers;

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["product"] = prodObj;
            res["memory"] = memObj;
            res["monitors"] = monitors;
            res["drivers"] = drvObj;
            return res;
        }

        public Dictionary<string, object> ProbePhysicalSensors(JobRunner runner)
        {
            double clockGhz = _lastClockGhz;
            if (_countersReady && _pcCpuPerf != null && _baseCpuMaxMhz > 0)
            {
                lock (_counterLock)
                {
                    try
                    {
                        clockGhz = Math.Round((_baseCpuMaxMhz * (Math.Max(0.0, (double)_pcCpuPerf.NextValue()) / 100.0)) / 1000.0, 2);
                        _lastClockGhz = clockGhz;
                    }
                    catch { }
                }
            }

            bool throttling = (clockGhz > 0.0 && clockGhz < 0.75 && _lastCpuPct >= 30.0);
            bool isAdmin = IsAdministrator();

            int fanRpm = runner != null ? runner.LastJobFanRpm : -1;
            double cpuWatts = runner != null ? runner.LastJobCpuWatts : -1.0;
            double gpuWatts = runner != null ? runner.LastJobGpuWatts : -1.0;
            double tempC = (runner != null && runner.LastJobTempC >= 15.0) ? runner.LastJobTempC : -1.0;
            string source = "Indisponivel";
            string note = "Leitura de RPM e Watts (TDP) requer execucao como Administrador com LibreHardwareMonitor ativo.";

            if (fanRpm >= 0 || cpuWatts >= 0.0 || tempC >= 15.0)
            {
                source = "Motor Ativo";
                note = "Sensores lidos diretamente durante a execucao do ensaio.";
            }
            else if (isAdmin)
            {
                Dictionary<string, object> lhmRes = TryReadLhmDirect();
                if ((bool)lhmRes["ok"])
                {
                    fanRpm = (int)lhmRes["fanRpm"];
                    cpuWatts = (double)lhmRes["cpuWatts"];
                    gpuWatts = (double)lhmRes["gpuWatts"];
                    if ((double)lhmRes["tempC"] >= 15.0) tempC = (double)lhmRes["tempC"];
                    source = "LibreHardwareMonitor (Admin)";
                    note = (fanRpm >= 0 || cpuWatts >= 0.0 || tempC >= 15.0)
                        ? "Sensores fisicos lidos diretamente do hardware."
                        : "Hardware nao expoe registradores de RPM/Watts neste modelo ou PawnIO ausente.";
                }
                else
                {
                    note = lhmRes["note"].ToString();
                }
            }

            if (tempC < 15.0 && isAdmin)
            {
                double acpi = ProbeAcpiTempCelsius();
                if (acpi >= 15.0)
                {
                    tempC = acpi;
                    if (source == "Indisponivel") source = "ACPI ThermalZone";
                }
            }

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["isAdmin"] = isAdmin;
            res["clockGhz"] = clockGhz;
            res["baseMaxMhz"] = _baseCpuMaxMhz;
            res["powerThrottlingAlert"] = throttling;
            res["fanRpm"] = fanRpm;
            res["cpuWatts"] = cpuWatts;
            res["gpuWatts"] = gpuWatts;
            res["tempC"] = tempC;
            res["source"] = source;
            res["note"] = note;
            return res;
        }

        private Dictionary<string, object> TryReadLhmDirect()
        {
            Dictionary<string, object> r = new Dictionary<string, object>();
            r["ok"] = false;
            r["fanRpm"] = -1;
            r["cpuWatts"] = -1.0;
            r["gpuWatts"] = -1.0;
            r["tempC"] = -1.0;
            r["note"] = "LibreHardwareMonitorLib.dll nao localizada.";

            string dllPath = Path.Combine(_kitRoot, @"ferramentas\LibreHardwareMonitor\LibreHardwareMonitorLib.dll");
            if (!File.Exists(dllPath)) return r;

            lock (_lhmLock)
            {
                try
                {
                    if (_lhmComputer == null && !_lhmAttempted)
                    {
                        _lhmAttempted = true;
                        Assembly asm = Assembly.LoadFrom(dllPath);
                        Type compType = asm.GetType("LibreHardwareMonitor.Hardware.Computer");
                        if (compType != null)
                        {
                            object comp = Activator.CreateInstance(compType);
                            SetProp(compType, comp, "IsCpuEnabled", true);
                            SetProp(compType, comp, "IsGpuEnabled", true);
                            SetProp(compType, comp, "IsMotherboardEnabled", true);
                            SetProp(compType, comp, "IsControllerEnabled", true);
                            compType.GetMethod("Open").Invoke(comp, null);
                            _lhmComputer = comp;
                        }
                    }

                    if (_lhmComputer == null) return r;

                    Type ct = _lhmComputer.GetType();
                    System.Collections.IEnumerable hwList = ct.GetProperty("Hardware").GetValue(_lhmComputer, null) as System.Collections.IEnumerable;
                    int bestRpm = -1;
                    double bestCpuW = -1.0;
                    double bestGpuW = -1.0;
                    double bestTemp = -1.0;

                    if (hwList != null)
                    {
                        foreach (object hw in hwList)
                        {
                            InspectLhmHardware(hw, ref bestRpm, ref bestCpuW, ref bestGpuW, ref bestTemp);
                        }
                    }

                    r["ok"] = true;
                    r["fanRpm"] = bestRpm;
                    r["cpuWatts"] = bestCpuW >= 0 ? Math.Round(bestCpuW, 1) : -1.0;
                    r["gpuWatts"] = bestGpuW >= 0 ? Math.Round(bestGpuW, 1) : -1.0;
                    r["tempC"] = bestTemp >= 15.0 ? Math.Round(bestTemp, 1) : -1.0;
                    r["note"] = "Leitura concluida.";
                    return r;
                }
                catch (Exception ex)
                {
                    r["note"] = "Falha na leitura LibreHardwareMonitor: " + ex.Message;
                    return r;
                }
            }
        }

        private static void InspectLhmHardware(object hw, ref int bestRpm, ref double bestCpuW, ref double bestGpuW, ref double bestTemp)
        {
            if (hw == null) return;
            Type ht = hw.GetType();
            ht.GetMethod("Update").Invoke(hw, null);
            string hwTypeStr = ht.GetProperty("HardwareType").GetValue(hw, null).ToString();

            System.Collections.IEnumerable sensors = ht.GetProperty("Sensors").GetValue(hw, null) as System.Collections.IEnumerable;
            if (sensors != null)
            {
                foreach (object sn in sensors)
                {
                    Type st = sn.GetType();
                    object valObj = st.GetProperty("Value").GetValue(sn, null);
                    if (valObj == null) continue;
                    double val = Convert.ToDouble(valObj, CultureInfo.InvariantCulture);
                    string sType = st.GetProperty("SensorType").GetValue(sn, null).ToString();
                    string sName = st.GetProperty("Name").GetValue(sn, null).ToString();

                    if (sType == "Fan" && val > 0.0)
                    {
                        int rpm = (int)Math.Round(val);
                        if (rpm > bestRpm) bestRpm = rpm;
                    }
                    else if (sType == "Power" && val >= 0.0)
                    {
                        if (hwTypeStr.IndexOf("Cpu", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            if (sName.IndexOf("Package", StringComparison.OrdinalIgnoreCase) >= 0 || bestCpuW < 0) bestCpuW = val;
                        }
                        else if (hwTypeStr.IndexOf("Gpu", StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            if (val > bestGpuW) bestGpuW = val;
                        }
                    }
                    else if (sType == "Temperature" && val >= 15.0 && val <= 125.0)
                    {
                        if (val > bestTemp) bestTemp = val;
                    }
                }
            }

            System.Collections.IEnumerable subs = ht.GetProperty("SubHardware").GetValue(hw, null) as System.Collections.IEnumerable;
            if (subs != null)
            {
                foreach (object sub in subs) InspectLhmHardware(sub, ref bestRpm, ref bestCpuW, ref bestGpuW, ref bestTemp);
            }
        }

        private static void SetProp(Type t, object obj, string name, object val)
        {
            PropertyInfo pi = t.GetProperty(name);
            if (pi != null) pi.SetValue(obj, val, null);
        }

        private static double ProbeAcpiTempCelsius()
        {
            double best = -1.0;
            try
            {
                ManagementScope wmiScope = new ManagementScope(@"\\.\root\wmi");
                wmiScope.Connect();
                using (ManagementObjectSearcher s = new ManagementObjectSearcher(wmiScope, new ObjectQuery("SELECT CurrentTemperature FROM MSAcpi_ThermalZoneTemperature")))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        double raw = ToDouble(mo["CurrentTemperature"], 0.0);
                        if (raw > 0.0)
                        {
                            double tc = (raw / 10.0) - 273.15;
                            if (tc >= 15.0 && tc <= 120.0 && tc > best) best = tc;
                        }
                    }
                }
            }
            catch { }
            return best >= 15.0 ? Math.Round(best, 1) : -1.0;
        }

        private static string GetActivePowerPlanName()
        {
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo("powercfg.exe", "/getactivescheme");
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                using (Process p = Process.Start(psi))
                {
                    string outTxt = p.StandardOutput.ReadToEnd();
                    p.WaitForExit(1500);
                    Match m = Regex.Match(outTxt, @"\(([^)]+)\)\s*$");
                    if (m.Success) return m.Groups[1].Value.Trim();
                }
            }
            catch { }
            return "Padrao Windows";
        }

        private static void ReadBatteryHealthDetails(out int designMwh, out int fullMwh, out double healthPct, out int cycles)
        {
            designMwh = 0;
            fullMwh = 0;
            healthPct = -1.0;
            cycles = -1;

            string tmpXml = Path.Combine(Path.GetTempPath(), "fb_app_bat_" + Guid.NewGuid().ToString("N").Substring(0, 8) + ".xml");
            try
            {
                ProcessStartInfo psi = new ProcessStartInfo("powercfg.exe", string.Format("/batteryreport /xml /output \"{0}\"", tmpXml));
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                using (Process p = Process.Start(psi)) p.WaitForExit(3500);

                if (File.Exists(tmpXml))
                {
                    XmlDocument doc = new XmlDocument();
                    doc.Load(tmpXml);
                    XmlNodeList nodes = doc.SelectNodes("//BatteryReport/Batteries/Battery");
                    if (nodes != null && nodes.Count > 0)
                    {
                        double sumDes = 0.0;
                        double sumFul = 0.0;
                        int maxCyc = -1;
                        foreach (XmlNode n in nodes)
                        {
                            double dc = ParseDoubleNode(n["DesignCapacity"]);
                            double fc = ParseDoubleNode(n["FullChargeCapacity"]);
                            int cy = ParseIntNode(n["CycleCount"]);
                            if (dc > 0 && fc > 0) { sumDes += dc; sumFul += fc; }
                            if (cy > maxCyc) maxCyc = cy;
                        }
                        if (sumDes > 0 && sumFul > 0)
                        {
                            designMwh = (int)sumDes;
                            fullMwh = (int)sumFul;
                            healthPct = Math.Round(Math.Min(100.0, (sumFul / sumDes) * 100.0), 1);
                        }
                        if (maxCyc >= 0) cycles = maxCyc;
                    }
                }
            }
            catch { }
            finally
            {
                try { if (File.Exists(tmpXml)) File.Delete(tmpXml); } catch { }
            }

            if (healthPct < 0.0)
            {
                try
                {
                    ManagementScope wmiScope = new ManagementScope(@"\\.\root\wmi");
                    wmiScope.Connect();
                    int des = 0;
                    int ful = 0;
                    using (ManagementObjectSearcher s1 = new ManagementObjectSearcher(wmiScope, new ObjectQuery("SELECT DesignedCapacity FROM BatteryStaticData")))
                    {
                        foreach (ManagementObject mo in s1.Get()) { des = ToInt(mo["DesignedCapacity"], 0); break; }
                    }
                    using (ManagementObjectSearcher s2 = new ManagementObjectSearcher(wmiScope, new ObjectQuery("SELECT FullChargedCapacity FROM BatteryFullChargedCapacity")))
                    {
                        foreach (ManagementObject mo in s2.Get()) { ful = ToInt(mo["FullChargedCapacity"], 0); break; }
                    }
                    using (ManagementObjectSearcher s3 = new ManagementObjectSearcher(wmiScope, new ObjectQuery("SELECT CycleCount FROM BatteryCycleCount")))
                    {
                        foreach (ManagementObject mo in s3.Get()) { cycles = ToInt(mo["CycleCount"], -1); break; }
                    }
                    if (des > 0 && ful > 0)
                    {
                        designMwh = des;
                        fullMwh = ful;
                        healthPct = Math.Round(Math.Min(100.0, ((double)ful / des) * 100.0), 1);
                    }
                }
                catch { }
            }
        }

        private static string DecodeMemoryType(int code)
        {
            switch (code)
            {
                case 24: return "DDR3";
                case 26: return "DDR4";
                case 29: return "DDR4";
                case 30: return "LPDDR4";
                case 34: return "DDR5";
                case 35: return "LPDDR5";
                default: return "RAM";
            }
        }

        private static string DecodeJedecManufacturer(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return "N/D";
            string up = raw.ToUpperInvariant();
            if (up.Contains("SAMSUNG") || up.Contains("80CE") || up.Contains("CE00")) return "Samsung";
            if (up.Contains("HYNIX") || up.Contains("80AD") || up.Contains("AD00")) return "SK Hynix";
            if (up.Contains("MICRON") || up.Contains("802C") || up.Contains("2C00")) return "Micron";
            if (up.Contains("KINGSTON") || up.Contains("0198") || up.Contains("9801")) return "Kingston";
            if (up.Contains("ADATA") || up.Contains("04CB") || up.Contains("CB04")) return "ADATA";
            if (up.Contains("CRUCIAL") || up.Contains("859B") || up.Contains("9B85")) return "Crucial";
            if (up.Contains("CORSAIR") || up.Contains("029E") || up.Contains("9E02")) return "Corsair";
            return raw;
        }

        private static string DecodeUshortAscii(Array arr)
        {
            if (arr == null) return "";
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < arr.Length; i++)
            {
                int ch = ToInt(arr.GetValue(i), 0);
                if (ch >= 32 && ch <= 126) sb.Append((char)ch);
            }
            return sb.ToString().Trim();
        }

        private static string MapMonitorManufacturer(string pnp)
        {
            switch ((pnp ?? "").ToUpperInvariant())
            {
                case "DEL": return "Dell";
                case "GSM": return "LG";
                case "SAM": return "Samsung";
                case "HWP": return "HP";
                case "LEN": return "Lenovo";
                case "AOC": return "AOC";
                case "ACR": return "Acer";
                case "BNQ": return "BenQ";
                case "PHL": return "Philips";
                case "AUS": return "ASUS";
                case "MSI": return "MSI";
                default: return pnp;
            }
        }

        private static string FormatWmiDate(object wmiObj)
        {
            if (wmiObj == null) return "N/D";
            try
            {
                DateTime dt = ManagementDateTimeConverter.ToDateTime(wmiObj.ToString());
                return dt.ToString("dd/MM/yyyy", CultureInfo.InvariantCulture);
            }
            catch { return "N/D"; }
        }

        private static string MapStorageBusType(int busType, int mediaType)
        {
            switch (busType)
            {
                case 17: return "NVMe";
                case 11: return "SATA";
                case 10: return "SAS";
                case 7: return "USB";
                case 8: return "RAID";
                case 3: return "ATA";
                case 9: return "iSCSI";
                default:
                    if (mediaType == 4) return "SSD";
                    if (mediaType == 3) return "HDD";
                    return "Interno";
            }
        }

        private static double ParseDoubleNode(XmlElement el)
        {
            if (el == null || string.IsNullOrEmpty(el.InnerText)) return 0.0;
            double v;
            return double.TryParse(el.InnerText.Trim(), NumberStyles.Any, CultureInfo.InvariantCulture, out v) ? v : 0.0;
        }

        private static int ParseIntNode(XmlElement el)
        {
            if (el == null || string.IsNullOrEmpty(el.InnerText)) return -1;
            int v;
            return int.TryParse(el.InnerText.Trim(), NumberStyles.Any, CultureInfo.InvariantCulture, out v) ? v : -1;
        }

        private static int ToInt(object val, int def)
        {
            if (val == null) return def;
            try { return Convert.ToInt32(val, CultureInfo.InvariantCulture); }
            catch { return def; }
        }

        private static double ToDouble(object val, double def)
        {
            if (val == null) return def;
            try { return Convert.ToDouble(val, CultureInfo.InvariantCulture); }
            catch { return def; }
        }

        private static int ClampInt(int val, int min, int max)
        {
            if (val < min) return min;
            if (val > max) return max;
            return val;
        }

        private static double ClampDouble(double val, double min, double max)
        {
            if (val < min) return min;
            if (val > max) return max;
            return val;
        }

        public void Dispose()
        {
            lock (_counterLock)
            {
                if (_pcCpuUtil != null) { _pcCpuUtil.Dispose(); _pcCpuUtil = null; }
                if (_pcCpuPerf != null) { _pcCpuPerf.Dispose(); _pcCpuPerf = null; }
                if (_pcCpuTime != null) { _pcCpuTime.Dispose(); _pcCpuTime = null; }
                if (_pcDiskRead != null) { _pcDiskRead.Dispose(); _pcDiskRead = null; }
                if (_pcDiskWrite != null) { _pcDiskWrite.Dispose(); _pcDiskWrite = null; }
                if (_pcDiskTime != null) { _pcDiskTime.Dispose(); _pcDiskTime = null; }
            }
            lock (_lhmLock)
            {
                if (_lhmComputer != null)
                {
                    try { _lhmComputer.GetType().GetMethod("Close").Invoke(_lhmComputer, null); } catch { }
                    _lhmComputer = null;
                }
            }
        }
    }
}
