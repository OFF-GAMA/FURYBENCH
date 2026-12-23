using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Management;
using System.Runtime.InteropServices;
using System.Security.Principal;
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

        private readonly object _counterLock = new object();
        private PerformanceCounter _pcCpu;
        private PerformanceCounter _pcDiskRead;
        private PerformanceCounter _pcDiskWrite;
        private PerformanceCounter _pcDiskTime;
        private volatile bool _countersReady;
        private volatile bool _countersFailed;
        private int _lastCpuPct;
        private DateTime _lastAcpiProbeUtc = DateTime.MinValue;
        private double _lastAcpiTempC = -1.0;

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
            catch
            {
                return false;
            }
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
            lock (_counterLock)
            {
                if (_countersReady || _countersFailed) return;
                try
                {
                    _pcCpu = TryCreateCounter("Processor", "% Processor Time", "_Total");
                    _pcDiskRead = TryCreateCounter("PhysicalDisk", "Disk Read Bytes/sec", "_Total");
                    _pcDiskWrite = TryCreateCounter("PhysicalDisk", "Disk Write Bytes/sec", "_Total");
                    _pcDiskTime = TryCreateCounter("PhysicalDisk", "% Disk Time", "_Total");

                    if (_pcCpu != null) _pcCpu.NextValue();
                    if (_pcDiskRead != null) _pcDiskRead.NextValue();
                    if (_pcDiskWrite != null) _pcDiskWrite.NextValue();
                    if (_pcDiskTime != null) _pcDiskTime.NextValue();

                    Thread.Sleep(250);

                    if (_pcCpu != null) _lastCpuPct = ClampInt((int)Math.Round(_pcCpu.NextValue()), 0, 100);
                    _countersReady = true;
                }
                catch
                {
                    _countersFailed = true;
                }
            }
        }

        private static PerformanceCounter TryCreateCounter(string category, string counter, string instance)
        {
            try
            {
                return new PerformanceCounter(category, counter, instance, true);
            }
            catch
            {
                return null;
            }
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
            bool isAdmin = IsAdministrator();
            string appMode = File.Exists(Path.Combine(_kitRoot, "Uninstall.exe")) ? "INSTALADO" : "PORTATIL";
            string osCaption = "Windows 10 / 11";
            double totalRamGb = 0.0;
            double freeRamGb = 0.0;
            int ramUsedPct = 0;

            try
            {
                MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
                mem.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref mem) && mem.ullTotalPhys > 0)
                {
                    totalRamGb = Math.Round(mem.ullTotalPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    freeRamGb = Math.Round(mem.ullAvailPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    ramUsedPct = ClampInt((int)mem.dwMemoryLoad, 0, 100);
                }
            }
            catch { }

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT Caption FROM Win32_OperatingSystem"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        object cap = mo["Caption"];
                        if (cap != null) osCaption = cap.ToString().Trim();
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
            int cpuLoad = _lastCpuPct;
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

            if (loadSamples.Count > 0)
            {
                double sum = 0.0;
                for (int i = 0; i < loadSamples.Count; i++) sum += loadSamples[i];
                cpuLoad = ClampInt((int)Math.Round(sum / loadSamples.Count), 0, 100);
            }

            string cpuStatus = "OPERACIONAL";
            string cpuStatusColor = "#22C55E";
            if (cpuLoad >= 85)
            {
                cpuStatus = string.Format("CARGA ELEVADA ({0}%)", cpuLoad);
                cpuStatusColor = "#EAB308";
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
            cpuObj["loadPct"] = cpuLoad;
            cpuObj["tempTxt"] = cpuTempTxt;
            cpuObj["status"] = cpuStatus;
            cpuObj["statusColor"] = cpuStatusColor;

            // 2. RAM
            int sticks = 0;
            int totalSlots = 0;
            int ramSpeedMhz = 0;
            string ramTopology = "Topologia nao identificada";
            string ramStatus = "SAUDAVEL";
            string ramStatusColor = "#22C55E";

            try
            {
                using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ConfiguredClockSpeed, Speed FROM Win32_PhysicalMemory"))
                {
                    foreach (ManagementObject mo in s.Get())
                    {
                        sticks++;
                        int ccs = ToInt(mo["ConfiguredClockSpeed"], 0);
                        int spd = ToInt(mo["Speed"], 0);
                        if (ccs > ramSpeedMhz) ramSpeedMhz = ccs;
                        else if (spd > ramSpeedMhz) ramSpeedMhz = spd;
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

            if (sticks == 1 && totalSlots >= 2)
            {
                ramTopology = string.Format("SINGLE-CHANNEL (1/{0} slots)", totalSlots);
                ramStatus = "ATENCAO (SINGLE-CHANNEL)";
                ramStatusColor = "#EAB308";
            }
            else if (sticks >= 2)
            {
                string slotsStr = totalSlots > 0 ? string.Format("{0}/{1}", sticks, totalSlots) : sticks.ToString(CultureInfo.InvariantCulture);
                ramTopology = string.Format("DUAL/MULTI-CHANNEL ({0} slots)", slotsStr);
            }
            else if (sticks == 1)
            {
                ramTopology = string.Format("1 modulo ({0} slot)", totalSlots > 0 ? totalSlots : 1);
            }

            if (totalRamGb > 0.0 && totalRamGb < 7.5)
            {
                ramStatus = "CAPACIDADE LIMITADA (<8 GB)";
                ramStatusColor = "#EF4444";
            }
            else if (ramUsedPct >= 85 && ramStatus == "SAUDAVEL")
            {
                ramStatus = string.Format("USO ELEVADO ({0}%)", ramUsedPct);
                ramStatusColor = "#EAB308";
            }

            Dictionary<string, object> ramObj = new Dictionary<string, object>();
            ramObj["totalGb"] = totalRamGb;
            ramObj["freeGb"] = freeRamGb;
            ramObj["usedPct"] = ramUsedPct;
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
            string diskStatusColor = "#22C55E";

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
                using (ManagementObjectSearcher s = new ManagementObjectSearcher(stScope, new ObjectQuery("SELECT FriendlyName, BusType, HealthStatus, MediaType, DeviceId FROM MSFT_PhysicalDisk")))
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
                            if (diskStatus == "SAUDAVEL")
                            {
                                diskStatus = "ATENCAO (SMART)";
                                diskStatusColor = "#EAB308";
                            }
                        }
                        else if (hs == 2)
                        {
                            diskSmartHealth = "CRITICO (UNHEALTHY)";
                            diskStatus = "CRITICO";
                            diskStatusColor = "#EF4444";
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
                diskStatusColor = "#EF4444";
            }
            else if (diskLifePct >= 0 && diskLifePct < 45 && diskStatus != "CRITICO")
            {
                diskStatus = string.Format("ATENCAO ({0}% VIDA)", diskLifePct);
                diskStatusColor = "#EAB308";
            }
            else if (diskUsedPct >= 90 && diskStatus == "SAUDAVEL")
            {
                diskStatus = string.Format("ESPACO CRITICO ({0}%)", diskUsedPct);
                diskStatusColor = "#EAB308";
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
            string batStatus = "OPERACIONAL (AC)";
            string batStatusColor = "#22C55E";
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
                        batStatusColor = "#22C55E";
                    }
                    else if (batHealthPct >= 60.0)
                    {
                        batStatus = "DESGASTE MODERADO";
                        batStatusColor = "#EAB308";
                    }
                    else if (batHealthPct >= 0.0)
                    {
                        batStatus = "SUBSTITUICAO RECOMENDADA";
                        batStatusColor = "#EF4444";
                    }
                    else
                    {
                        batStatus = batOnAc
                            ? string.Format("CARGA {0}% (AC)", batChargePct >= 0 ? batChargePct : 0)
                            : string.Format("EM BATERIA ({0}%)", batChargePct >= 0 ? batChargePct : 0);
                        batStatusColor = "#3B82F6";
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
                    batStatusColor = "#EAB308";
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
            result["version"] = "5.0";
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
            double diskMBs = 0.0;
            double diskPct = 0.0;

            if (_countersReady)
            {
                lock (_counterLock)
                {
                    try
                    {
                        if (_pcCpu != null)
                        {
                            cpuPct = Math.Round(Math.Max(0.0, Math.Min(100.0, (double)_pcCpu.NextValue())), 1);
                            _lastCpuPct = ClampInt((int)Math.Round(cpuPct), 0, 100);
                        }
                        double rd = _pcDiskRead != null ? Math.Max(0.0, (double)_pcDiskRead.NextValue()) : 0.0;
                        double wr = _pcDiskWrite != null ? Math.Max(0.0, (double)_pcDiskWrite.NextValue()) : 0.0;
                        diskMBs = Math.Round((rd + wr) / (1024.0 * 1024.0), 2);
                        if (_pcDiskTime != null)
                        {
                            diskPct = Math.Round(Math.Max(0.0, Math.Min(100.0, (double)_pcDiskTime.NextValue())), 1);
                        }
                    }
                    catch { }
                }
            }

            double ramPct = 0.0;
            double ramUsedGb = 0.0;
            double ramTotalGb = 0.0;
            try
            {
                MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
                mem.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
                if (GlobalMemoryStatusEx(ref mem) && mem.ullTotalPhys > 0)
                {
                    ramTotalGb = Math.Round(mem.ullTotalPhys / (1024.0 * 1024.0 * 1024.0), 1);
                    double availGb = mem.ullAvailPhys / (1024.0 * 1024.0 * 1024.0);
                    ramUsedGb = Math.Round(Math.Max(0.0, ramTotalGb - availGb), 1);
                    ramPct = Math.Round(((double)(mem.ullTotalPhys - mem.ullAvailPhys) / mem.ullTotalPhys) * 100.0, 1);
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

            Dictionary<string, object> res = new Dictionary<string, object>();
            res["ts"] = ts;
            res["cpuPct"] = cpuPct;
            res["ramPct"] = ramPct;
            res["ramUsedGb"] = ramUsedGb;
            res["ramTotalGb"] = ramTotalGb;
            res["diskMBs"] = diskMBs;
            res["diskPct"] = diskPct;
            res["tempC"] = tempC;
            res["tempSource"] = tempSource;
            res["batPct"] = batPct;
            res["batOnAc"] = batOnAc;
            res["job"] = runner != null ? runner.GetBriefStatus() : null;
            return res;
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
                using (Process p = Process.Start(psi))
                {
                    p.WaitForExit(3500);
                }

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
                            if (dc > 0 && fc > 0)
                            {
                                sumDes += dc;
                                sumFul += fc;
                            }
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

        public void Dispose()
        {
            lock (_counterLock)
            {
                if (_pcCpu != null) { _pcCpu.Dispose(); _pcCpu = null; }
                if (_pcDiskRead != null) { _pcDiskRead.Dispose(); _pcDiskRead = null; }
                if (_pcDiskWrite != null) { _pcDiskWrite.Dispose(); _pcDiskWrite = null; }
                if (_pcDiskTime != null) { _pcDiskTime.Dispose(); _pcDiskTime = null; }
            }
        }
    }
}
