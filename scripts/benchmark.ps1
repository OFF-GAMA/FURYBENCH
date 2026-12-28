param(
    [ValidateSet("Auto", "Notebook", "Desktop")]
    [string]$TipoEstacao = "Auto",
    [ValidateSet("Corporativo", "Pesado")]
    [string]$Modo = "Corporativo",
    [int]$DuracaoMinutos = 0,
    [switch]$Quick,
    [switch]$NoBrowser,
    [switch]$NoGui,
    [switch]$SemOtimizacao,
    [switch]$SemLimpeza,
    [switch]$SemAltoDesempenho,
    [switch]$SemNavegadorAbas,
    [switch]$SemFurMarkOficial,
    [switch]$SomenteUsuarioAtual,
    [string]$Patrimonio = "",
    [string]$Setor = "",
    [string]$Tecnico = "",
    [switch]$SomenteAuditoria,
    [string]$PastaCentral = "",
    [string]$WebhookUrl = "",
    [switch]$AlertarSempre,
    [switch]$PrepararTudo,
    [string]$UrlPesados = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Write-Info($msg) { Write-Host "  $msg" -ForegroundColor Gray }
function Write-Sec($msg)  { Write-Host "`n[$msg]" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "  [AVISO] $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "  [ERRO] $msg" -ForegroundColor Red }

function Fmt-Inv($val, $digits) {
    $fmt = "0"
    if ($digits -gt 0) { $fmt = "0." + ("0" * $digits) }
    return ([double]$val).ToString($fmt, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Clean-CsvField($s) {
    return (([string]$s) -replace ';', ',' -replace "`r|`n", ' ').Trim()
}

$ScriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($ScriptDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$KitRoot = Split-Path -Parent $ScriptDir
$ArqDir  = Join-Path $KitRoot "arquivos_pesados"
$ResDir  = Join-Path $KitRoot "resultados"
$CfgFile = ""
$AppDataCfg = Join-Path (Join-Path $env:APPDATA "FURYBENCH PRO") "furybench_config.json"
foreach ($candCfg in @((Join-Path $ScriptDir "furybench_config.json"), (Join-Path $KitRoot "furybench_config.json"), $AppDataCfg)) {
    if (Test-Path -LiteralPath $candCfg) { $CfgFile = $candCfg; break }
}

if ($CfgFile -and (Test-Path -LiteralPath $CfgFile)) {
    try {
        $cfgJson = Get-Content -Path $CfgFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfgJson) {
            if ([string]::IsNullOrWhiteSpace($Tecnico) -and $cfgJson.TecnicoPadrao) { $Tecnico = [string]$cfgJson.TecnicoPadrao }
            if ([string]::IsNullOrWhiteSpace($PastaCentral) -and $cfgJson.PastaCentral) { $PastaCentral = [string]$cfgJson.PastaCentral }
            if ([string]::IsNullOrWhiteSpace($WebhookUrl) -and $cfgJson.WebhookUrl) { $WebhookUrl = [string]$cfgJson.WebhookUrl }
            if ([string]::IsNullOrWhiteSpace($UrlPesados) -and $cfgJson.UrlPesados) { $UrlPesados = [string]$cfgJson.UrlPesados }
            if (-not $AlertarSempre -and $cfgJson.AlertarSempre -eq $true) { $AlertarSempre = $true }
        }
    } catch {
        Write-Warn "Configuracao '$CfgFile' ignorada (JSON invalido): $($_.Exception.Message)"
    }
}
$ModoExecucao = if ($SomenteAuditoria) { "Raio-X" } else { $Modo }

# Deteccao automatica de chassi (Notebook vs Desktop) e alimentacao AC/Bateria
$ChassiDetectado = "Nao identificado"
$ChassiSugerido = "Desktop"
$TemBateria = $false
$NaBateria = $false
$StatusBateria = "Alimentacao AC Direta (Desktop)"
try {
    $bats = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    if ($bats.Count -gt 0) {
        $TemBateria = $true
        $b0 = $bats[0]
        $pctBat = if ($b0.EstimatedChargeRemaining -ne $null) { "$($b0.EstimatedChargeRemaining)%" } else { "N/D" }
        $onAc = ($b0.BatteryStatus -in @(2, 6, 7, 8, 9))
        if ($onAc) {
            $StatusBateria = "Notebook na Tomada (AC) - Bateria $pctBat"
        } else {
            $NaBateria = $true
            $StatusBateria = "Notebook na Bateria (DC) - $pctBat"
        }
    }
} catch { }

try {
    $enc = @(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue)
    $codes = @()
    foreach ($e in $enc) { if ($e.ChassisTypes) { $codes += $e.ChassisTypes } }
    $laptopCodes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $desktopCodes = @(3, 4, 5, 6, 7, 13, 15, 16, 17, 24, 35)
    $isLap = ($codes | Where-Object { $_ -in $laptopCodes }).Count -gt 0
    $isDesk = ($codes | Where-Object { $_ -in $desktopCodes }).Count -gt 0
    if ($isLap -or $TemBateria) {
        $ChassiSugerido = "Notebook"
        $ChassiDetectado = "Notebook / Portatil"
    } elseif ($isDesk) {
        $ChassiSugerido = "Desktop"
        $ChassiDetectado = "Desktop / Torre / All-in-One"
    } elseif ($codes.Count -gt 0) {
        $ChassiDetectado = "Chassi Codigo $($codes -join ',')"
    }
} catch {
    if ($TemBateria) {
        $ChassiSugerido = "Notebook"
        $ChassiDetectado = "Notebook (Bateria detectada)"
    }
}

if ($TipoEstacao -eq "Auto") {
    $TipoEstacao = $ChassiSugerido
}
if ($DuracaoMinutos -le 0) {
    if ($Modo -eq "Pesado") {
        $DuracaoMinutos = if ($TipoEstacao -eq "Desktop") { 15 } else { 12 }
    } else {
        $DuracaoMinutos = 6
    }
}
if ($DuracaoMinutos -lt 1) { $DuracaoMinutos = 1 }
$BenchStartTime = Get-Date

try { Clear-Host } catch { }
Write-Host "============================================================================" -ForegroundColor Cyan
if ($SomenteAuditoria) {
    Write-Host ("  FURYBENCH PRO | {0} | MODO RAIO-X (~5 SEGUNDOS)" -f $TipoEstacao.ToUpper()) -ForegroundColor White
} else {
    Write-Host ("  FURYBENCH PRO | {0} | MODO {1} (~{2} MIN)" -f $TipoEstacao.ToUpper(), $Modo.ToUpper(), $DuracaoMinutos) -ForegroundColor White
}
Write-Host "============================================================================" -ForegroundColor Cyan
Write-Info ("Pasta do Kit : " + $KitRoot)
Write-Info ("Estacao      : $TipoEstacao (Detectado: $ChassiDetectado | $StatusBateria)")
Write-Info ("Modo Ativo   : $ModoExecucao")
if (-not [string]::IsNullOrWhiteSpace($Patrimonio) -or -not [string]::IsNullOrWhiteSpace($Setor) -or -not [string]::IsNullOrWhiteSpace($Tecnico)) {
    Write-Info ("Ativo TI     : Patrimonio=$($Patrimonio) | Setor=$($Setor) | Tecnico=$($Tecnico)")
}
if ($NaBateria -and -not $SomenteAuditoria) { Write-Warn "Notebook conectado na BATERIA! Plugue o carregador na tomada para evitar corte de potencia." }
if ($Quick -and -not $SomenteAuditoria) { Write-Warn "Modo -Quick ativado (bateria calibrada acelerada + estresse reduzido para validacao rapida)." }

# Detecta origem (disco local, pendrive ou rede)
$OrigemKit = "Disco Local"
try {
    if ($KitRoot.StartsWith("\\")) {
        $OrigemKit = "Rede (UNC)"
        Write-Warn "Kit rodando pela REDE. Testes de disco usarao o disco interno (%TEMP%)."
    } else {
        $rootDrive = [System.IO.Path]::GetPathRoot($KitRoot)
        $di = New-Object System.IO.DriveInfo($rootDrive)
        if ($di.DriveType -eq [System.IO.DriveType]::Removable) {
            $OrigemKit = "Pendrive / Removivel ($rootDrive)"
            Write-Warn "Kit rodando de PENDRIVE ($rootDrive). Testes de disco usarao o disco interno (%TEMP%)."
        } elseif ($di.DriveType -eq [System.IO.DriveType]::Network) {
            $OrigemKit = "Unidade de Rede ($rootDrive)"
            Write-Warn "Kit rodando de REDE ($rootDrive). Testes de disco usarao o disco interno (%TEMP%)."
        } else {
            $OrigemKit = "Disco Local ($rootDrive)"
        }
    }
} catch { }

# =============================================================================
# MOTOR PRINCIPAL EM C# 5 (.NET Framework 4.x / PowerShell 5.1)
# =============================================================================
$coreCsharp = @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

namespace KitBench
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public class MEMORYSTATUSEX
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
        public MEMORYSTATUSEX()
        {
            this.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        }
    }

    public class CpuSingleResult
    {
        public double ElapsedSeconds;
        public double Score;
        public long Checksum;
    }

    public class CpuMultiResult
    {
        public double Pass1Seconds;
        public double Pass2Seconds;
        public double TotalSeconds;
        public double Score;
        public double ThrottlingPct;
    }

    public class RaytraceResult
    {
        public int Width;
        public int Height;
        public double ElapsedSeconds;
        public double MegaRaysPerSec;
        public double Score;
    }

    public class ImageFilterResult
    {
        public int Width;
        public int Height;
        public double ElapsedSeconds;
        public double MegaPixelsPerSec;
        public double Score;
    }

    public class CryptoCompressResult
    {
        public int DataMB;
        public double AesMBs;
        public double Sha256MBs;
        public double GzipMBs;
    }

    public class ErpSortResult
    {
        public int ItemCount;
        public double ElapsedSeconds;
        public double Score;
        public long Checksum;
    }

    public class RamResult
    {
        public int BufferMB;
        public double WriteGBs;
        public double ReadGBs;
        public double CopyGBs;
        public double LatencyNs;
    }

    public class DiskResult
    {
        public bool UsedUnbuffered;
        public int SeqSizeMB;
        public double SeqWriteMBs;
        public double SeqReadMBs;
        public double RandReadIOPS;
        public double RandReadMBs;
        public double RandWriteIOPS;
        public double RandWriteMBs;
        public double RandReadQd8IOPS;
        public double RandWriteQd8IOPS;
        public double MixedDbIOPS;
        public int SmallFilesCount;
        public double SmallFilesSeconds;
        public double SmallFilesPerSec;
    }

    public class KitFileBenchResult
    {
        public long CsvLines;
        public double CsvSeconds;
        public double CsvMBs;
        public double CsvTotalSum;
        public long JsonlLines;
        public long JsonlErrors500;
        public double JsonlSeconds;
        public double JsonlMBs;
        public int ZipEntries;
        public double ZipExtractSeconds;
        public double ZipCleanSeconds;
        public double ZipCompressMBs;
        public double VideoSizeMB;
        public double VideoReadSeconds;
        public double VideoReadMBs;
        public double TifSizeMB;
        public double TifReadSeconds;
        public double TifReadMBs;
    }

    public class StressSample
    {
        public double ElapsedSec;
        public int LoadPct;
        public double CpuPct;
        public double RamPct;
        public double RamFreeMB;
        public double ThroughputOpsPerSec;
        public double NormThroughputPct;
        public double MaxJitterMs;
        public double AvgJitterMs;
        public double DiskOpMs;
        public double GpuFps;
        public int GpuLevel;
        public string ActionNote;
    }

    public class StressSummary
    {
        public double DurationSec;
        public double AvgLoadPct;
        public int MinLoadPct;
        public double PeakOpsPerSec;
        public double EndOpsPerSec;
        public double ThermalStabilityPct;
        public int ReductionsCount;
        public int RecoveriesCount;
        public double PeakRamMB;
        public double MaxRamPct;
        public double WorstJitterMs;
        public double MaxDiskOpMs;
        public bool GpuStressEnabled;
        public double AvgGpuFps;
        public int MaxGpuLevel;
        public int GpuReductions;
        public List<string> Bottlenecks;
        public List<StressSample> Samples;
        public List<string> Events;

        public StressSummary()
        {
            Bottlenecks = new List<string>();
            Samples = new List<StressSample>();
            Events = new List<string>();
        }
    }

    public class GlProbeInfo
    {
        public bool Success;
        public string Vendor;
        public string Renderer;
        public string GlVersion;
        public bool HasShaders;
        public string Notes;
    }

    public class FurGlSample
    {
        public double ElapsedSec;
        public double Fps;
        public double FrameMs;
        public int ShaderLevel;
    }

    public class FurGlResult
    {
        public bool Success;
        public string Vendor;
        public string Renderer;
        public string GlVersion;
        public int Width;
        public int Height;
        public double DurationSec;
        public double AvgFps;
        public double MinFps;
        public double MaxFps;
        public double P1LowFps;
        public double AvgFrameMs;
        public int MaxLevel;
        public double AvgLevel;
        public int Reductions;
        public double GpuThermalStabilityPct;
        public double FurScore;
        public string Notes;
        public List<FurGlSample> Samples;

        public FurGlResult()
        {
            Samples = new List<FurGlSample>();
        }
    }

    public class CleanupCategoryResult
    {
        public string Name;
        public long FilesRemoved;
        public long BytesFreed;
        public long SkippedLocked;
    }

    public class CleanupUserResult
    {
        public string UserName;
        public bool IsCurrentUser;
        public bool AccessGranted;
        public long FilesRemoved;
        public double MBFreed;
        public long SkippedLocked;
        public string StatusNote;
    }

    public class CleanupSummary
    {
        public long TotalFilesRemoved;
        public double TotalMBFreed;
        public long TotalSkipped;
        public int ProfilesScanned;
        public int ProfilesCleaned;
        public int ProfilesDenied;
        public List<CleanupCategoryResult> Categories;
        public List<CleanupUserResult> UserProfiles;

        public CleanupSummary()
        {
            Categories = new List<CleanupCategoryResult>();
            UserProfiles = new List<CleanupUserResult>();
        }
    }

    public class CorporateBenchResult
    {
        public int SimulatedTabs;
        public int DurationSeconds;
        public long TotalOps;
        public double OpsPerSec;
        public double AvgJitterMs;
        public double P95JitterMs;
        public double MaxJitterMs;
        public double PeakRamPct;
        public double FluidityScore;
        public string Summary;
    }

    public static class Runner
    {
        private const uint GENERIC_READ = 0x80000000u;
        private const uint GENERIC_WRITE = 0x40000000u;
        private const uint FILE_SHARE_RW = 0x00000003u;
        private const uint CREATE_ALWAYS = 2u;
        private const uint OPEN_EXISTING = 3u;
        private const uint FILE_FLAG_NO_BUFFERING = 0x20000000u;
        private const uint FILE_FLAG_WRITE_THROUGH = 0x80000000u;
        private const uint FILE_FLAG_RANDOM_ACCESS = 0x10000000u;
        private const uint MEM_COMMIT = 0x1000u;
        private const uint MEM_RESERVE = 0x2000u;
        private const uint MEM_RELEASE = 0x8000u;
        private const uint PAGE_READWRITE = 0x04u;

        [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GlobalMemoryStatusEx([In, Out] MEMORYSTATUSEX lpBuffer);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        public static extern bool GetSystemTimes(out long lpIdleTime, out long lpKernelTime, out long lpUserTime);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern SafeFileHandle CreateFileW(
            string lpFileName,
            uint dwDesiredAccess,
            uint dwShareMode,
            IntPtr lpSecurityAttributes,
            uint dwCreationDisposition,
            uint dwFlagsAndAttributes,
            IntPtr hTemplateFile);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool WriteFile(
            SafeFileHandle hFile,
            IntPtr lpBuffer,
            uint nNumberOfBytesToWrite,
            out uint lpNumberOfBytesWritten,
            IntPtr lpOverlapped);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool ReadFile(
            SafeFileHandle hFile,
            IntPtr lpBuffer,
            uint nNumberOfBytesToRead,
            out uint lpNumberOfBytesRead,
            IntPtr lpOverlapped);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool SetFilePointerEx(
            SafeFileHandle hFile,
            long liDistanceToMove,
            out long lpNewFilePointer,
            uint dwMoveMethod);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern IntPtr VirtualAlloc(
            IntPtr lpAddress,
            UIntPtr dwSize,
            uint flAllocationType,
            uint flProtect);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool VirtualFree(
            IntPtr lpAddress,
            UIntPtr dwSize,
            uint dwFreeType);

        [DllImport("powrprof.dll", EntryPoint = "PowerSetActiveOverlayScheme")]
        private static extern uint PowerSetActiveOverlayScheme(ref Guid OverlaySchemeGuid);

        public static bool TrySetBestPerformanceOverlay()
        {
            try
            {
                Guid bestPerf = new Guid("ded574b5-45a0-4f42-8737-46345c09c238");
                return PowerSetActiveOverlayScheme(ref bestPerf) == 0u;
            }
            catch
            {
                return false;
            }
        }

        public static void CleanDirectorySafe(string rootPath, string excludePrefix, out long filesRemoved, out long bytesFreed, out long skipped)
        {
            filesRemoved = 0;
            bytesFreed = 0;
            skipped = 0;
            if (string.IsNullOrEmpty(rootPath) || !Directory.Exists(rootPath)) return;
            try
            {
                if ((File.GetAttributes(rootPath) & FileAttributes.ReparsePoint) != 0) return;
            }
            catch
            {
                return;
            }

            Stack<string> stack = new Stack<string>();
            List<string> dirsToPrune = new List<string>();
            stack.Push(rootPath);

            while (stack.Count > 0)
            {
                string dir = stack.Pop();
                string[] files = null;
                try { files = Directory.GetFiles(dir); } catch { files = null; }
                if (files != null)
                {
                    for (int i = 0; i < files.Length; i++)
                    {
                        string f = files[i];
                        string fname = Path.GetFileName(f);
                        if (!string.IsNullOrEmpty(excludePrefix) && fname.StartsWith(excludePrefix, StringComparison.OrdinalIgnoreCase))
                        {
                            continue;
                        }
                        try
                        {
                            long flen = (new FileInfo(f)).Length;
                            File.Delete(f);
                            filesRemoved++;
                            bytesFreed += flen;
                        }
                        catch
                        {
                            skipped++;
                        }
                    }
                }

                string[] subdirs = null;
                try { subdirs = Directory.GetDirectories(dir); } catch { subdirs = null; }
                if (subdirs != null)
                {
                    for (int i = 0; i < subdirs.Length; i++)
                    {
                        string sub = subdirs[i];
                        string sname = Path.GetFileName(sub);
                        if (!string.IsNullOrEmpty(excludePrefix) && sname.StartsWith(excludePrefix, StringComparison.OrdinalIgnoreCase))
                        {
                            continue;
                        }
                        try
                        {
                            if ((File.GetAttributes(sub) & FileAttributes.ReparsePoint) != 0) continue;
                            stack.Push(sub);
                            dirsToPrune.Add(sub);
                        }
                        catch { }
                    }
                }
            }

            for (int i = dirsToPrune.Count - 1; i >= 0; i--)
            {
                try { Directory.Delete(dirsToPrune[i], false); } catch { }
            }
        }

        private static void AddChromiumProfilesCaches(string userDataDir, List<string> targetList)
        {
            if (string.IsNullOrEmpty(userDataDir) || !Directory.Exists(userDataDir)) return;
            string[] subdirs = null;
            try { subdirs = Directory.GetDirectories(userDataDir); } catch { return; }
            string[] cacheSubpaths = new string[] {
                @"Cache\Cache_Data",
                "Code Cache",
                "GPUCache",
                "GrShaderCache",
                "DawnGraphiteCache",
                "DawnWebGPUCache"
            };
            for (int i = 0; i < subdirs.Length; i++)
            {
                string profDir = subdirs[i];
                try
                {
                    if ((File.GetAttributes(profDir) & FileAttributes.ReparsePoint) != 0) continue;
                    string pname = Path.GetFileName(profDir);
                    if (string.Equals(pname, "Default", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(pname, "Guest Profile", StringComparison.OrdinalIgnoreCase) ||
                        pname.StartsWith("Profile ", StringComparison.OrdinalIgnoreCase))
                    {
                        for (int k = 0; k < cacheSubpaths.Length; k++)
                        {
                            targetList.Add(Path.Combine(profDir, cacheSubpaths[k]));
                        }
                    }
                }
                catch { }
            }
        }

        private static void AddFirefoxProfilesCaches(string profilesRoot, List<string> targetList)
        {
            if (string.IsNullOrEmpty(profilesRoot) || !Directory.Exists(profilesRoot)) return;
            string[] subdirs = null;
            try { subdirs = Directory.GetDirectories(profilesRoot); } catch { return; }
            for (int i = 0; i < subdirs.Length; i++)
            {
                string profDir = subdirs[i];
                try
                {
                    if ((File.GetAttributes(profDir) & FileAttributes.ReparsePoint) != 0) continue;
                    targetList.Add(Path.Combine(profDir, @"cache2\entries"));
                    targetList.Add(Path.Combine(profDir, "startupCache"));
                }
                catch { }
            }
        }

        public static CleanupSummary RunSafeCleanup(string userTemp, string localAppData, string winTemp, string programData)
        {
            string curProfile = "";
            string usersRoot = "";
            try
            {
                if (!string.IsNullOrEmpty(localAppData))
                {
                    DirectoryInfo diAppData = Directory.GetParent(localAppData.TrimEnd('\\'));
                    if (diAppData != null && diAppData.Parent != null)
                    {
                        curProfile = diAppData.Parent.FullName;
                        if (diAppData.Parent.Parent != null) usersRoot = diAppData.Parent.Parent.FullName;
                    }
                }
            }
            catch { }
            return RunSafeCleanup(userTemp, localAppData, winTemp, programData, usersRoot, curProfile, true);
        }

        public static CleanupSummary RunSafeCleanup(
            string userTemp,
            string localAppData,
            string winTemp,
            string programData,
            string usersRootDir,
            string currentUserProfileDir,
            bool includeAllUsers)
        {
            CleanupSummary sum = new CleanupSummary();
            string[] catNames = new string[] {
                "Temp dos Usuarios (AppData\\Local\\Temp)",
                "Cache de Navegadores (Edge/Chrome/Brave/Opera/Firefox)",
                "Cache Teams, DirectX Shader e IE",
                "Crash Dumps e Relatorios WER (Usuarios + Sistema)",
                "Temp do Windows e Windows Update (Sistema)"
            };
            CleanupCategoryResult[] cats = new CleanupCategoryResult[catNames.Length];
            for (int c = 0; c < catNames.Length; c++)
            {
                cats[c] = new CleanupCategoryResult();
                cats[c].Name = catNames[c];
                sum.Categories.Add(cats[c]);
            }

            List<string> profilePaths = new List<string>();
            List<bool> profileIsCurrent = new List<bool>();
            HashSet<string> seenProfiles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            if (!string.IsNullOrEmpty(currentUserProfileDir) && Directory.Exists(currentUserProfileDir))
            {
                string normCur = Path.GetFullPath(currentUserProfileDir.TrimEnd('\\'));
                seenProfiles.Add(normCur);
                profilePaths.Add(normCur);
                profileIsCurrent.Add(true);
            }

            if (includeAllUsers && !string.IsNullOrEmpty(usersRootDir) && Directory.Exists(usersRootDir))
            {
                HashSet<string> skipNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase) {
                    "Default", "Default User", "Public", "All Users", "DefaultAppPool",
                    "Todos os Usu\u00E1rios", "Usu\u00E1rio Padr\u00E3o", "Todos os Usuarios", "Usuario Padrao",
                    "CodexSandboxOffline", "CodexSandboxOnline"
                };
                string[] allUserDirs = null;
                try { allUserDirs = Directory.GetDirectories(usersRootDir); } catch { allUserDirs = null; }
                if (allUserDirs != null)
                {
                    for (int i = 0; i < allUserDirs.Length; i++)
                    {
                        string uDir = allUserDirs[i];
                        try
                        {
                            if ((File.GetAttributes(uDir) & FileAttributes.ReparsePoint) != 0) continue;
                            string uName = Path.GetFileName(uDir);
                            if (skipNames.Contains(uName)) continue;
                            string normU = Path.GetFullPath(uDir.TrimEnd('\\'));
                            if (seenProfiles.Add(normU))
                            {
                                profilePaths.Add(normU);
                                profileIsCurrent.Add(false);
                            }
                        }
                        catch { }
                    }
                }
            }

            HashSet<string> visitedTargetDirs = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

            for (int u = 0; u < profilePaths.Count; u++)
            {
                string profDir = profilePaths[u];
                bool isCur = profileIsCurrent[u];
                sum.ProfilesScanned++;

                CleanupUserResult uRes = new CleanupUserResult();
                uRes.UserName = Path.GetFileName(profDir);
                uRes.IsCurrentUser = isCur;

                string profLocal = isCur && !string.IsNullOrEmpty(localAppData) ? localAppData : Path.Combine(profDir, @"AppData\Local");
                string profRoaming = Path.Combine(profDir, @"AppData\Roaming");

                bool canAccess = false;
                try
                {
                    if (Directory.Exists(profLocal))
                    {
                        Directory.GetDirectories(profLocal);
                        canAccess = true;
                    }
                    else if (Directory.Exists(profDir))
                    {
                        Directory.GetDirectories(profDir);
                        canAccess = true;
                    }
                }
                catch (UnauthorizedAccessException) { canAccess = false; }
                catch (System.Security.SecurityException) { canAccess = false; }
                catch { canAccess = false; }

                if (!canAccess)
                {
                    uRes.AccessGranted = false;
                    uRes.StatusNote = "Acesso negado (execute como Administrador para limpar este perfil)";
                    sum.ProfilesDenied++;
                    sum.UserProfiles.Add(uRes);
                    continue;
                }

                uRes.AccessGranted = true;
                sum.ProfilesCleaned++;

                List<string>[] userCatDirs = new List<string>[4];
                for (int c = 0; c < 4; c++) userCatDirs[c] = new List<string>();

                // Categoria 0: Temp do perfil
                if (isCur && !string.IsNullOrEmpty(userTemp)) userCatDirs[0].Add(userTemp);
                userCatDirs[0].Add(Path.Combine(profLocal, "Temp"));

                // Categoria 1: Navegadores (todos perfis Edge, Chrome, Brave, Opera, Firefox)
                AddChromiumProfilesCaches(Path.Combine(profLocal, @"Microsoft\Edge\User Data"), userCatDirs[1]);
                AddChromiumProfilesCaches(Path.Combine(profLocal, @"Google\Chrome\User Data"), userCatDirs[1]);
                AddChromiumProfilesCaches(Path.Combine(profLocal, @"BraveSoftware\Brave-Browser\User Data"), userCatDirs[1]);
                string operaBase = Path.Combine(profRoaming, @"Opera Software\Opera Stable");
                userCatDirs[1].Add(Path.Combine(operaBase, @"Cache\Cache_Data"));
                userCatDirs[1].Add(Path.Combine(operaBase, "Code Cache"));
                userCatDirs[1].Add(Path.Combine(operaBase, "GPUCache"));
                AddFirefoxProfilesCaches(Path.Combine(profLocal, @"Mozilla\Firefox\Profiles"), userCatDirs[1]);

                // Categoria 2: Teams, DirectX e IE
                userCatDirs[2].Add(Path.Combine(profRoaming, @"Microsoft\Teams\Cache"));
                userCatDirs[2].Add(Path.Combine(profRoaming, @"Microsoft\Teams\Code Cache"));
                userCatDirs[2].Add(Path.Combine(profRoaming, @"Microsoft\Teams\GPUCache"));
                string newTeamsWv2 = Path.Combine(profLocal, @"Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\EBWebView\WV2Profile_tfw");
                userCatDirs[2].Add(Path.Combine(newTeamsWv2, @"Cache\Cache_Data"));
                userCatDirs[2].Add(Path.Combine(newTeamsWv2, "Code Cache"));
                userCatDirs[2].Add(Path.Combine(newTeamsWv2, "GPUCache"));
                userCatDirs[2].Add(Path.Combine(profLocal, "D3DSCache"));
                userCatDirs[2].Add(Path.Combine(profLocal, @"Microsoft\Windows\INetCache\IE"));

                // Categoria 3: CrashDumps e WER do usuario
                userCatDirs[3].Add(Path.Combine(profLocal, "CrashDumps"));
                userCatDirs[3].Add(Path.Combine(profLocal, @"Microsoft\Windows\WER\ReportArchive"));
                userCatDirs[3].Add(Path.Combine(profLocal, @"Microsoft\Windows\WER\ReportQueue"));

                long uBytes = 0;
                for (int c = 0; c < 4; c++)
                {
                    string exPrefix = (c == 0) ? "KitTesteMaquinas_Bench_" : "";
                    for (int p = 0; p < userCatDirs[c].Count; p++)
                    {
                        string tDir = userCatDirs[c][p];
                        if (string.IsNullOrEmpty(tDir)) continue;
                        string normTarget = "";
                        try { normTarget = Path.GetFullPath(tDir.TrimEnd('\\')); } catch { normTarget = tDir; }
                        if (!visitedTargetDirs.Add(normTarget)) continue;

                        long fr, bf, sk;
                        CleanDirectorySafe(normTarget, exPrefix, out fr, out bf, out sk);
                        cats[c].FilesRemoved += fr;
                        cats[c].BytesFreed += bf;
                        cats[c].SkippedLocked += sk;
                        uRes.FilesRemoved += fr;
                        uBytes += bf;
                        uRes.SkippedLocked += sk;
                    }
                }

                uRes.MBFreed = Math.Round(uBytes / (1024.0 * 1024.0), 2);
                uRes.StatusNote = isCur ? "Perfil atual limpo" : "Outro usuario limpo";
                sum.UserProfiles.Add(uRes);
            }

            // Caches de sistema (uma unica vez)
            if (!string.IsNullOrEmpty(programData))
            {
                string[] sysWer = new string[] {
                    Path.Combine(programData, @"Microsoft\Windows\WER\ReportArchive"),
                    Path.Combine(programData, @"Microsoft\Windows\WER\ReportQueue")
                };
                for (int i = 0; i < sysWer.Length; i++)
                {
                    long fr, bf, sk;
                    CleanDirectorySafe(sysWer[i], "", out fr, out bf, out sk);
                    cats[3].FilesRemoved += fr;
                    cats[3].BytesFreed += bf;
                    cats[3].SkippedLocked += sk;
                }
            }

            string[] sysPaths = new string[] {
                winTemp,
                @"C:\Windows\SoftwareDistribution\Download"
            };
            for (int i = 0; i < sysPaths.Length; i++)
            {
                long fr, bf, sk;
                CleanDirectorySafe(sysPaths[i], "", out fr, out bf, out sk);
                cats[4].FilesRemoved += fr;
                cats[4].BytesFreed += bf;
                cats[4].SkippedLocked += sk;
            }

            long totalBytes = 0;
            for (int c = 0; c < cats.Length; c++)
            {
                sum.TotalFilesRemoved += cats[c].FilesRemoved;
                totalBytes += cats[c].BytesFreed;
                sum.TotalSkipped += cats[c].SkippedLocked;
            }
            sum.TotalMBFreed = Math.Round(totalBytes / (1024.0 * 1024.0), 2);
            return sum;
        }

        public static long[] GetMemoryBytes()
        {
            MEMORYSTATUSEX mem = new MEMORYSTATUSEX();
            if (GlobalMemoryStatusEx(mem))
            {
                return new long[] { (long)mem.ullTotalPhys, (long)mem.ullAvailPhys, (long)mem.dwMemoryLoad };
            }
            return new long[] { 0, 0, 0 };
        }

        public static long[] GetCpuSystemTimes()
        {
            long idle, kernel, user;
            if (GetSystemTimes(out idle, out kernel, out user))
            {
                return new long[] { idle, kernel, user };
            }
            return new long[] { 0, 0, 0 };
        }

        private static double MatrixWork(int n, int seed)
        {
            double[] a = new double[n * n];
            double[] b = new double[n * n];
            double[] c = new double[n * n];
            for (int i = 0; i < n * n; i++)
            {
                a[i] = ((i + seed) % 97) * 0.013 + 0.1;
                b[i] = ((i * 3 + seed) % 89) * 0.017 + 0.2;
            }
            for (int i = 0; i < n; i++)
            {
                int row = i * n;
                for (int k = 0; k < n; k++)
                {
                    double aik = a[row + k];
                    int bk = k * n;
                    for (int j = 0; j < n; j++)
                    {
                        c[row + j] += aik * b[bk + j];
                    }
                }
            }
            double sum = 0;
            for (int i = 0; i < n * n; i += 7) sum += c[i];
            return sum;
        }

        private static long DoCpuWorkUnit(int seed, int sieveLimit, int mathLoops, int hashBlocks, int matrixN)
        {
            bool[] composite = new bool[sieveLimit + 1];
            int primes = 0;
            int limitSqrt = (int)Math.Sqrt(sieveLimit);
            for (int p = 2; p <= limitSqrt; p++)
            {
                if (!composite[p])
                {
                    for (int m = p * p; m <= sieveLimit; m += p) composite[m] = true;
                }
            }
            for (int i = 2; i <= sieveLimit; i++)
            {
                if (!composite[i]) primes++;
            }

            double acc = 0.12345 + seed * 0.001;
            for (int i = 1; i <= mathLoops; i++)
            {
                acc += Math.Sin(i * 0.0013 + acc * 0.0001) * Math.Cos(i * 0.0007);
                if (acc > 1000.0 || acc < -1000.0) acc *= 0.1;
            }

            double mat = matrixN > 0 ? MatrixWork(matrixN, seed) : 0.0;

            byte[] block = new byte[4096];
            for (int i = 0; i < block.Length; i++) block[i] = (byte)((i * 31 + seed) & 0xFF);
            long hashAcc = 0;
            using (SHA256 sha = SHA256.Create())
            {
                for (int b = 0; b < hashBlocks; b++)
                {
                    block[0] = (byte)(b & 0xFF);
                    byte[] h = sha.ComputeHash(block);
                    hashAcc += h[0] + (h[1] << 8);
                }
            }

            return primes + (long)(acc * 100.0) + (long)(mat * 0.01) + hashAcc;
        }

        public static CpuSingleResult RunCpuSingle(int iterations)
        {
            DoCpuWorkUnit(0, 20000, 10000, 20, 32);

            long sum = 0;
            Stopwatch sw = Stopwatch.StartNew();
            for (int i = 0; i < iterations; i++)
            {
                sum += DoCpuWorkUnit(i + 1, 200000, 900000, 280, 96);
            }
            sw.Stop();

            CpuSingleResult res = new CpuSingleResult();
            res.ElapsedSeconds = Math.Max(0.001, sw.Elapsed.TotalSeconds);
            res.Score = Math.Round((iterations * 165.0) / res.ElapsedSeconds, 0);
            res.Checksum = sum;
            return res;
        }

        public static CpuMultiResult RunCpuMulti(int unitsPerPass)
        {
            long[] partials = new long[unitsPerPass];
            Parallel.For(0, Math.Min(unitsPerPass, Environment.ProcessorCount), i =>
            {
                DoCpuWorkUnit(i, 10000, 5000, 10, 32);
            });

            Stopwatch sw1 = Stopwatch.StartNew();
            Parallel.For(0, unitsPerPass, i =>
            {
                partials[i] = DoCpuWorkUnit(i + 100, 180000, 800000, 240, 112);
            });
            sw1.Stop();

            Stopwatch sw2 = Stopwatch.StartNew();
            Parallel.For(0, unitsPerPass, i =>
            {
                partials[i] += DoCpuWorkUnit(i + 200, 180000, 800000, 240, 112);
            });
            sw2.Stop();

            double p1 = Math.Max(0.001, sw1.Elapsed.TotalSeconds);
            double p2 = Math.Max(0.001, sw2.Elapsed.TotalSeconds);
            double tot = p1 + p2;

            CpuMultiResult res = new CpuMultiResult();
            res.Pass1Seconds = Math.Round(p1, 2);
            res.Pass2Seconds = Math.Round(p2, 2);
            res.TotalSeconds = Math.Round(tot, 2);
            res.ThrottlingPct = Math.Round(((p2 - p1) / p1) * 100.0, 1);
            res.Score = Math.Round((unitsPerPass * 2.0 * 95.0) / tot, 0);
            return res;
        }

        // Raytracer 3D multi-thread em CPU (esferas reflexivas + sombras + plano xadrez)
        public static RaytraceResult RunRaytraceBench(int width, int height, int passes)
        {
            double[] sx = new double[] { 0.0, -2.1, 2.1, -1.0, 1.3, 0.0 };
            double[] sy = new double[] { 0.6, 0.2, 0.4, -0.25, -0.1, 2.2 };
            double[] sz = new double[] { -6.0, -7.2, -6.8, -4.8, -5.2, -8.5 };
            double[] sr = new double[] { 1.1, 0.85, 0.95, 0.45, 0.55, 1.35 };
            double[] cr = new double[] { 0.9, 0.2, 0.2, 0.9, 0.3, 0.9 };
            double[] cg = new double[] { 0.3, 0.7, 0.5, 0.8, 0.3, 0.9 };
            double[] cb = new double[] { 0.2, 0.9, 0.3, 0.2, 0.95, 0.95 };

            double[] rowSums = new double[height];
            long totalRays = 0;

            Stopwatch sw = Stopwatch.StartNew();
            for (int pass = 0; pass < passes; pass++)
            {
                double camShift = pass * 0.03;
                Parallel.For(0, height, y =>
                {
                    double lineAcc = 0;
                    double aspect = (double)width / (double)height;
                    for (int x = 0; x < width; x++)
                    {
                        for (int syy = 0; syy < 2; syy++)
                        {
                            for (int sxx = 0; sxx < 2; sxx++)
                            {
                                double u = ((x + (sxx + 0.5) * 0.5) / width * 2.0 - 1.0) * aspect;
                                double v = 1.0 - (y + (syy + 0.5) * 0.5) / height * 2.0;

                                double ox = camShift, oy = 0.8, oz = 0.0;
                                double dx = u, dy = v - 0.12, dz = -1.6;
                                double dLen = Math.Sqrt(dx * dx + dy * dy + dz * dz);
                                dx /= dLen; dy /= dLen; dz /= dLen;

                                double weight = 1.0;
                                double rCol = 0, gCol = 0, bCol = 0;

                                for (int depth = 0; depth < 3; depth++)
                                {
                                    double bestT = 1e9;
                                    int hitIdx = -1;

                                    for (int s = 0; s < 6; s++)
                                    {
                                        double ocx = ox - sx[s];
                                        double ocy = oy - sy[s];
                                        double ocz = oz - sz[s];
                                        double bDot = ocx * dx + ocy * dy + ocz * dz;
                                        double cVal = ocx * ocx + ocy * ocy + ocz * ocz - sr[s] * sr[s];
                                        double disc = bDot * bDot - cVal;
                                        if (disc > 0)
                                        {
                                            double t = -bDot - Math.Sqrt(disc);
                                            if (t > 0.001 && t < bestT)
                                            {
                                                bestT = t;
                                                hitIdx = s;
                                            }
                                        }
                                    }

                                    if (dy < -0.0001)
                                    {
                                        double tPlane = (-0.8 - oy) / dy;
                                        if (tPlane > 0.001 && tPlane < bestT)
                                        {
                                            bestT = tPlane;
                                            hitIdx = 99;
                                        }
                                    }

                                    if (hitIdx < 0)
                                    {
                                        double sky = 0.5 * (dy + 1.0);
                                        rCol += weight * (0.15 + 0.4 * (1.0 - sky));
                                        gCol += weight * (0.25 + 0.5 * (1.0 - sky));
                                        bCol += weight * (0.45 + 0.5 * sky);
                                        break;
                                    }

                                    double hx = ox + dx * bestT;
                                    double hy = oy + dy * bestT;
                                    double hz = oz + dz * bestT;
                                    double nx, ny, nz;
                                    double matR, matG, matB;

                                    if (hitIdx == 99)
                                    {
                                        nx = 0; ny = 1; nz = 0;
                                        int chk = ((int)Math.Floor(hx * 1.5) + (int)Math.Floor(hz * 1.5)) & 1;
                                        matR = chk == 0 ? 0.85 : 0.18;
                                        matG = chk == 0 ? 0.85 : 0.22;
                                        matB = chk == 0 ? 0.85 : 0.28;
                                    }
                                    else
                                    {
                                        nx = (hx - sx[hitIdx]) / sr[hitIdx];
                                        ny = (hy - sy[hitIdx]) / sr[hitIdx];
                                        nz = (hz - sz[hitIdx]) / sr[hitIdx];
                                        matR = cr[hitIdx]; matG = cg[hitIdx]; matB = cb[hitIdx];
                                    }

                                    double lx = 0.55, ly = 0.72, lz = 0.42;
                                    bool inShadow = false;
                                    for (int s = 0; s < 6; s++)
                                    {
                                        double ocx = hx + nx * 0.002 - sx[s];
                                        double ocy = hy + ny * 0.002 - sy[s];
                                        double ocz = hz + nz * 0.002 - sz[s];
                                        double bDot = ocx * lx + ocy * ly + ocz * lz;
                                        double cVal = ocx * ocx + ocy * ocy + ocz * ocz - sr[s] * sr[s];
                                        double disc = bDot * bDot - cVal;
                                        if (disc > 0 && (-bDot - Math.Sqrt(disc)) > 0.001)
                                        {
                                            inShadow = true;
                                            break;
                                        }
                                    }

                                    double diff = inShadow ? 0.15 : Math.Max(0.15, nx * lx + ny * ly + nz * lz);
                                    rCol += weight * 0.65 * matR * diff;
                                    gCol += weight * 0.65 * matG * diff;
                                    bCol += weight * 0.65 * matB * diff;

                                    double rDot = dx * nx + dy * ny + dz * nz;
                                    ox = hx + nx * 0.002;
                                    oy = hy + ny * 0.002;
                                    oz = hz + nz * 0.002;
                                    dx = dx - 2.0 * rDot * nx;
                                    dy = dy - 2.0 * rDot * ny;
                                    dz = dz - 2.0 * rDot * nz;
                                    weight *= 0.35;
                                }

                                lineAcc += rCol + gCol + bCol;
                            }
                        }
                    }
                    rowSums[y] += lineAcc;
                });
            }
            sw.Stop();

            totalRays = (long)width * (long)height * 4L * 2L * (long)passes;
            double sec = Math.Max(0.001, sw.Elapsed.TotalSeconds);
            RaytraceResult res = new RaytraceResult();
            res.Width = width;
            res.Height = height;
            res.ElapsedSeconds = Math.Round(sec, 2);
            res.MegaRaysPerSec = Math.Round((totalRays / 1e6) / sec, 2);
            res.Score = Math.Round(res.MegaRaysPerSec * 120.0, 0);
            if (rowSums[0] == -999999.0) Console.Write("");
            return res;
        }

        // Processamento de imagem 4K: Gaussian Blur 5x5 + Filtro Sobel multi-thread
        public static ImageFilterResult RunImageFilterBench(int width, int height, int passes)
        {
            int len = width * height * 3;
            byte[] src = new byte[len];
            byte[] mid = new byte[len];
            byte[] dst = new byte[len];

            Parallel.For(0, height, y =>
            {
                int rowBase = y * width * 3;
                for (int x = 0; x < width; x++)
                {
                    int p = rowBase + x * 3;
                    src[p] = (byte)((x * 3 + y * 5) & 0xFF);
                    src[p + 1] = (byte)((x * 7 ^ y * 11) & 0xFF);
                    src[p + 2] = (byte)((x + y * 2) & 0xFF);
                }
            });

            int stride = width * 3;
            int[] k = new int[] { 1, 4, 6, 4, 1 };

            Stopwatch sw = Stopwatch.StartNew();
            for (int pass = 0; pass < passes; pass++)
            {
                Parallel.For(2, height - 2, y =>
                {
                    int r = y * stride;
                    for (int x = 2; x < width - 2; x++)
                    {
                        int c = r + x * 3;
                        for (int ch = 0; ch < 3; ch++)
                        {
                            int sum = 0;
                            sum += src[c - 6 + ch] * k[0];
                            sum += src[c - 3 + ch] * k[1];
                            sum += src[c + ch] * k[2];
                            sum += src[c + 3 + ch] * k[3];
                            sum += src[c + 6 + ch] * k[4];
                            mid[c + ch] = (byte)(sum >> 4);
                        }
                    }
                });
                Parallel.For(2, height - 2, y =>
                {
                    int r = y * stride;
                    for (int x = 2; x < width - 2; x++)
                    {
                        int c = r + x * 3;
                        for (int ch = 0; ch < 3; ch++)
                        {
                            int sum = 0;
                            sum += mid[c - 2 * stride + ch] * k[0];
                            sum += mid[c - stride + ch] * k[1];
                            sum += mid[c + ch] * k[2];
                            sum += mid[c + stride + ch] * k[3];
                            sum += mid[c + 2 * stride + ch] * k[4];
                            dst[c + ch] = (byte)(sum >> 4);
                        }
                    }
                });
                Parallel.For(2, height - 2, y =>
                {
                    int r = y * stride;
                    for (int x = 2; x < width - 2; x++)
                    {
                        int c = r + x * 3;
                        int gx = -dst[c - stride - 3] + dst[c - stride + 3] - 2 * dst[c - 3] + 2 * dst[c + 3] - dst[c + stride - 3] + dst[c + stride + 3];
                        int gy = -dst[c - stride - 3] - 2 * dst[c - stride] - dst[c - stride + 3] + dst[c + stride - 3] + 2 * dst[c + stride] + dst[c + stride + 3];
                        int mag = Math.Abs(gx) + Math.Abs(gy);
                        if (mag > 255) mag = 255;
                        src[c] = (byte)mag;
                    }
                });
            }
            sw.Stop();

            double sec = Math.Max(0.001, sw.Elapsed.TotalSeconds);
            double mp = ((double)width * (double)height) / 1e6;
            ImageFilterResult res = new ImageFilterResult();
            res.Width = width;
            res.Height = height;
            res.ElapsedSeconds = Math.Round(sec, 2);
            res.MegaPixelsPerSec = Math.Round((mp * 3.0 * passes) / sec, 2);
            res.Score = Math.Round(res.MegaPixelsPerSec * 18.0, 0);

            src = null; mid = null; dst = null;
            return res;
        }

        // Criptografia AES-256 + SHA-256 + Compressao GZip multi-thread
        public static CryptoCompressResult RunCryptoCompressBench(int totalMb)
        {
            int threads = Math.Max(1, Environment.ProcessorCount);
            int chunkMb = Math.Max(4, totalMb / threads);
            int chunkBytes = chunkMb * 1024 * 1024;
            int effectiveTotalMb = chunkMb * threads;

            byte[] template = Encoding.UTF8.GetBytes("AES_SHA_GZIP_TEST_PAYLOAD_EMPRESA_2026_BLOCO_0001_VALOR_9876.54\n");
            byte[] baseChunk = new byte[chunkBytes];
            for (int off = 0; off < chunkBytes; off += template.Length)
            {
                int cp = Math.Min(template.Length, chunkBytes - off);
                Buffer.BlockCopy(template, 0, baseChunk, off, cp);
            }

            byte[] key = new byte[32];
            byte[] iv = new byte[16];
            for (int i = 0; i < 32; i++) key[i] = (byte)(i * 7 + 3);
            for (int i = 0; i < 16; i++) iv[i] = (byte)(i * 11 + 5);

            Stopwatch swAes = Stopwatch.StartNew();
            Parallel.For(0, threads, t =>
            {
                using (Aes aes = Aes.Create())
                {
                    aes.KeySize = 256;
                    aes.Key = key;
                    aes.IV = iv;
                    using (ICryptoTransform enc = aes.CreateEncryptor())
                    {
                        byte[] outBuf = new byte[chunkBytes + 32];
                        int pos = 0;
                        int step = 1048576;
                        while (pos < chunkBytes)
                        {
                            int len = Math.Min(step, chunkBytes - pos);
                            enc.TransformBlock(baseChunk, pos, len, outBuf, pos);
                            pos += len;
                        }
                    }
                }
            });
            swAes.Stop();

            Stopwatch swSha = Stopwatch.StartNew();
            Parallel.For(0, threads, t =>
            {
                using (SHA256 sha = SHA256.Create())
                {
                    sha.ComputeHash(baseChunk);
                }
            });
            swSha.Stop();

            Stopwatch swGz = Stopwatch.StartNew();
            Parallel.For(0, threads, t =>
            {
                using (MemoryStream ms = new MemoryStream())
                {
                    using (GZipStream gz = new GZipStream(ms, CompressionLevel.Fastest, true))
                    {
                        gz.Write(baseChunk, 0, baseChunk.Length);
                    }
                }
            });
            swGz.Stop();

            CryptoCompressResult res = new CryptoCompressResult();
            res.DataMB = effectiveTotalMb;
            res.AesMBs = Math.Round(effectiveTotalMb / Math.Max(0.001, swAes.Elapsed.TotalSeconds), 1);
            res.Sha256MBs = Math.Round(effectiveTotalMb / Math.Max(0.001, swSha.Elapsed.TotalSeconds), 1);
            res.GzipMBs = Math.Round(effectiveTotalMb / Math.Max(0.001, swGz.Elapsed.TotalSeconds), 1);
            baseChunk = null;
            return res;
        }

        // Ordenacao pesada + Regex + Hash/Dicionario (simula carga ERP/ETL)
        public static ErpSortResult RunErpSortRegexBench(int itemCount)
        {
            int threads = Math.Max(1, Environment.ProcessorCount);
            int perThread = Math.Max(50000, itemCount / threads);
            long[] sums = new long[threads];

            string[] samples = new string[] {
                "2026-12-10|PED-904122|FILIAL-SP|SKU-04512|STATUS:FATURADO|VAL:1845.90",
                "2026-12-10|PED-318209|FILIAL-RJ|SKU-01920|STATUS:CANCELADO|VAL:420.50",
                "2026-12-10|PED-772104|FILIAL-MG|SKU-09110|STATUS:ENTREGUE|VAL:9310.00",
                "2026-12-10|PED-118923|FILIAL-PR|SKU-00231|STATUS:FATURADO|VAL:512.75"
            };
            Regex rx = new Regex(@"FILIAL-([A-Z]{2})\|SKU-(\d+)\|STATUS:([A-Z]+)\|VAL:(\d+\.\d+)", RegexOptions.Compiled);

            Stopwatch sw = Stopwatch.StartNew();
            Parallel.For(0, threads, t =>
            {
                int[] keys = new int[perThread];
                uint x = (uint)(123456789 + t * 997);
                for (int i = 0; i < perThread; i++)
                {
                    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
                    keys[i] = (int)(x & 0x7FFFFFFF);
                }
                Array.Sort(keys);

                Dictionary<string, double> agg = new Dictionary<string, double>();
                int regexLoops = Math.Min(25000, perThread / 4);
                for (int i = 0; i < regexLoops; i++)
                {
                    Match m = rx.Match(samples[i & 3]);
                    if (m.Success)
                    {
                        string uf = m.Groups[1].Value;
                        double v = double.Parse(m.Groups[4].Value, CultureInfo.InvariantCulture);
                        double cur;
                        if (agg.TryGetValue(uf, out cur)) agg[uf] = cur + v;
                        else agg[uf] = v;
                    }
                }
                sums[t] = keys[perThread / 2] + (long)agg.Count;
            });
            sw.Stop();

            long chk = 0;
            for (int t = 0; t < threads; t++) chk += sums[t];

            double sec = Math.Max(0.001, sw.Elapsed.TotalSeconds);
            ErpSortResult res = new ErpSortResult();
            res.ItemCount = perThread * threads;
            res.ElapsedSeconds = Math.Round(sec, 2);
            res.Score = Math.Round((res.ItemCount / 1000.0) / sec, 0);
            res.Checksum = chk;
            return res;
        }

        // RAM Banda + Latencia Aleatoria (Pointer-Chasing em 64 MB com Sattolo)
        public static RamResult RunRamBench(int totalBufferMb, int pointerSteps)
        {
            if (totalBufferMb < 128) totalBufferMb = 128;
            int halfMb = totalBufferMb / 2;
            int len = (halfMb * 1024 * 1024) / 8;

            long[] arrA = new long[len];
            long[] arrB = new long[len];

            int threads = Math.Max(1, Environment.ProcessorCount);
            int chunk = (len + threads - 1) / threads;
            double halfBytesGB = (len * 8.0) / (1024.0 * 1024.0 * 1024.0);

            Parallel.For(0, threads, t =>
            {
                int start = t * chunk;
                int end = Math.Min(len, start + chunk);
                for (int i = start; i < end; i++) arrA[i] = i;
            });

            int passes = 4;
            Stopwatch swW = Stopwatch.StartNew();
            for (int p = 0; p < passes; p++)
            {
                long valBase = p * 17 + 3;
                Parallel.For(0, threads, t =>
                {
                    int start = t * chunk;
                    int end = Math.Min(len, start + chunk);
                    for (int i = start; i < end; i++) arrA[i] = valBase + i;
                });
            }
            swW.Stop();

            long[] threadSums = new long[threads];
            Stopwatch swR = Stopwatch.StartNew();
            for (int p = 0; p < passes; p++)
            {
                Parallel.For(0, threads, t =>
                {
                    int start = t * chunk;
                    int end = Math.Min(len, start + chunk);
                    long acc = 0;
                    for (int i = start; i < end; i++) acc += arrA[i];
                    threadSums[t] += acc;
                });
            }
            swR.Stop();

            Stopwatch swC = Stopwatch.StartNew();
            for (int p = 0; p < passes; p++)
            {
                Parallel.For(0, threads, t =>
                {
                    int start = t * chunk;
                    int end = Math.Min(len, start + chunk);
                    for (int i = start; i < end; i++) arrB[i] = arrA[i];
                });
            }
            swC.Stop();

            if (threadSums[0] == -999999999L && arrB[0] == -999999999L) Console.Write("");
            arrA = null;
            arrB = null;
            GC.Collect();

            int latArrayLen = 16 * 1024 * 1024;
            int stride = 16;
            int nodeCount = latArrayLen / stride;
            int[] ring = new int[latArrayLen];
            int[] perm = new int[nodeCount];
            for (int i = 0; i < nodeCount; i++) perm[i] = i;
            Random rng = new Random(1337);
            for (int i = nodeCount - 1; i > 0; i--)
            {
                int j = rng.Next(i);
                int tmp = perm[i];
                perm[i] = perm[j];
                perm[j] = tmp;
            }
            for (int i = 0; i < nodeCount - 1; i++)
            {
                ring[perm[i] * stride] = perm[i + 1] * stride;
            }
            ring[perm[nodeCount - 1] * stride] = perm[0] * stride;
            perm = null;

            int idx = 0;
            for (int w = 0; w < 50000; w++) idx = ring[idx];
            Stopwatch swLat = Stopwatch.StartNew();
            for (int s = 0; s < pointerSteps; s++)
            {
                idx = ring[idx];
            }
            swLat.Stop();
            if (idx == -1) Console.Write("");
            ring = null;
            GC.Collect();

            RamResult res = new RamResult();
            res.BufferMB = totalBufferMb;
            res.WriteGBs = Math.Round((halfBytesGB * passes) / Math.Max(0.001, swW.Elapsed.TotalSeconds), 2);
            res.ReadGBs = Math.Round((halfBytesGB * passes) / Math.Max(0.001, swR.Elapsed.TotalSeconds), 2);
            res.CopyGBs = Math.Round((halfBytesGB * 2.0 * passes) / Math.Max(0.001, swC.Elapsed.TotalSeconds), 2);
            res.LatencyNs = Math.Round((swLat.Elapsed.TotalSeconds * 1e9) / Math.Max(1, pointerSteps), 1);
            return res;
        }

        public static DiskResult RunDiskBench(string workDir, int seqSizeMb, int randomSeconds, int smallFilesCount)
        {
            Directory.CreateDirectory(workDir);
            string seqFile = Path.Combine(workDir, "disk_bench_seq.bin");
            DiskResult res = new DiskResult();
            res.SeqSizeMB = seqSizeMb;
            res.SmallFilesCount = smallFilesCount;

            int block4M = 4 * 1024 * 1024;
            int block4K = 4096;
            int blocksCount = Math.Max(16, seqSizeMb / 4);
            long totalFileBytes = (long)blocksCount * (long)block4M;
            long total4KPages = totalFileBytes / block4K;

            byte[] pattern = new byte[block4M];
            Random rng = new Random(42);
            rng.NextBytes(pattern);

            IntPtr alignedBuf = VirtualAlloc(IntPtr.Zero, (UIntPtr)block4M, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
            bool unbufferedOk = false;

            try
            {
                if (alignedBuf != IntPtr.Zero)
                {
                    Marshal.Copy(pattern, 0, alignedBuf, block4M);

                    using (SafeFileHandle hWrite = CreateFileW(
                        seqFile, GENERIC_WRITE, 0, IntPtr.Zero, CREATE_ALWAYS,
                        FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH, IntPtr.Zero))
                    {
                        if (!hWrite.IsInvalid)
                        {
                            unbufferedOk = true;
                            Stopwatch swW = Stopwatch.StartNew();
                            for (int i = 0; i < blocksCount; i++)
                            {
                                uint written;
                                if (!WriteFile(hWrite, alignedBuf, (uint)block4M, out written, IntPtr.Zero))
                                {
                                    unbufferedOk = false;
                                    break;
                                }
                            }
                            swW.Stop();
                            if (unbufferedOk)
                            {
                                res.SeqWriteMBs = Math.Round((double)seqSizeMb / Math.Max(0.001, swW.Elapsed.TotalSeconds), 1);
                            }
                        }
                    }

                    if (unbufferedOk)
                    {
                        using (SafeFileHandle hRead = CreateFileW(
                            seqFile, GENERIC_READ, 0, IntPtr.Zero, OPEN_EXISTING,
                            FILE_FLAG_NO_BUFFERING, IntPtr.Zero))
                        {
                            if (!hRead.IsInvalid)
                            {
                                Stopwatch swR = Stopwatch.StartNew();
                                for (int i = 0; i < blocksCount; i++)
                                {
                                    uint readBytes;
                                    if (!ReadFile(hRead, alignedBuf, (uint)block4M, out readBytes, IntPtr.Zero) || readBytes == 0)
                                    {
                                        unbufferedOk = false;
                                        break;
                                    }
                                }
                                swR.Stop();
                                if (unbufferedOk)
                                {
                                    res.SeqReadMBs = Math.Round((double)seqSizeMb / Math.Max(0.001, swR.Elapsed.TotalSeconds), 1);
                                }
                            }
                            else unbufferedOk = false;
                        }
                    }

                    if (unbufferedOk)
                    {
                        using (SafeFileHandle hRR = CreateFileW(
                            seqFile, GENERIC_READ, 0, IntPtr.Zero, OPEN_EXISTING,
                            FILE_FLAG_NO_BUFFERING | FILE_FLAG_RANDOM_ACCESS, IntPtr.Zero))
                        {
                            if (!hRR.IsInvalid)
                            {
                                long ops = 0;
                                double maxMs = randomSeconds * 1000.0;
                                Stopwatch swRR = Stopwatch.StartNew();
                                while (true)
                                {
                                    for (int b = 0; b < 32; b++)
                                    {
                                        long offset = ((long)(rng.NextDouble() * (total4KPages - 1))) * block4K;
                                        long newPos;
                                        SetFilePointerEx(hRR, offset, out newPos, 0);
                                        uint rb;
                                        if (ReadFile(hRR, alignedBuf, (uint)block4K, out rb, IntPtr.Zero)) ops++;
                                    }
                                    if (swRR.Elapsed.TotalMilliseconds >= maxMs) break;
                                }
                                swRR.Stop();
                                double sec = Math.Max(0.001, swRR.Elapsed.TotalSeconds);
                                res.RandReadIOPS = Math.Round(ops / sec, 0);
                                res.RandReadMBs = Math.Round((ops * 4.0 / 1024.0) / sec, 2);
                            }
                        }

                        using (SafeFileHandle hRW = CreateFileW(
                            seqFile, GENERIC_WRITE, 0, IntPtr.Zero, OPEN_EXISTING,
                            FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH | FILE_FLAG_RANDOM_ACCESS, IntPtr.Zero))
                        {
                            if (!hRW.IsInvalid)
                            {
                                long ops = 0;
                                double maxMs = randomSeconds * 1000.0;
                                Stopwatch swRW = Stopwatch.StartNew();
                                while (true)
                                {
                                    for (int b = 0; b < 16; b++)
                                    {
                                        long offset = ((long)(rng.NextDouble() * (total4KPages - 1))) * block4K;
                                        long newPos;
                                        SetFilePointerEx(hRW, offset, out newPos, 0);
                                        uint wb;
                                        if (WriteFile(hRW, alignedBuf, (uint)block4K, out wb, IntPtr.Zero)) ops++;
                                    }
                                    if (swRW.Elapsed.TotalMilliseconds >= maxMs) break;
                                }
                                swRW.Stop();
                                double sec = Math.Max(0.001, swRW.Elapsed.TotalSeconds);
                                res.RandWriteIOPS = Math.Round(ops / sec, 0);
                                res.RandWriteMBs = Math.Round((ops * 4.0 / 1024.0) / sec, 2);
                            }
                        }

                        res.RandReadQd8IOPS = RunQd8Worker(seqFile, total4KPages, randomSeconds, false, pattern);
                        res.RandWriteQd8IOPS = RunQd8Worker(seqFile, total4KPages, randomSeconds, true, pattern);

                        using (SafeFileHandle hMix = CreateFileW(
                            seqFile, GENERIC_READ | GENERIC_WRITE, 0, IntPtr.Zero, OPEN_EXISTING,
                            FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH | FILE_FLAG_RANDOM_ACCESS, IntPtr.Zero))
                        {
                            if (!hMix.IsInvalid)
                            {
                                long ops = 0;
                                double maxMs = randomSeconds * 1000.0;
                                Stopwatch swM = Stopwatch.StartNew();
                                while (true)
                                {
                                    for (int b = 0; b < 20; b++)
                                    {
                                        long offset = ((long)(rng.NextDouble() * (total4KPages - 1))) * block4K;
                                        long newPos;
                                        SetFilePointerEx(hMix, offset, out newPos, 0);
                                        uint ioBytes;
                                        if ((b % 10) < 7)
                                        {
                                            if (ReadFile(hMix, alignedBuf, (uint)block4K, out ioBytes, IntPtr.Zero)) ops++;
                                        }
                                        else
                                        {
                                            if (WriteFile(hMix, alignedBuf, (uint)block4K, out ioBytes, IntPtr.Zero)) ops++;
                                        }
                                    }
                                    if (swM.Elapsed.TotalMilliseconds >= maxMs) break;
                                }
                                swM.Stop();
                                res.MixedDbIOPS = Math.Round(ops / Math.Max(0.001, swM.Elapsed.TotalSeconds), 0);
                            }
                        }
                    }
                }

                if (!unbufferedOk)
                {
                    Stopwatch swFW = Stopwatch.StartNew();
                    using (FileStream fs = new FileStream(seqFile, FileMode.Create, FileAccess.Write, FileShare.None, block4M, FileOptions.WriteThrough))
                    {
                        for (int i = 0; i < blocksCount; i++) fs.Write(pattern, 0, block4M);
                    }
                    swFW.Stop();
                    res.SeqWriteMBs = Math.Round((double)seqSizeMb / Math.Max(0.001, swFW.Elapsed.TotalSeconds), 1);

                    byte[] readBuf = new byte[block4M];
                    Stopwatch swFR = Stopwatch.StartNew();
                    using (FileStream fs = new FileStream(seqFile, FileMode.Open, FileAccess.Read, FileShare.None, block4M, FileOptions.SequentialScan))
                    {
                        while (fs.Read(readBuf, 0, block4M) > 0) { }
                    }
                    swFR.Stop();
                    res.SeqReadMBs = Math.Round((double)seqSizeMb / Math.Max(0.001, swFR.Elapsed.TotalSeconds), 1);

                    byte[] k4 = new byte[block4K];
                    rng.NextBytes(k4);
                    using (FileStream fs = new FileStream(seqFile, FileMode.Open, FileAccess.ReadWrite, FileShare.None, block4K, FileOptions.RandomAccess | FileOptions.WriteThrough))
                    {
                        long opsR = 0;
                        Stopwatch swR = Stopwatch.StartNew();
                        while (swR.Elapsed.TotalSeconds < randomSeconds)
                        {
                            long pos = ((long)(rng.NextDouble() * (total4KPages - 1))) * block4K;
                            fs.Seek(pos, SeekOrigin.Begin);
                            fs.Read(k4, 0, block4K);
                            opsR++;
                        }
                        swR.Stop();
                        res.RandReadIOPS = Math.Round(opsR / Math.Max(0.001, swR.Elapsed.TotalSeconds), 0);
                        res.RandReadMBs = Math.Round((opsR * 4.0 / 1024.0) / Math.Max(0.001, swR.Elapsed.TotalSeconds), 2);
                        res.RandReadQd8IOPS = res.RandReadIOPS;

                        long opsW = 0;
                        Stopwatch swW = Stopwatch.StartNew();
                        while (swW.Elapsed.TotalSeconds < randomSeconds)
                        {
                            long pos = ((long)(rng.NextDouble() * (total4KPages - 1))) * block4K;
                            fs.Seek(pos, SeekOrigin.Begin);
                            fs.Write(k4, 0, block4K);
                            opsW++;
                        }
                        swW.Stop();
                        res.RandWriteIOPS = Math.Round(opsW / Math.Max(0.001, swW.Elapsed.TotalSeconds), 0);
                        res.RandWriteMBs = Math.Round((opsW * 4.0 / 1024.0) / Math.Max(0.001, swW.Elapsed.TotalSeconds), 2);
                        res.RandWriteQd8IOPS = res.RandWriteIOPS;
                        res.MixedDbIOPS = Math.Round((res.RandReadIOPS * 0.7 + res.RandWriteIOPS * 0.3), 0);
                    }
                }

                res.UsedUnbuffered = unbufferedOk;
            }
            finally
            {
                if (alignedBuf != IntPtr.Zero) VirtualFree(alignedBuf, UIntPtr.Zero, MEM_RELEASE);
                try { if (File.Exists(seqFile)) File.Delete(seqFile); } catch { }
            }

            string smallRoot = Path.Combine(workDir, "small_burst");
            Directory.CreateDirectory(smallRoot);
            for (int d = 0; d < 10; d++) Directory.CreateDirectory(Path.Combine(smallRoot, "dir_" + d));
            byte[] smallPayload = new byte[12288];
            rng.NextBytes(smallPayload);
            byte[] readSmall = new byte[24576];

            Stopwatch swSmall = Stopwatch.StartNew();
            for (int i = 0; i < smallFilesCount; i++)
            {
                int sz = 4096 + (i % 5) * 2048;
                string p = Path.Combine(smallRoot, "dir_" + (i % 10), "arq_" + i + ".txt");
                using (FileStream fs = new FileStream(p, FileMode.Create, FileAccess.Write, FileShare.None, 8192))
                {
                    fs.Write(smallPayload, 0, sz);
                }
            }
            for (int i = 0; i < smallFilesCount; i++)
            {
                string p = Path.Combine(smallRoot, "dir_" + (i % 10), "arq_" + i + ".txt");
                using (FileStream fs = new FileStream(p, FileMode.Open, FileAccess.Read, FileShare.Read, 8192))
                {
                    fs.Read(readSmall, 0, readSmall.Length);
                }
            }
            Directory.Delete(smallRoot, true);
            swSmall.Stop();

            res.SmallFilesSeconds = Math.Round(swSmall.Elapsed.TotalSeconds, 2);
            res.SmallFilesPerSec = Math.Round(smallFilesCount / Math.Max(0.001, swSmall.Elapsed.TotalSeconds), 0);
            return res;
        }

        private static double RunQd8Worker(string seqFile, long total4KPages, int randomSeconds, bool isWrite, byte[] pattern)
        {
            int threadCount = 8;
            long[] threadOps = new long[threadCount];
            Thread[] workers = new Thread[threadCount];
            double maxMs = randomSeconds * 1000.0;

            Stopwatch swAll = Stopwatch.StartNew();
            for (int t = 0; t < threadCount; t++)
            {
                int tid = t;
                workers[t] = new Thread(() =>
                {
                    IntPtr buf = VirtualAlloc(IntPtr.Zero, (UIntPtr)4096, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
                    if (buf == IntPtr.Zero) return;
                    try
                    {
                        Marshal.Copy(pattern, 0, buf, 4096);
                        uint access = isWrite ? GENERIC_WRITE : GENERIC_READ;
                        uint flags = isWrite
                            ? (FILE_FLAG_NO_BUFFERING | FILE_FLAG_WRITE_THROUGH | FILE_FLAG_RANDOM_ACCESS)
                            : (FILE_FLAG_NO_BUFFERING | FILE_FLAG_RANDOM_ACCESS);

                        using (SafeFileHandle h = CreateFileW(seqFile, access, FILE_SHARE_RW, IntPtr.Zero, OPEN_EXISTING, flags, IntPtr.Zero))
                        {
                            if (h.IsInvalid) return;
                            Random rLocal = new Random(1000 + tid * 37);
                            long ops = 0;
                            while (swAll.Elapsed.TotalMilliseconds < maxMs)
                            {
                                for (int b = 0; b < 16; b++)
                                {
                                    long offset = ((long)(rLocal.NextDouble() * (total4KPages - 1))) * 4096L;
                                    long newPos;
                                    SetFilePointerEx(h, offset, out newPos, 0);
                                    uint ioB;
                                    bool ok = isWrite
                                        ? WriteFile(h, buf, 4096u, out ioB, IntPtr.Zero)
                                        : ReadFile(h, buf, 4096u, out ioB, IntPtr.Zero);
                                    if (ok) ops++;
                                }
                            }
                            threadOps[tid] = ops;
                        }
                    }
                    finally
                    {
                        VirtualFree(buf, UIntPtr.Zero, MEM_RELEASE);
                    }
                });
                workers[t].IsBackground = true;
                workers[t].Start();
            }
            for (int t = 0; t < threadCount; t++) workers[t].Join();
            swAll.Stop();

            long total = 0;
            for (int t = 0; t < threadCount; t++) total += threadOps[t];
            return Math.Round(total / Math.Max(0.001, swAll.Elapsed.TotalSeconds), 0);
        }

        public static KitFileBenchResult RunKitFilesBench(string csvPath, string jsonlPath, string zipPath, string videoPath, string tifPath, string tempWorkDir)
        {
            KitFileBenchResult res = new KitFileBenchResult();

            if (!string.IsNullOrEmpty(csvPath) && File.Exists(csvPath))
            {
                double mb = (new FileInfo(csvPath)).Length / (1024.0 * 1024.0);
                long lines = 0;
                double total = 0;
                Dictionary<string, double> byUf = new Dictionary<string, double>();

                Stopwatch sw = Stopwatch.StartNew();
                using (StreamReader sr = new StreamReader(csvPath, Encoding.UTF8, false, 1048576))
                {
                    sr.ReadLine();
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        lines++;
                        string[] parts = line.Split(',');
                        if (parts.Length >= 11)
                        {
                            double val;
                            if (double.TryParse(parts[10], NumberStyles.Any, CultureInfo.InvariantCulture, out val))
                            {
                                total += val;
                                string uf = parts[3];
                                double cur;
                                if (byUf.TryGetValue(uf, out cur)) byUf[uf] = cur + val;
                                else byUf[uf] = val;
                            }
                        }
                    }
                }
                sw.Stop();
                res.CsvLines = lines;
                res.CsvSeconds = Math.Round(sw.Elapsed.TotalSeconds, 2);
                res.CsvMBs = Math.Round(mb / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);
                res.CsvTotalSum = Math.Round(total, 2);
            }

            if (!string.IsNullOrEmpty(jsonlPath) && File.Exists(jsonlPath))
            {
                double mb = (new FileInfo(jsonlPath)).Length / (1024.0 * 1024.0);
                long lines = 0;
                long err500 = 0;

                Stopwatch sw = Stopwatch.StartNew();
                using (StreamReader sr = new StreamReader(jsonlPath, Encoding.UTF8, false, 1048576))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        lines++;
                        if (line.IndexOf("\"status_code\":500", StringComparison.Ordinal) >= 0) err500++;
                    }
                }
                sw.Stop();
                res.JsonlLines = lines;
                res.JsonlErrors500 = err500;
                res.JsonlSeconds = Math.Round(sw.Elapsed.TotalSeconds, 2);
                res.JsonlMBs = Math.Round(mb / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);
            }

            if (!string.IsNullOrEmpty(zipPath) && File.Exists(zipPath))
            {
                string extractDir = Path.Combine(tempWorkDir, "unzip_15k");
                if (Directory.Exists(extractDir)) Directory.Delete(extractDir, true);

                Stopwatch swExt = Stopwatch.StartNew();
                ZipFile.ExtractToDirectory(zipPath, extractDir);
                swExt.Stop();

                res.ZipEntries = Directory.GetFiles(extractDir, "*", SearchOption.AllDirectories).Length;
                res.ZipExtractSeconds = Math.Round(swExt.Elapsed.TotalSeconds, 2);

                Stopwatch swClean = Stopwatch.StartNew();
                Directory.Delete(extractDir, true);
                swClean.Stop();
                res.ZipCleanSeconds = Math.Round(swClean.Elapsed.TotalSeconds, 2);

                byte[] textData = Encoding.UTF8.GetBytes("LOG_TESTE_COMPRESSAO_CPU_EMPRESA_2026_ITEM_0001_VALOR_1234.56_STATUS_OK\n");
                int targetBytes = 128 * 1024 * 1024;
                byte[] compBlock = new byte[targetBytes];
                for (int off = 0; off < targetBytes; off += textData.Length)
                {
                    int copyLen = Math.Min(textData.Length, targetBytes - off);
                    Buffer.BlockCopy(textData, 0, compBlock, off, copyLen);
                }

                Stopwatch swComp = Stopwatch.StartNew();
                using (MemoryStream ms = new MemoryStream())
                {
                    using (ZipArchive za = new ZipArchive(ms, ZipArchiveMode.Create, true))
                    {
                        ZipArchiveEntry ent = za.CreateEntry("teste_compressao.log", CompressionLevel.Fastest);
                        using (Stream es = ent.Open()) es.Write(compBlock, 0, compBlock.Length);
                    }
                }
                swComp.Stop();
                res.ZipCompressMBs = Math.Round(128.0 / Math.Max(0.001, swComp.Elapsed.TotalSeconds), 1);
                compBlock = null;
            }

            if (!string.IsNullOrEmpty(videoPath) && File.Exists(videoPath))
            {
                double mb = (new FileInfo(videoPath)).Length / (1024.0 * 1024.0);
                byte[] buf = new byte[4 * 1024 * 1024];
                Stopwatch sw = Stopwatch.StartNew();
                using (SHA256 sha = SHA256.Create())
                using (FileStream fs = new FileStream(videoPath, FileMode.Open, FileAccess.Read, FileShare.Read, buf.Length, FileOptions.SequentialScan))
                {
                    int n;
                    while ((n = fs.Read(buf, 0, buf.Length)) > 0) sha.TransformBlock(buf, 0, n, null, 0);
                    sha.TransformFinalBlock(new byte[0], 0, 0);
                }
                sw.Stop();
                res.VideoSizeMB = Math.Round(mb, 1);
                res.VideoReadSeconds = Math.Round(sw.Elapsed.TotalSeconds, 2);
                res.VideoReadMBs = Math.Round(mb / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);
            }

            if (!string.IsNullOrEmpty(tifPath) && File.Exists(tifPath))
            {
                double mb = (new FileInfo(tifPath)).Length / (1024.0 * 1024.0);
                byte[] buf = new byte[4 * 1024 * 1024];
                Stopwatch sw = Stopwatch.StartNew();
                using (SHA256 sha = SHA256.Create())
                using (FileStream fs = new FileStream(tifPath, FileMode.Open, FileAccess.Read, FileShare.Read, buf.Length, FileOptions.SequentialScan))
                {
                    int n;
                    while ((n = fs.Read(buf, 0, buf.Length)) > 0) sha.TransformBlock(buf, 0, n, null, 0);
                    sha.TransformFinalBlock(new byte[0], 0, 0);
                }
                sw.Stop();
                res.TifSizeMB = Math.Round(mb, 1);
                res.TifReadSeconds = Math.Round(sw.Elapsed.TotalSeconds, 2);
                res.TifReadMBs = Math.Round(mb / Math.Max(0.001, sw.Elapsed.TotalSeconds), 1);
            }

            return res;
        }

        // Simulacao corporativa concorrente: multiplas abas SaaS/DOM + planilhas + reuniao 1080p + docs/I-O + watchdog fluidez
        public static CorporateBenchResult RunCorporateMultitaskBench(string workDir, int durationSeconds, int simulatedTabs)
        {
            CorporateBenchResult res = new CorporateBenchResult();
            res.SimulatedTabs = simulatedTabs;
            res.DurationSeconds = durationSeconds;

            Directory.CreateDirectory(workDir);
            string ioDir = Path.Combine(workDir, "corp_multitask");
            Directory.CreateDirectory(ioDir);

            int runningFlag = 1;
            long totalOps = 0;
            List<double> jitters = new List<double>();
            object jitLock = new object();
            double peakRamPct = 0.0;

            long[] m0 = GetMemoryBytes();
            long availBytes = m0[1];
            int perTabMb = (availBytes > 8L * 1024 * 1024 * 1024) ? 16 : ((availBytes > 4L * 1024 * 1024 * 1024) ? 10 : 5);
            int maxSafeTabs = (int)Math.Max(4L, (availBytes - 1500L * 1024 * 1024) / (perTabMb * 1024L * 1024L));
            int arenaTabs = Math.Min(simulatedTabs, maxSafeTabs);
            List<byte[]> tabArenas = new List<byte[]>(arenaTabs);
            try
            {
                for (int i = 0; i < arenaTabs; i++)
                {
                    byte[] arr = new byte[perTabMb * 1024 * 1024];
                    for (int p = 0; p < arr.Length; p += 16384) arr[p] = (byte)(i + 1);
                    tabArenas.Add(arr);
                }
            }
            catch { }

            string domSample = "<tr><td class='sku'>ERP-2026-0912</td><td class='uf'>SP</td><td class='val'>14890.50</td><td>{\"status\":200,\"lat\":14.2,\"metric\":98.4}</td></tr>";
            Regex corpRx = new Regex(@"class='([^']+)'>([^<]+)<|""metric"":(\d+\.\d+)", RegexOptions.Compiled);

            Thread thTabs = new Thread(() =>
            {
                int idx = 0;
                StringBuilder sb = new StringBuilder(32768);
                while (Thread.VolatileRead(ref runningFlag) == 1)
                {
                    sb.Clear();
                    for (int r = 0; r < 120; r++) sb.Append(domSample);
                    string doc = sb.ToString();
                    MatchCollection mc = corpRx.Matches(doc);
                    if (tabArenas.Count > 0)
                    {
                        byte[] buf = tabArenas[idx % tabArenas.Count];
                        for (int k = 0; k < buf.Length; k += 32768) buf[k] = (byte)(buf[k] ^ (byte)(mc.Count & 0xFF));
                    }
                    idx++;
                    Interlocked.Increment(ref totalOps);
                    Thread.Sleep(18);
                }
            });

            Thread thSheet = new Thread(() =>
            {
                double[] grid = new double[220 * 44];
                for (int i = 0; i < grid.Length; i++) grid[i] = (i % 97) * 1.13 + 5.0;
                int pass = 0;
                while (Thread.VolatileRead(ref runningFlag) == 1)
                {
                    double agg = 0;
                    for (int row = 0; row < 220; row++)
                    {
                        double rowSum = 0;
                        int baseIdx = row * 44;
                        for (int col = 0; col < 40; col++)
                        {
                            double v = grid[baseIdx + col] * 1.035 + (pass & 7);
                            rowSum += (v > 55.0) ? v * 0.92 : v * 1.08;
                        }
                        grid[baseIdx + 43] = rowSum;
                        agg += rowSum;
                    }
                    if (agg < -99999.0) Console.Write("");
                    pass++;
                    Interlocked.Increment(ref totalOps);
                    Thread.Sleep(22);
                }
            });

            Thread thTeams = new Thread(() =>
            {
                byte[] frame = new byte[1920 * 1080 * 2];
                byte[] encOut = new byte[1920 * 1080 * 2 + 32];
                byte[] key = new byte[32];
                byte[] iv = new byte[16];
                for (int i = 0; i < 32; i++) key[i] = (byte)(i + 11);
                using (Aes aes = Aes.Create())
                {
                    aes.KeySize = 256; aes.Key = key; aes.IV = iv;
                    using (ICryptoTransform enc = aes.CreateEncryptor())
                    {
                        int step = 0;
                        while (Thread.VolatileRead(ref runningFlag) == 1)
                        {
                            for (int p = step & 15; p < frame.Length; p += 16) frame[p] = (byte)((p + step) & 0xFF);
                            enc.TransformBlock(frame, 0, 262144, encOut, 0);
                            step++;
                            Interlocked.Increment(ref totalOps);
                            Thread.Sleep(33);
                        }
                    }
                }
            });

            Thread thDocs = new Thread(() =>
            {
                byte[] docPayload = Encoding.UTF8.GetBytes("CONTRATO_CORPORATIVO_ERP_ANEXO_FINANCEIRO_2026_BLOCO_AUDIT_OK\n");
                byte[] bigDoc = new byte[512 * 1024];
                for (int o = 0; o < bigDoc.Length; o += docPayload.Length)
                {
                    Buffer.BlockCopy(docPayload, 0, bigDoc, o, Math.Min(docPayload.Length, bigDoc.Length - o));
                }
                int fIdx = 0;
                using (SHA256 sha = SHA256.Create())
                {
                    while (Thread.VolatileRead(ref runningFlag) == 1)
                    {
                        try
                        {
                            using (MemoryStream ms = new MemoryStream())
                            using (GZipStream gz = new GZipStream(ms, CompressionLevel.Fastest, true))
                            {
                                gz.Write(bigDoc, 0, bigDoc.Length);
                            }
                            sha.ComputeHash(bigDoc);
                            string fp = Path.Combine(ioDir, "doc_" + (fIdx % 6) + ".tmp");
                            File.WriteAllBytes(fp, bigDoc);
                            byte[] rd = File.ReadAllBytes(fp);
                            if (rd.Length > 0) Interlocked.Increment(ref totalOps);
                            fIdx++;
                        }
                        catch { }
                        Thread.Sleep(45);
                    }
                }
            });

            Thread thWatch = new Thread(() =>
            {
                Stopwatch swW = new Stopwatch();
                while (Thread.VolatileRead(ref runningFlag) == 1)
                {
                    swW.Restart();
                    Thread.Sleep(40);
                    swW.Stop();
                    double j = Math.Max(0.0, swW.Elapsed.TotalMilliseconds - 40.0);
                    long[] mem = GetMemoryBytes();
                    double rPct = mem[0] > 0 ? ((double)(mem[0] - mem[1]) * 100.0) / mem[0] : 0.0;
                    lock (jitLock)
                    {
                        jitters.Add(j);
                        if (rPct > peakRamPct) peakRamPct = rPct;
                    }
                }
            });

            List<Thread> workers = new List<Thread> { thTabs, thSheet, thTeams, thDocs, thWatch };
            for (int i = 0; i < workers.Count; i++)
            {
                workers[i].IsBackground = true;
                workers[i].Start();
            }

            Thread.Sleep(durationSeconds * 1000);
            Interlocked.Exchange(ref runningFlag, 0);
            for (int i = 0; i < workers.Count; i++)
            {
                try { workers[i].Join(1500); } catch { }
            }

            tabArenas.Clear();
            tabArenas = null;
            try { if (Directory.Exists(ioDir)) Directory.Delete(ioDir, true); } catch { }
            GC.Collect();

            res.TotalOps = totalOps;
            res.OpsPerSec = Math.Round(totalOps / Math.Max(1.0, (double)durationSeconds), 1);
            res.PeakRamPct = Math.Round(peakRamPct, 1);

            if (jitters.Count > 0)
            {
                jitters.Sort();
                double sumJ = 0;
                for (int i = 0; i < jitters.Count; i++) sumJ += jitters[i];
                res.AvgJitterMs = Math.Round(sumJ / jitters.Count, 1);
                int idx95 = Math.Min(jitters.Count - 1, (int)(jitters.Count * 0.95));
                res.P95JitterMs = Math.Round(jitters[idx95], 1);
                res.MaxJitterMs = Math.Round(jitters[jitters.Count - 1], 1);
            }

            double penJitter = Math.Max(0.0, (res.P95JitterMs - 14.0) * 0.85) + Math.Max(0.0, (res.AvgJitterMs - 6.0) * 1.4);
            double penRam = Math.Max(0.0, (res.PeakRamPct - 85.0) * 1.8);
            double bonusThru = Math.Min(12.0, (res.OpsPerSec / 180.0) * 12.0);
            double rawFlu = 90.0 + bonusThru - penJitter - penRam;
            res.FluidityScore = Math.Round(Math.Min(100.0, Math.Max(10.0, rawFlu)), 0);
            res.Summary = string.Format("{0} abas + ERP + Teams 1080p | Fluidez {1}/100 (P95 Jitter {2:0.0}ms)", simulatedTabs, res.FluidityScore, res.P95JitterMs);
            return res;
        }
    }

    // =========================================================================
    // BENCHMARK & ESTRESSE GPU OPENGL (ESTILO FURMARK - SHADER TORUS PELUDO 3D)
    // =========================================================================
    public static class FurGlRunner
    {
        private const uint WS_OVERLAPPEDWINDOW = 0x00CF0000u;
        private const uint WS_VISIBLE = 0x10000000u;
        private const uint CS_OWNDC = 0x0020u;
        private const uint PFD_FLAGS = 0x00000025u;
        private const uint GL_VENDOR = 0x1F00u;
        private const uint GL_RENDERER = 0x1F01u;
        private const uint GL_VERSION = 0x1F02u;
        private const uint GL_QUADS = 0x0007u;
        private const uint GL_COLOR_BUFFER_BIT = 0x00004000u;
        private const uint GL_FRAGMENT_SHADER = 0x8B30u;
        private const uint GL_VERTEX_SHADER = 0x8B31u;
        private const uint GL_COMPILE_STATUS = 0x8B81u;
        private const uint GL_LINK_STATUS = 0x8B82u;

        [StructLayout(LayoutKind.Sequential)]
        private struct PIXELFORMATDESCRIPTOR
        {
            public ushort nSize, nVersion;
            public uint dwFlags;
            public byte iPixelType, cColorBits, cRedBits, cRedShift, cGreenBits, cGreenShift, cBlueBits, cBlueShift;
            public byte cAlphaBits, cAlphaShift, cAccumBits, cAccumRedBits, cAccumGreenBits, cAccumBlueBits, cAccumAlphaBits;
            public byte cDepthBits, cStencilBits, cAuxBuffers, iLayerType, bReserved;
            public uint dwLayerMask, dwVisibleMask, dwDamageMask;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct WNDCLASSEXW
        {
            public uint cbSize;
            public uint style;
            public IntPtr lpfnWndProc;
            public int cbClsExtra;
            public int cbWndExtra;
            public IntPtr hInstance;
            public IntPtr hIcon;
            public IntPtr hCursor;
            public IntPtr hbrBackground;
            public string lpszMenuName;
            public string lpszClassName;
            public IntPtr hIconSm;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WndMsg
        {
            public IntPtr hwnd;
            public uint message;
            public IntPtr wParam;
            public IntPtr lParam;
            public uint time;
            public int ptX;
            public int ptY;
        }

        private delegate IntPtr WndProcDel(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam);
        private static readonly WndProcDel _wndProcKeepAlive = DefaultWndProc;
        private static readonly object _regLock = new object();
        private static bool _classRegistered = false;

        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate uint GlCreateShaderDel(uint type);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlShaderSourceDel(uint shader, int count, IntPtr[] strPtrs, int[] lengths);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlCompileShaderDel(uint shader);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlGetShaderivDel(uint shader, uint pname, out int param);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate uint GlCreateProgramDel();
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlAttachShaderDel(uint program, uint shader);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlLinkProgramDel(uint program);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlGetProgramivDel(uint program, uint pname, out int param);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlUseProgramDel(uint program);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate int GlGetUniformLocationDel(uint program, [MarshalAs(UnmanagedType.LPStr)] string name);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlUniform1fDel(int loc, float v0);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlUniform2fDel(int loc, float v0, float v1);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlUniform1iDel(int loc, int v0);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlDeleteShaderDel(uint shader);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate void GlDeleteProgramDel(uint program);
        [UnmanagedFunctionPointer(CallingConvention.StdCall)] private delegate bool WglSwapIntervalEXTDel(int interval);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandleW(string lpModuleName);
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern ushort RegisterClassExW(ref WNDCLASSEXW lpwcx);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr DefWindowProcW(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr LoadCursorW(IntPtr hInstance, IntPtr lpCursorName);
        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr CreateWindowExW(uint exStyle, string cls, string title, uint style, int x, int y, int w, int h, IntPtr parent, IntPtr menu, IntPtr inst, IntPtr param);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool DestroyWindow(IntPtr hWnd);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool SetWindowTextW(IntPtr hWnd, string lpString);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool IsWindow(IntPtr hWnd);
        [DllImport("user32.dll")] private static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")] private static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool PeekMessageW(out WndMsg lpMsg, IntPtr hWnd, uint min, uint max, uint removeMsg);
        [DllImport("user32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool TranslateMessage(ref WndMsg lpMsg);
        [DllImport("user32.dll")] private static extern IntPtr DispatchMessageW(ref WndMsg lpMsg);
        [DllImport("gdi32.dll")] private static extern int ChoosePixelFormat(IntPtr hdc, ref PIXELFORMATDESCRIPTOR ppfd);
        [DllImport("gdi32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool SetPixelFormat(IntPtr hdc, int iPixelFormat, ref PIXELFORMATDESCRIPTOR ppfd);
        [DllImport("gdi32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool SwapBuffers(IntPtr hdc);
        [DllImport("opengl32.dll")] private static extern IntPtr wglCreateContext(IntPtr hdc);
        [DllImport("opengl32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool wglMakeCurrent(IntPtr hdc, IntPtr hglrc);
        [DllImport("opengl32.dll")] [return: MarshalAs(UnmanagedType.Bool)] private static extern bool wglDeleteContext(IntPtr hglrc);
        [DllImport("opengl32.dll", CharSet = CharSet.Ansi)] private static extern IntPtr wglGetProcAddress(string lpszProc);
        [DllImport("opengl32.dll")] private static extern IntPtr glGetString(uint name);
        [DllImport("opengl32.dll")] private static extern void glViewport(int x, int y, int w, int h);
        [DllImport("opengl32.dll")] private static extern void glClearColor(float r, float g, float b, float a);
        [DllImport("opengl32.dll")] private static extern void glClear(uint mask);
        [DllImport("opengl32.dll")] private static extern void glBegin(uint mode);
        [DllImport("opengl32.dll")] private static extern void glEnd();
        [DllImport("opengl32.dll")] private static extern void glVertex2f(float x, float y);
        [DllImport("opengl32.dll")] private static extern void glFinish();

        private static IntPtr DefaultWndProc(IntPtr hWnd, uint msg, IntPtr wParam, IntPtr lParam)
        {
            return DefWindowProcW(hWnd, msg, wParam, lParam);
        }

        private static T LoadGl<T>(string name) where T : class
        {
            IntPtr p = wglGetProcAddress(name);
            if (p == IntPtr.Zero || p.ToInt64() == 1 || p.ToInt64() == 2 || p.ToInt64() == 3 || p.ToInt64() == -1) return null;
            return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
        }

        private static void EnsureWindowClass()
        {
            lock (_regLock)
            {
                if (_classRegistered) return;
                WNDCLASSEXW wc = new WNDCLASSEXW();
                wc.cbSize = (uint)Marshal.SizeOf(typeof(WNDCLASSEXW));
                wc.style = CS_OWNDC;
                wc.lpfnWndProc = Marshal.GetFunctionPointerForDelegate(_wndProcKeepAlive);
                wc.hInstance = GetModuleHandleW(null);
                wc.hCursor = LoadCursorW(IntPtr.Zero, new IntPtr(32512));
                wc.lpszClassName = "KitFurGlWindowClass";
                ushort atom = RegisterClassExW(ref wc);
                if (atom != 0 || Marshal.GetLastWin32Error() == 1410) _classRegistered = true;
            }
        }

        public static GlProbeInfo ProbeOpenGlInfo()
        {
            GlProbeInfo info = new GlProbeInfo();
            IntPtr hwnd = CreateWindowExW(0, "STATIC", "glprobe", 0u, 0, 0, 64, 64, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero, IntPtr.Zero);
            if (hwnd == IntPtr.Zero) { info.Notes = "Falha CreateWindow"; return info; }
            IntPtr hdc = GetDC(hwnd);
            IntPtr hglrc = IntPtr.Zero;
            try
            {
                PIXELFORMATDESCRIPTOR pfd = new PIXELFORMATDESCRIPTOR();
                pfd.nSize = (ushort)Marshal.SizeOf(typeof(PIXELFORMATDESCRIPTOR));
                pfd.nVersion = 1;
                pfd.dwFlags = PFD_FLAGS;
                pfd.cColorBits = 32;
                pfd.cDepthBits = 24;
                int pf = ChoosePixelFormat(hdc, ref pfd);
                if (pf == 0 || !SetPixelFormat(hdc, pf, ref pfd)) { info.Notes = "Falha PixelFormat"; return info; }
                hglrc = wglCreateContext(hdc);
                if (hglrc == IntPtr.Zero) { info.Notes = "Falha wglCreateContext"; return info; }
                wglMakeCurrent(hdc, hglrc);

                info.Vendor = Marshal.PtrToStringAnsi(glGetString(GL_VENDOR)) ?? "Desconhecido";
                info.Renderer = Marshal.PtrToStringAnsi(glGetString(GL_RENDERER)) ?? "Desconhecido";
                info.GlVersion = Marshal.PtrToStringAnsi(glGetString(GL_VERSION)) ?? "Desconhecido";
                info.HasShaders = (wglGetProcAddress("glCreateShader") != IntPtr.Zero);
                info.Success = true;
                info.Notes = "OK";
                return info;
            }
            catch (Exception ex)
            {
                info.Notes = ex.Message;
                return info;
            }
            finally
            {
                try { wglMakeCurrent(IntPtr.Zero, IntPtr.Zero); } catch { }
                if (hglrc != IntPtr.Zero) { try { wglDeleteContext(hglrc); } catch { } }
                if (hdc != IntPtr.Zero) ReleaseDC(hwnd, hdc);
                DestroyWindow(hwnd);
            }
        }

        private class GlSession : IDisposable
        {
            public IntPtr Hwnd;
            public IntPtr Hdc;
            public IntPtr Hglrc;
            public uint Program;
            public uint Vs;
            public uint Fs;
            public int LocTime;
            public int LocRes;
            public int LocLevel;
            public string Vendor;
            public string Renderer;
            public string GlVersion;
            public GlUseProgramDel GlUseProgram;
            public GlUniform1fDel GlUniform1f;
            public GlUniform2fDel GlUniform2f;
            public GlUniform1iDel GlUniform1i;
            public GlDeleteShaderDel GlDeleteShader;
            public GlDeleteProgramDel GlDeleteProgram;
            public bool Valid;
            public string Error;

            public void Dispose()
            {
                try { wglMakeCurrent(IntPtr.Zero, IntPtr.Zero); } catch { }
                if (Program != 0 && GlDeleteProgram != null) { try { GlDeleteProgram(Program); } catch { } }
                if (Vs != 0 && GlDeleteShader != null) { try { GlDeleteShader(Vs); } catch { } }
                if (Fs != 0 && GlDeleteShader != null) { try { GlDeleteShader(Fs); } catch { } }
                if (Hglrc != IntPtr.Zero) { try { wglDeleteContext(Hglrc); } catch { } }
                if (Hdc != IntPtr.Zero && Hwnd != IntPtr.Zero) ReleaseDC(Hwnd, Hdc);
                if (Hwnd != IntPtr.Zero && IsWindow(Hwnd)) DestroyWindow(Hwnd);
                Hwnd = IntPtr.Zero; Hdc = IntPtr.Zero; Hglrc = IntPtr.Zero;
            }
        }

        private static uint CompileShaderSafe(GlCreateShaderDel create, GlShaderSourceDel srcFn, GlCompileShaderDel compFn, GlGetShaderivDel statFn, uint type, string code)
        {
            uint sh = create(type);
            if (sh == 0) return 0;
            IntPtr pCode = Marshal.StringToHGlobalAnsi(code);
            try
            {
                IntPtr[] arr = new IntPtr[] { pCode };
                int[] lens = new int[] { code.Length };
                srcFn(sh, 1, arr, lens);
            }
            finally
            {
                Marshal.FreeHGlobal(pCode);
            }
            compFn(sh);
            int ok;
            statFn(sh, GL_COMPILE_STATUS, out ok);
            return ok != 0 ? sh : 0;
        }

        private static GlSession OpenFurSession(int width, int height, string title)
        {
            GlSession ses = new GlSession();
            EnsureWindowClass();

            ses.Hwnd = CreateWindowExW(0u, "KitFurGlWindowClass", title, WS_OVERLAPPEDWINDOW | WS_VISIBLE, 80, 60, width, height, IntPtr.Zero, IntPtr.Zero, GetModuleHandleW(null), IntPtr.Zero);
            if (ses.Hwnd == IntPtr.Zero)
            {
                ses.Error = "Nao foi possivel criar janela OpenGL.";
                return ses;
            }

            ses.Hdc = GetDC(ses.Hwnd);
            PIXELFORMATDESCRIPTOR pfd = new PIXELFORMATDESCRIPTOR();
            pfd.nSize = (ushort)Marshal.SizeOf(typeof(PIXELFORMATDESCRIPTOR));
            pfd.nVersion = 1;
            pfd.dwFlags = PFD_FLAGS;
            pfd.cColorBits = 32;
            pfd.cDepthBits = 24;
            int pf = ChoosePixelFormat(ses.Hdc, ref pfd);
            if (pf == 0 || !SetPixelFormat(ses.Hdc, pf, ref pfd))
            {
                ses.Error = "PixelFormat OpenGL nao suportado.";
                ses.Dispose();
                return ses;
            }

            ses.Hglrc = wglCreateContext(ses.Hdc);
            if (ses.Hglrc == IntPtr.Zero || !wglMakeCurrent(ses.Hdc, ses.Hglrc))
            {
                ses.Error = "Contexto OpenGL indisponivel.";
                ses.Dispose();
                return ses;
            }

            ses.Vendor = Marshal.PtrToStringAnsi(glGetString(GL_VENDOR)) ?? "Desconhecido";
            ses.Renderer = Marshal.PtrToStringAnsi(glGetString(GL_RENDERER)) ?? "Desconhecido";
            ses.GlVersion = Marshal.PtrToStringAnsi(glGetString(GL_VERSION)) ?? "Desconhecido";

            GlCreateShaderDel glCreateShader = LoadGl<GlCreateShaderDel>("glCreateShader");
            GlShaderSourceDel glShaderSource = LoadGl<GlShaderSourceDel>("glShaderSource");
            GlCompileShaderDel glCompileShader = LoadGl<GlCompileShaderDel>("glCompileShader");
            GlGetShaderivDel glGetShaderiv = LoadGl<GlGetShaderivDel>("glGetShaderiv");
            GlCreateProgramDel glCreateProgram = LoadGl<GlCreateProgramDel>("glCreateProgram");
            GlAttachShaderDel glAttachShader = LoadGl<GlAttachShaderDel>("glAttachShader");
            GlLinkProgramDel glLinkProgram = LoadGl<GlLinkProgramDel>("glLinkProgram");
            GlGetProgramivDel glGetProgramiv = LoadGl<GlGetProgramivDel>("glGetProgramiv");
            ses.GlUseProgram = LoadGl<GlUseProgramDel>("glUseProgram");
            GlGetUniformLocationDel glGetUniformLoc = LoadGl<GlGetUniformLocationDel>("glGetUniformLocation");
            ses.GlUniform1f = LoadGl<GlUniform1fDel>("glUniform1f");
            ses.GlUniform2f = LoadGl<GlUniform2fDel>("glUniform2f");
            ses.GlUniform1i = LoadGl<GlUniform1iDel>("glUniform1i");
            ses.GlDeleteShader = LoadGl<GlDeleteShaderDel>("glDeleteShader");
            ses.GlDeleteProgram = LoadGl<GlDeleteProgramDel>("glDeleteProgram");
            WglSwapIntervalEXTDel wglSwapInterval = LoadGl<WglSwapIntervalEXTDel>("wglSwapIntervalEXT");

            if (glCreateShader == null || glShaderSource == null || glCompileShader == null || glGetShaderiv == null ||
                glCreateProgram == null || glAttachShader == null || glLinkProgram == null || glGetProgramiv == null ||
                ses.GlUseProgram == null || glGetUniformLoc == null || ses.GlUniform1f == null || ses.GlUniform2f == null || ses.GlUniform1i == null)
            {
                ses.Error = "Driver OpenGL nao expoe shaders GLSL.";
                ses.Dispose();
                return ses;
            }

            if (wglSwapInterval != null) { try { wglSwapInterval(0); } catch { } }

            string vsSrc =
                "#version 120\n" +
                "varying vec2 vUv;\n" +
                "void main() {\n" +
                "    vUv = gl_Vertex.xy;\n" +
                "    gl_Position = vec4(gl_Vertex.xy, 0.0, 1.0);\n" +
                "}\n";

            string fsSrc =
                "#version 120\n" +
                "uniform float uTime;\n" +
                "uniform vec2 uRes;\n" +
                "uniform int uLevel;\n" +
                "varying vec2 vUv;\n" +
                "mat2 rot2(float a) { float c = cos(a); float s = sin(a); return mat2(c, -s, s, c); }\n" +
                "float sdFurTorus(vec3 p) {\n" +
                "    p.xz *= rot2(uTime * 0.85);\n" +
                "    p.xy *= rot2(uTime * 0.52);\n" +
                "    float baseD = length(vec2(length(p.xz) - 1.15, p.y)) - 0.43;\n" +
                "    float a1 = atan(p.z, p.x);\n" +
                "    float a2 = atan(p.y, length(p.xz) - 1.15);\n" +
                "    float fur = 0.0;\n" +
                "    for (int f = 0; f < 10; f++) {\n" +
                "        if (f >= uLevel) break;\n" +
                "        float k = 14.0 + float(f) * 9.0;\n" +
                "        fur += sin(a1 * k + sin(a2 * 18.0 + float(f))) * cos(a2 * k - uTime * 2.0) * 0.011;\n" +
                "    }\n" +
                "    return baseD + fur;\n" +
                "}\n" +
                "vec3 calcNormal(vec3 p) {\n" +
                "    float e = 0.004;\n" +
                "    return normalize(vec3(\n" +
                "        sdFurTorus(p + vec3(e,0,0)) - sdFurTorus(p - vec3(e,0,0)),\n" +
                "        sdFurTorus(p + vec3(0,e,0)) - sdFurTorus(p - vec3(0,e,0)),\n" +
                "        sdFurTorus(p + vec3(0,0,e)) - sdFurTorus(p - vec3(0,0,e))\n" +
                "    ));\n" +
                "}\n" +
                "void main() {\n" +
                "    vec2 uv = vUv * vec2(uRes.x / max(1.0, uRes.y), 1.0);\n" +
                "    vec3 ro = vec3(0.0, 0.0, 3.05);\n" +
                "    vec3 rd = normalize(vec3(uv, -1.65));\n" +
                "    float t = 0.0;\n" +
                "    bool hit = false;\n" +
                "    int maxSteps = 18 + uLevel * 4;\n" +
                "    for (int i = 0; i < 64; i++) {\n" +
                "        if (i >= maxSteps) break;\n" +
                "        vec3 p = ro + rd * t;\n" +
                "        float d = sdFurTorus(p);\n" +
                "        if (d < 0.0035) { hit = true; break; }\n" +
                "        if (t > 6.5) break;\n" +
                "        t += d * 0.72;\n" +
                "    }\n" +
                "    float rBg = length(uv);\n" +
                "    float ang = atan(uv.y, uv.x);\n" +
                "    float tun = 0.5 + 0.5 * sin(8.0 / (rBg + 0.12) - uTime * 4.0 + sin(ang * 10.0) * 1.4);\n" +
                "    vec3 col = mix(vec3(0.05, 0.07, 0.14), vec3(0.55, 0.22, 0.05), tun * 0.65);\n" +
                "    if (hit) {\n" +
                "        vec3 p = ro + rd * t;\n" +
                "        vec3 n = calcNormal(p);\n" +
                "        vec3 lDir = normalize(vec3(0.6, 0.8, 0.7));\n" +
                "        float diff = max(0.15, dot(n, lDir));\n" +
                "        float spec = pow(max(0.0, dot(reflect(-lDir, n), -rd)), 28.0);\n" +
                "        float rim = pow(1.0 - max(0.0, dot(n, -rd)), 2.5);\n" +
                "        float strand = 0.5 + 0.5 * sin(p.x * 42.0 + p.y * 38.0 + p.z * 45.0);\n" +
                "        vec3 furCol = mix(vec3(0.85, 0.28, 0.03), vec3(1.0, 0.78, 0.22), strand);\n" +
                "        col = furCol * diff + vec3(1.0, 0.85, 0.6) * spec * 0.75 + vec3(1.0, 0.45, 0.1) * rim * 0.6;\n" +
                "    }\n" +
                "    gl_FragColor = vec4(col, 1.0);\n" +
                "}\n";

            ses.Vs = CompileShaderSafe(glCreateShader, glShaderSource, glCompileShader, glGetShaderiv, GL_VERTEX_SHADER, vsSrc);
            ses.Fs = CompileShaderSafe(glCreateShader, glShaderSource, glCompileShader, glGetShaderiv, GL_FRAGMENT_SHADER, fsSrc);
            if (ses.Vs == 0 || ses.Fs == 0)
            {
                ses.Error = "Falha na compilacao do shader GLSL Fur-Torus.";
                ses.Dispose();
                return ses;
            }

            ses.Program = glCreateProgram();
            glAttachShader(ses.Program, ses.Vs);
            glAttachShader(ses.Program, ses.Fs);
            glLinkProgram(ses.Program);
            int linkOk;
            glGetProgramiv(ses.Program, GL_LINK_STATUS, out linkOk);
            if (linkOk == 0)
            {
                ses.Error = "Falha no link do programa GLSL.";
                ses.Dispose();
                return ses;
            }

            ses.LocTime = glGetUniformLoc(ses.Program, "uTime");
            ses.LocRes = glGetUniformLoc(ses.Program, "uRes");
            ses.LocLevel = glGetUniformLoc(ses.Program, "uLevel");
            ses.Valid = true;
            return ses;
        }

        private static bool PumpWindow(IntPtr hwnd)
        {
            WndMsg msg;
            while (PeekMessageW(out msg, IntPtr.Zero, 0, 0, 1u))
            {
                TranslateMessage(ref msg);
                DispatchMessageW(ref msg);
            }
            return IsWindow(hwnd);
        }

        private static void DrawFurFrame(GlSession ses, int width, int height, float timeSec, int level)
        {
            glViewport(0, 0, width, height);
            glClearColor(0.05f, 0.07f, 0.14f, 1.0f);
            glClear(GL_COLOR_BUFFER_BIT);
            ses.GlUseProgram(ses.Program);
            if (ses.LocTime >= 0) ses.GlUniform1f(ses.LocTime, timeSec);
            if (ses.LocRes >= 0) ses.GlUniform2f(ses.LocRes, (float)width, (float)height);
            if (ses.LocLevel >= 0) ses.GlUniform1i(ses.LocLevel, level);
            glBegin(GL_QUADS);
            glVertex2f(-1.0f, -1.0f);
            glVertex2f(1.0f, -1.0f);
            glVertex2f(1.0f, 1.0f);
            glVertex2f(-1.0f, 1.0f);
            glEnd();
            SwapBuffers(ses.Hdc);
            glFinish();
        }

        public static FurGlResult RunFurBenchmark(int width, int height, int durationSec)
        {
            FurGlResult res = new FurGlResult();
            res.Width = width;
            res.Height = height;

            Thread glThread = new Thread(() =>
            {
                GlSession ses = OpenFurSession(width, height, "FURYBENCH PRO - FurBench OpenGL (Estilo FurMark)");
                if (!ses.Valid)
                {
                    res.Success = false;
                    res.Notes = ses.Error;
                    return;
                }

                try
                {
                    res.Vendor = ses.Vendor;
                    res.Renderer = ses.Renderer;
                    res.GlVersion = ses.GlVersion;

                    int level = 3;
                    int maxLvl = level;
                    int reductions = 0;
                    List<double> frameMsList = new List<double>();

                    Stopwatch totalSw = Stopwatch.StartNew();
                    Stopwatch winSw = Stopwatch.StartNew();
                    Stopwatch frameSw = Stopwatch.StartNew();
                    int framesInWin = 0;

                    while (totalSw.Elapsed.TotalSeconds < durationSec)
                    {
                        if (!PumpWindow(ses.Hwnd)) break;

                        frameSw.Restart();
                        DrawFurFrame(ses, width, height, (float)totalSw.Elapsed.TotalSeconds, level);
                        frameSw.Stop();

                        double fms = Math.Max(0.05, frameSw.Elapsed.TotalMilliseconds);
                        frameMsList.Add(fms);
                        framesInWin++;

                        // Protecao anti-TDR imediata
                        if (fms > 220.0 && level > 1)
                        {
                            level = Math.Max(1, level - 2);
                            reductions++;
                        }

                        if (winSw.Elapsed.TotalSeconds >= 2.0)
                        {
                            double wSec = Math.Max(0.1, winSw.Elapsed.TotalSeconds);
                            double fps = framesInWin / wSec;

                            if (fps >= 110.0 && level < 10) level = Math.Min(10, level + 2);
                            else if (fps >= 55.0 && level < 10) level++;
                            else if (fps < 18.0 && level > 1)
                            {
                                level--;
                                reductions++;
                            }

                            if (level > maxLvl) maxLvl = level;

                            FurGlSample smp = new FurGlSample();
                            smp.ElapsedSec = Math.Round(totalSw.Elapsed.TotalSeconds, 1);
                            smp.Fps = Math.Round(fps, 1);
                            smp.FrameMs = Math.Round(1000.0 / Math.Max(0.1, fps), 2);
                            smp.ShaderLevel = level;
                            res.Samples.Add(smp);

                            double rem = Math.Max(0.0, durationSec - totalSw.Elapsed.TotalSeconds);
                            SetWindowTextW(ses.Hwnd, string.Format(
                                "FurBench OpenGL ({0}) | Nv {1}/10 | {2:0.0} FPS | Restam {3:0}s",
                                res.Renderer, level, fps, rem));

                            framesInWin = 0;
                            winSw.Restart();
                        }
                    }

                    totalSw.Stop();
                    res.DurationSec = Math.Round(totalSw.Elapsed.TotalSeconds, 2);

                    if (frameMsList.Count > 0)
                    {
                        double sumMs = 0;
                        double minMs = 99999.0;
                        double maxMs = 0;
                        for (int i = 0; i < frameMsList.Count; i++)
                        {
                            double v = frameMsList[i];
                            sumMs += v;
                            if (v < minMs) minMs = v;
                            if (v > maxMs) maxMs = v;
                        }
                        frameMsList.Sort();
                        int idx99 = Math.Min(frameMsList.Count - 1, (int)(frameMsList.Count * 0.99));
                        double p99Ms = frameMsList[idx99];

                        res.AvgFrameMs = Math.Round(sumMs / frameMsList.Count, 2);
                        res.AvgFps = Math.Round(frameMsList.Count / Math.Max(0.1, totalSw.Elapsed.TotalSeconds), 1);
                        res.MaxFps = Math.Round(1000.0 / Math.Max(0.05, minMs), 1);
                        res.MinFps = Math.Round(1000.0 / Math.Max(0.05, maxMs), 1);
                        res.P1LowFps = Math.Round(1000.0 / Math.Max(0.05, p99Ms), 1);
                    }

                    double lvlAcc = 0;
                    for (int i = 0; i < res.Samples.Count; i++) lvlAcc += res.Samples[i].ShaderLevel;
                    res.AvgLevel = res.Samples.Count > 0 ? Math.Round(lvlAcc / res.Samples.Count, 1) : level;
                    res.MaxLevel = maxLvl;
                    res.Reductions = reductions;

                    if (res.Samples.Count >= 3)
                    {
                        FurGlSample sFirst = res.Samples[0];
                        FurGlSample sLast = res.Samples[res.Samples.Count - 1];
                        double eFirst = sFirst.Fps * (1.0 + sFirst.ShaderLevel * 0.35);
                        double eLast = sLast.Fps * (1.0 + sLast.ShaderLevel * 0.35);
                        res.GpuThermalStabilityPct = eFirst > 0 ? Math.Round(Math.Min(100.0, (eLast / eFirst) * 100.0), 1) : 100.0;
                    }
                    else
                    {
                        res.GpuThermalStabilityPct = 100.0;
                    }

                    res.FurScore = Math.Round(res.AvgFps * (1.0 + res.AvgLevel * 0.45) * 10.0, 0);
                    res.Success = true;
                    res.Notes = "FurBench OpenGL concluido com sucesso.";
                }
                catch (Exception ex)
                {
                    res.Success = false;
                    res.Notes = "Erro no loop OpenGL: " + ex.Message;
                }
                finally
                {
                    ses.Dispose();
                }
            });

            glThread.SetApartmentState(ApartmentState.STA);
            glThread.IsBackground = true;
            glThread.Start();
            if (!glThread.Join((durationSec + 10) * 1000))
            {
                res.Success = false;
                res.Notes = "Timeout no FurBench OpenGL.";
            }
            return res;
        }

        public static void RunStressLoop(int width, int height, Func<bool> keepRunning, Func<int> getCpuLoadPct, Action<double, int, bool> reportStats)
        {
            GlSession ses = OpenFurSession(width, height, "Estresse Combinado GPU OpenGL (Fur-Torus)");
            if (!ses.Valid)
            {
                reportStats(0.0, 0, false);
                return;
            }

            try
            {
                int level = 3;
                Stopwatch totalSw = Stopwatch.StartNew();
                Stopwatch winSw = Stopwatch.StartNew();
                Stopwatch frameSw = Stopwatch.StartNew();
                int frames = 0;

                while (keepRunning() && PumpWindow(ses.Hwnd))
                {
                    int targetCpuPct = getCpuLoadPct();
                    if (targetCpuPct < 50 && level > 2) level = Math.Max(1, level - 1);

                    frameSw.Restart();
                    DrawFurFrame(ses, width, height, (float)totalSw.Elapsed.TotalSeconds, level);
                    frameSw.Stop();

                    double fms = frameSw.Elapsed.TotalMilliseconds;
                    frames++;
                    if (fms > 220.0 && level > 1)
                    {
                        level = Math.Max(1, level - 2);
                        reportStats(1000.0 / fms, level, true);
                    }

                    if (winSw.Elapsed.TotalSeconds >= 1.5)
                    {
                        double fps = frames / Math.Max(0.1, winSw.Elapsed.TotalSeconds);
                        bool hitLimit = false;
                        if (fps >= 45.0 && targetCpuPct >= 80 && level < 10) level++;
                        else if (fps < 14.0 && level > 1)
                        {
                            level--;
                            hitLimit = true;
                        }
                        reportStats(Math.Round(fps, 1), level, hitLimit);
                        SetWindowTextW(ses.Hwnd, string.Format("Estresse Combinado Full-System | GPU Nv {0}/10 | {1:0.0} FPS", level, fps));
                        frames = 0;
                        winSw.Restart();
                    }

                    // Pequena folga se sistema pediu reducao forte
                    if (targetCpuPct < 60) Thread.Sleep(15);
                }
            }
            catch { }
            finally
            {
                ses.Dispose();
            }
        }
    }

    // =========================================================================
    // MOTOR DE ESTRESSE SUSTENTADO ADAPTATIVO EM MALHA FECHADA (CPU+GPU+RAM+DISCO)
    // =========================================================================
    public class AdaptiveStressEngine : IDisposable
    {
        private volatile bool _running = false;
        private volatile int _currentLoadPct = 85;
        private volatile int _targetRamBlocks = 2;
        private volatile bool _oomHit = false;
        private long _opsCounter = 0;
        private double _lastDiskOpMs = 0;

        private readonly object _jitterLock = new object();
        private double _tickMaxJitterMs = 0;
        private double _tickJitterSumMs = 0;
        private int _tickJitterCount = 0;

        private readonly object _ramLock = new object();
        private readonly List<byte[]> _ramHold = new List<byte[]>();

        private readonly List<Thread> _threads = new List<Thread>();
        private string _workDir;
        private long _totalRamBytes;
        private bool _is64Bit;
        private int _maxRamBlocks;

        private long _prevIdle, _prevKernel, _prevUser;
        private Stopwatch _tickSw;
        private double _peakOpsPerSec = 0;
        private double _lastReductionSec = -100.0;
        private int _healthyTicks = 0;
        private int _throttleDropTicks = 0;

        private readonly List<StressSample> _samples = new List<StressSample>();
        private readonly List<string> _events = new List<string>();
        private int _reductions = 0;
        private int _recoveries = 0;
        private int _minLoadPct = 100;
        private double _peakRamMB = 0;
        private double _maxRamPct = 0;
        private double _worstJitterMs = 0;
        private double _maxDiskOpMs = 0;
        private bool _sawCpuJitter = false;
        private bool _sawRamLimit = false;
        private bool _sawDiskLimit = false;
        private bool _sawThrottle = false;

        private bool _gpuStressEnabled = false;
        private bool _heavyMode = false;
        private volatile int _gpuLevel = 3;
        private volatile float _gpuFps = 0.0f;
        private volatile bool _gpuLimitFlag = false;
        private double _gpuFpsSum = 0;
        private int _gpuFpsSamples = 0;
        private int _maxGpuLevel = 0;
        private int _gpuReductions = 0;

        public void Start(string workDir, long totalRamBytes)
        {
            Start(workDir, totalRamBytes, false, false);
        }

        public void Start(string workDir, long totalRamBytes, bool enableGpuStress)
        {
            Start(workDir, totalRamBytes, enableGpuStress, false);
        }

        public void Start(string workDir, long totalRamBytes, bool enableGpuStress, bool heavyMode)
        {
            _workDir = workDir;
            _totalRamBytes = totalRamBytes;
            _is64Bit = (IntPtr.Size == 8);
            _gpuStressEnabled = enableGpuStress;
            _heavyMode = heavyMode;
            _currentLoadPct = heavyMode ? 95 : 85;
            Directory.CreateDirectory(_workDir);

            double ramFracCap = heavyMode ? 0.74 : 0.60;
            long maxCapGb = heavyMode ? 24L : 16L;
            long maxHoldBytes = _is64Bit
                ? Math.Min(maxCapGb * 1024 * 1024 * 1024, (long)(totalRamBytes * ramFracCap))
                : 512L * 1024 * 1024;
            _maxRamBlocks = (int)Math.Max(1L, maxHoldBytes / (128L * 1024 * 1024));
            double initFrac = heavyMode ? 0.42 : 0.25;
            _targetRamBlocks = Math.Min(_maxRamBlocks, Math.Max(2, (int)((totalRamBytes * initFrac) / (128L * 1024 * 1024))));

            long[] t0 = Runner.GetCpuSystemTimes();
            _prevIdle = t0[0]; _prevKernel = t0[1]; _prevUser = t0[2];
            _tickSw = Stopwatch.StartNew();
            _running = true;

            int cpuThreads = Math.Max(1, Environment.ProcessorCount);
            for (int t = 0; t < cpuThreads; t++)
            {
                int tid = t;
                Thread th = new Thread(() => CpuWorker(tid, cpuThreads));
                th.IsBackground = true;
                th.Priority = ThreadPriority.BelowNormal;
                th.Start();
                _threads.Add(th);
            }

            Thread ramTh = new Thread(RamWorker);
            ramTh.IsBackground = true;
            ramTh.Priority = ThreadPriority.BelowNormal;
            ramTh.Start();
            _threads.Add(ramTh);

            Thread diskTh = new Thread(DiskWorker);
            diskTh.IsBackground = true;
            diskTh.Priority = ThreadPriority.BelowNormal;
            diskTh.Start();
            _threads.Add(diskTh);

            Thread wdTh = new Thread(WatchdogWorker);
            wdTh.IsBackground = true;
            wdTh.Priority = ThreadPriority.AboveNormal;
            wdTh.Start();
            _threads.Add(wdTh);

            if (enableGpuStress)
            {
                int gW = heavyMode ? 1024 : 760;
                int gH = heavyMode ? 600 : 440;
                Thread gpuTh = new Thread(() =>
                {
                    FurGlRunner.RunStressLoop(
                        gW, gH,
                        () => _running,
                        () => _currentLoadPct,
                        (fps, lvl, hitLimit) =>
                        {
                            _gpuFps = (float)fps;
                            _gpuLevel = lvl;
                            if (hitLimit) _gpuLimitFlag = true;
                        });
                });
                gpuTh.SetApartmentState(ApartmentState.STA);
                gpuTh.IsBackground = true;
                gpuTh.Start();
                _threads.Add(gpuTh);
            }

            _events.Add(heavyMode
                ? "00:00 - Inicio do estresse PESADO EXTREMO adaptativo em 95% de carga alvo."
                : "00:00 - Inicio do estresse corporativo adaptativo em 85% de carga alvo.");
        }

        private void CpuWorker(int tid, int totalThreads)
        {
            int matN = _heavyMode ? 64 : 48;
            int trigLoops = _heavyMode ? 650 : 380;
            int bufSize = _heavyMode ? 32768 : 16384;
            double[] matA = new double[matN * matN];
            double[] matB = new double[matN * matN];
            double[] matC = new double[matN * matN];
            for (int i = 0; i < matA.Length; i++)
            {
                matA[i] = ((i + tid) % 53) * 0.021 + 0.1;
                matB[i] = ((i * 5 + tid) % 47) * 0.019 + 0.2;
            }
            byte[] buf = new byte[bufSize];
            for (int i = 0; i < buf.Length; i++) buf[i] = (byte)((i + tid) & 0xFF);
            byte[] encBuf = new byte[bufSize + 32];
            byte[] aesKey = new byte[32];
            byte[] aesIv = new byte[16];
            for (int i = 0; i < 32; i++) aesKey[i] = (byte)(i + tid);

            using (SHA256 sha = SHA256.Create())
            using (Aes aes = Aes.Create())
            {
                aes.KeySize = 256;
                aes.Key = aesKey;
                aes.IV = aesIv;
                using (ICryptoTransform enc = aes.CreateEncryptor())
                {
                    int iter = 0;
                    Stopwatch swDuty = Stopwatch.StartNew();
                    while (_running)
                    {
                        int pct = _currentLoadPct;
                        int active = Math.Max(1, (int)Math.Ceiling(totalThreads * (pct / 100.0)));
                        if (tid >= active)
                        {
                            Thread.Sleep(60);
                            swDuty.Restart();
                            continue;
                        }

                        for (int i = 0; i < matN; i++)
                        {
                            int r = i * matN;
                            for (int k = 0; k < matN; k++)
                            {
                                double aik = matA[r + k];
                                int bk = k * matN;
                                for (int j = 0; j < matN; j++) matC[r + j] += aik * matB[bk + j];
                            }
                        }
                        double acc = matC[(iter * 7) % matC.Length] * 0.0001;
                        for (int k = 0; k < trigLoops; k++)
                        {
                            acc += Math.Sqrt(Math.Abs(Math.Sin(k * 0.13 + acc) * Math.Cos(k * 0.07)));
                        }
                        buf[0] = (byte)(iter & 0xFF);
                        buf[1] = (byte)(acc);
                        sha.ComputeHash(buf);
                        enc.TransformBlock(buf, 0, buf.Length, encBuf, 0);

                        iter++;
                        Interlocked.Increment(ref _opsCounter);

                        // Aplica duty-cycle apenas em janela de ~90ms para evitar quantizacao de 15ms do Thread.Sleep
                        if (pct < 100 && swDuty.ElapsedMilliseconds >= 90)
                        {
                            double workMs = swDuty.Elapsed.TotalMilliseconds;
                            int sleepMs = (int)Math.Min(180.0, Math.Max(1.0, workMs * ((100.0 - pct) / Math.Max(10.0, pct))));
                            if (sleepMs >= 12) Thread.Sleep(sleepMs);
                            swDuty.Restart();
                        }
                    }
                }
            }
        }

        private void RamWorker()
        {
            int blockSize = 128 * 1024 * 1024;
            int touchCursor = 0;
            double minFreeRatio = _heavyMode ? 0.12 : 0.16;
            int touchStride = _heavyMode ? 8192 : 16384;
            while (_running)
            {
                try
                {
                    long[] mem = Runner.GetMemoryBytes();
                    long avail = mem[1];
                    long minFreeReserve = Math.Max(1024L * 1024 * 1024, (long)(_totalRamBytes * minFreeRatio));

                    lock (_ramLock)
                    {
                        while (_ramHold.Count > _targetRamBlocks && _ramHold.Count > 0)
                        {
                            _ramHold.RemoveAt(_ramHold.Count - 1);
                        }

                        if (_ramHold.Count < _targetRamBlocks && _ramHold.Count < _maxRamBlocks && avail > (minFreeReserve + 256L * 1024 * 1024))
                        {
                            byte[] blk = new byte[blockSize];
                            for (int p = 0; p < blockSize; p += 4096) blk[p] = (byte)((p >> 12) & 0xFF);
                            _ramHold.Add(blk);
                        }

                        if (_ramHold.Count > 0)
                        {
                            byte[] cur = _ramHold[touchCursor % _ramHold.Count];
                            for (int p = 0; p < cur.Length; p += touchStride)
                            {
                                cur[p] = (byte)(cur[p] + 1);
                            }
                            touchCursor++;
                        }
                    }
                }
                catch (OutOfMemoryException)
                {
                    _oomHit = true;
                    lock (_ramLock)
                    {
                        if (_ramHold.Count > 0) _ramHold.RemoveAt(_ramHold.Count - 1);
                        _targetRamBlocks = Math.Max(1, _ramHold.Count);
                    }
                    GC.Collect(2, GCCollectionMode.Forced, false);
                }
                catch { }
                Thread.Sleep(_heavyMode ? 110 : 180);
            }
        }

        private void DiskWorker()
        {
            string stressFile = Path.Combine(_workDir, "stress_sustained_io.bin");
            int chunk4M = 4 * 1024 * 1024;
            int totalChunks = _heavyMode ? 64 : 16;
            byte[] buf = new byte[chunk4M];
            Random rng = new Random(909);
            rng.NextBytes(buf);
            byte[] k4 = new byte[4096];

            try
            {
                using (FileStream fs = new FileStream(stressFile, FileMode.Create, FileAccess.Write, FileShare.None, chunk4M, FileOptions.WriteThrough))
                {
                    for (int i = 0; i < totalChunks; i++)
                    {
                        if (!_running) break;
                        fs.Write(buf, 0, chunk4M);
                    }
                }

                while (_running)
                {
                    Stopwatch sw = Stopwatch.StartNew();
                    try
                    {
                        using (FileStream fs = new FileStream(stressFile, FileMode.Open, FileAccess.ReadWrite, FileShare.None, 4096, FileOptions.WriteThrough | FileOptions.RandomAccess))
                        {
                            long fileLen = fs.Length;
                            int wLoops = _heavyMode ? 2 : 1;
                            for (int wl = 0; wl < wLoops; wl++)
                            {
                                long blockPos = ((long)rng.Next(0, Math.Max(1, totalChunks - 1))) * chunk4M;
                                if (blockPos + chunk4M <= fileLen)
                                {
                                    fs.Seek(blockPos, SeekOrigin.Begin);
                                    fs.Write(buf, 0, chunk4M);
                                }
                            }
                            int qLoops = _heavyMode ? 48 : 24;
                            long maxPage = Math.Max(1L, (fileLen / 4096L) - 2L);
                            for (int q = 0; q < qLoops; q++)
                            {
                                long p4 = ((long)(rng.NextDouble() * maxPage)) * 4096L;
                                if (p4 + 4096 <= fileLen)
                                {
                                    fs.Seek(p4, SeekOrigin.Begin);
                                    fs.Read(k4, 0, 4096);
                                }
                            }
                        }
                    }
                    catch { }
                    sw.Stop();
                    _lastDiskOpMs = sw.Elapsed.TotalMilliseconds;

                    int pct = _currentLoadPct;
                    int basePause = _heavyMode ? Math.Max(35, (105 - pct) * 5) : Math.Max(80, (105 - pct) * 8);
                    if (_lastDiskOpMs > 800.0) basePause += 350;
                    Thread.Sleep(basePause);
                }
            }
            finally
            {
                try { if (File.Exists(stressFile)) File.Delete(stressFile); } catch { }
            }
        }

        private void WatchdogWorker()
        {
            Stopwatch sw = new Stopwatch();
            while (_running)
            {
                sw.Restart();
                Thread.Sleep(50);
                sw.Stop();
                double jitter = Math.Max(0.0, sw.Elapsed.TotalMilliseconds - 50.0);
                lock (_jitterLock)
                {
                    if (jitter > _tickMaxJitterMs) _tickMaxJitterMs = jitter;
                    _tickJitterSumMs += jitter;
                    _tickJitterCount++;
                }
            }
        }

        public StressSample CollectSample(double elapsedSec)
        {
            double dt = Math.Max(0.2, _tickSw.Elapsed.TotalSeconds);
            _tickSw.Restart();

            long ops = Interlocked.Exchange(ref _opsCounter, 0);
            double opsPerSec = ops / dt;

            long[] curT = Runner.GetCpuSystemTimes();
            long dIdle = curT[0] - _prevIdle;
            long dKernel = curT[1] - _prevKernel;
            long dUser = curT[2] - _prevUser;
            _prevIdle = curT[0]; _prevKernel = curT[1]; _prevUser = curT[2];
            long totalSys = dKernel + dUser;
            double cpuPct = (totalSys > 0) ? Math.Min(100.0, Math.Max(0.0, ((totalSys - dIdle) * 100.0) / totalSys)) : 0.0;

            long[] mem = Runner.GetMemoryBytes();
            double ramTotal = Math.Max(1.0, (double)mem[0]);
            double ramAvail = (double)mem[1];
            double ramUsedMb = (ramTotal - ramAvail) / (1024.0 * 1024.0);
            double ramPct = ((ramTotal - ramAvail) * 100.0) / ramTotal;

            double maxJitter, avgJitter;
            lock (_jitterLock)
            {
                maxJitter = _tickMaxJitterMs;
                avgJitter = _tickJitterCount > 0 ? (_tickJitterSumMs / _tickJitterCount) : 0.0;
                _tickMaxJitterMs = 0;
                _tickJitterSumMs = 0;
                _tickJitterCount = 0;
            }
            double diskMs = _lastDiskOpMs;
            bool oomNow = _oomHit;
            _oomHit = false;

            if (ramUsedMb > _peakRamMB) _peakRamMB = ramUsedMb;
            if (ramPct > _maxRamPct) _maxRamPct = ramPct;
            if (maxJitter > _worstJitterMs) _worstJitterMs = maxJitter;
            if (diskMs > _maxDiskOpMs) _maxDiskOpMs = diskMs;

            if (elapsedSec >= 6.0 && _currentLoadPct >= 90 && opsPerSec > _peakOpsPerSec)
            {
                _peakOpsPerSec = opsPerSec;
            }
            if (_peakOpsPerSec <= 0.0) _peakOpsPerSec = Math.Max(1.0, opsPerSec);

            double expectedFactor = _currentLoadPct / 100.0;
            double adjustedPeak = _peakOpsPerSec * Math.Max(0.2, expectedFactor);
            double normPct = Math.Min(110.0, (opsPerSec / adjustedPeak) * 100.0);
            if (_currentLoadPct >= 95 && elapsedSec > 12.0 && normPct < 72.0) _throttleDropTicks++;
            else _throttleDropTicks = 0;

            int oldLoad = _currentLoadPct;
            int newLoad = oldLoad;
            string actionNote = "Estavel";
            string timeTag = string.Format("{0:00}:{1:00}", (int)(elapsedSec / 60), (int)(elapsedSec % 60));

            bool strongOverload = (maxJitter > 300.0 || ramPct >= 88.0 || diskMs > 2500.0 || oomNow);
            bool modOverload = (!strongOverload) && (maxJitter > 140.0 || ramPct >= 84.0 || diskMs > 1200.0 || _throttleDropTicks >= 2);

            if (strongOverload)
            {
                newLoad = Math.Max(20, oldLoad - 15);
                _lastReductionSec = elapsedSec;
                _healthyTicks = 0;
                _throttleDropTicks = 0;

                List<string> reasons = new List<string>();
                if (maxJitter > 300.0) { reasons.Add(string.Format("Latencia/Jitter {0:0}ms", maxJitter)); _sawCpuJitter = true; }
                if (ramPct >= 88.0 || oomNow)
                {
                    reasons.Add(string.Format("RAM {0:0}%", ramPct));
                    _sawRamLimit = true;
                    lock (_ramLock) { _targetRamBlocks = Math.Max(1, _targetRamBlocks - 2); }
                }
                if (diskMs > 2500.0) { reasons.Add(string.Format("Disco {0:0}ms", diskMs)); _sawDiskLimit = true; }
                string rTxt = string.Join(", ", reasons.ToArray());
                actionNote = string.Format("REDUCAO FORTE ({0}%->{1}%): {2}", oldLoad, newLoad, rTxt);
                if (newLoad < oldLoad)
                {
                    _reductions++;
                    _events.Add(string.Format("{0} - Carga reduzida de {1}% -> {2}% ({3})", timeTag, oldLoad, newLoad, rTxt));
                }
            }
            else if (modOverload)
            {
                newLoad = Math.Max(20, oldLoad - 8);
                _lastReductionSec = elapsedSec;
                _healthyTicks = 0;
                _throttleDropTicks = 0;

                List<string> reasons = new List<string>();
                if (maxJitter > 140.0) { reasons.Add(string.Format("Jitter {0:0}ms", maxJitter)); _sawCpuJitter = true; }
                if (ramPct >= 84.0)
                {
                    reasons.Add(string.Format("RAM {0:0}%", ramPct));
                    _sawRamLimit = true;
                    lock (_ramLock) { _targetRamBlocks = Math.Max(1, _targetRamBlocks - 1); }
                }
                if (diskMs > 1200.0) { reasons.Add(string.Format("Disco {0:0}ms", diskMs)); _sawDiskLimit = true; }
                if (reasons.Count == 0) { reasons.Add("Queda de vazao/Throttling"); _sawThrottle = true; }

                string rTxt = string.Join(", ", reasons.ToArray());
                actionNote = string.Format("REDUCAO ({0}%->{1}%): {2}", oldLoad, newLoad, rTxt);
                if (newLoad < oldLoad)
                {
                    _reductions++;
                    _events.Add(string.Format("{0} - Carga reduzida de {1}% -> {2}% ({3})", timeTag, oldLoad, newLoad, rTxt));
                }
            }
            else
            {
                bool isClean = (maxJitter < 65.0 && ramPct < 78.0 && diskMs < 400.0);
                if (isClean)
                {
                    _healthyTicks++;
                    if (oldLoad < 100 && ((elapsedSec <= 9.0) || (_healthyTicks >= 2 && (elapsedSec - _lastReductionSec) >= 9.0)))
                    {
                        newLoad = Math.Min(100, oldLoad + 5);
                        if (_targetRamBlocks < _maxRamBlocks && ramPct < 72.0) _targetRamBlocks++;
                        _healthyTicks = 0;
                        _recoveries++;
                        actionNote = string.Format("SUBIDA ({0}%->{1}%)", oldLoad, newLoad);
                        _events.Add(string.Format("{0} - Carga elevada de {1}% -> {2}% (sistema estavel)", timeTag, oldLoad, newLoad));
                    }
                }
                else
                {
                    _healthyTicks = 0;
                }
            }

            _currentLoadPct = newLoad;
            if (newLoad < _minLoadPct) _minLoadPct = newLoad;

            double curGpuFps = _gpuFps;
            int curGpuLvl = _gpuLevel;
            if (_gpuLimitFlag)
            {
                _gpuReductions++;
                _gpuLimitFlag = false;
                _events.Add(string.Format("{0} - GPU OpenGL reduziu shader para nivel {1}/10 ({2:0.0} FPS)", timeTag, curGpuLvl, curGpuFps));
            }
            if (curGpuFps > 0.0)
            {
                _gpuFpsSum += curGpuFps;
                _gpuFpsSamples++;
            }
            if (curGpuLvl > _maxGpuLevel) _maxGpuLevel = curGpuLvl;

            StressSample smp = new StressSample();
            smp.ElapsedSec = Math.Round(elapsedSec, 1);
            smp.LoadPct = newLoad;
            smp.CpuPct = Math.Round(cpuPct, 1);
            smp.RamPct = Math.Round(ramPct, 1);
            smp.RamFreeMB = Math.Round(ramAvail / (1024.0 * 1024.0), 0);
            smp.ThroughputOpsPerSec = Math.Round(opsPerSec, 1);
            smp.NormThroughputPct = Math.Round(normPct, 1);
            smp.MaxJitterMs = Math.Round(maxJitter, 1);
            smp.AvgJitterMs = Math.Round(avgJitter, 1);
            smp.DiskOpMs = Math.Round(diskMs, 1);
            smp.GpuFps = curGpuFps;
            smp.GpuLevel = curGpuLvl;
            smp.ActionNote = actionNote;
            _samples.Add(smp);
            return smp;
        }

        public StressSummary Finish()
        {
            Stop();

            StressSummary sum = new StressSummary();
            sum.Samples = new List<StressSample>(_samples);
            sum.Events = new List<string>(_events);
            sum.ReductionsCount = _reductions;
            sum.RecoveriesCount = _recoveries;
            sum.MinLoadPct = _minLoadPct;
            sum.PeakOpsPerSec = Math.Round(_peakOpsPerSec, 1);
            sum.PeakRamMB = Math.Round(_peakRamMB, 0);
            sum.MaxRamPct = Math.Round(_maxRamPct, 1);
            sum.WorstJitterMs = Math.Round(_worstJitterMs, 1);
            sum.MaxDiskOpMs = Math.Round(_maxDiskOpMs, 1);
            sum.GpuStressEnabled = _gpuStressEnabled;
            sum.AvgGpuFps = _gpuFpsSamples > 0 ? Math.Round(_gpuFpsSum / _gpuFpsSamples, 1) : 0.0;
            sum.MaxGpuLevel = _maxGpuLevel;
            sum.GpuReductions = _gpuReductions;

            if (_samples.Count > 0)
            {
                double loadAcc = 0;
                for (int i = 0; i < _samples.Count; i++) loadAcc += _samples[i].LoadPct;
                sum.AvgLoadPct = Math.Round(loadAcc / _samples.Count, 1);
                sum.DurationSec = _samples[_samples.Count - 1].ElapsedSec;

                // Estabilidade termica comparando eficiencia normalizada no fim vs inicio (evita distorcao da rampa)
                List<double> normSeries = new List<double>();
                for (int i = 0; i < _samples.Count; i++)
                {
                    if (_samples[i].LoadPct >= 85 && _samples[i].ElapsedSec >= 6.0)
                    {
                        normSeries.Add(_samples[i].ThroughputOpsPerSec / Math.Max(20.0, (double)_samples[i].LoadPct));
                    }
                }
                if (normSeries.Count >= 4)
                {
                    double earlyPeak = 0;
                    int earlyCount = Math.Max(1, normSeries.Count / 2);
                    for (int i = 0; i < earlyCount; i++)
                    {
                        if (normSeries[i] > earlyPeak) earlyPeak = normSeries[i];
                    }
                    int tailN = Math.Min(3, normSeries.Count);
                    double tailAvg = 0;
                    for (int i = normSeries.Count - tailN; i < normSeries.Count; i++) tailAvg += normSeries[i];
                    tailAvg /= tailN;
                    sum.EndOpsPerSec = _samples[_samples.Count - 1].ThroughputOpsPerSec;
                    sum.ThermalStabilityPct = earlyPeak > 0
                        ? Math.Round(Math.Min(100.0, (tailAvg / earlyPeak) * 100.0), 1)
                        : 100.0;
                }
                else
                {
                    sum.EndOpsPerSec = _samples[_samples.Count - 1].ThroughputOpsPerSec;
                    sum.ThermalStabilityPct = 100.0;
                }
            }
            else
            {
                sum.AvgLoadPct = 100.0;
                sum.ThermalStabilityPct = 100.0;
            }

            if (_sawCpuJitter) sum.Bottlenecks.Add("CPU / Escalonador apresentou picos de latencia sob carga maxima");
            if (_sawRamLimit) sum.Bottlenecks.Add("Memoria RAM atingiu limite operacional (>84%) — controlador reduziu alocacao");
            if (_sawDiskLimit) sum.Bottlenecks.Add("Disco interno saturou sob I/O concorrente (>1200 ms por operacao)");
            if (_sawThrottle) sum.Bottlenecks.Add("Reducao de vazao sustentada por provavel Thermal Throttling / limite TDP");
            if (sum.Bottlenecks.Count == 0) sum.Bottlenecks.Add("Nenhum gargalo critico detectado — carga sustentada mantida sem reducao de nivel.");

            return sum;
        }

        public void Stop()
        {
            _running = false;
            for (int i = 0; i < _threads.Count; i++)
            {
                try { _threads[i].Join(1500); } catch { }
            }
            _threads.Clear();
            lock (_ramLock) { _ramHold.Clear(); }
            GC.Collect();
            GC.WaitForPendingFinalizers();
        }

        public void Dispose()
        {
            Stop();
        }
    }
}
"@

if ($PrepararTudo -and -not $SomenteAuditoria) {
    $prepScript = Join-Path $ScriptDir "preparar_kit.ps1"
    if (Test-Path -LiteralPath $prepScript) {
        Write-Sec "0/8 - Provisionando kit completo (Ferramentas Portateis + Massa de Dados)"
        try {
            $prepArgs = @{ Acao = "Tudo" }
            if (-not [string]::IsNullOrWhiteSpace($PastaCentral)) { $prepArgs.PastaCentral = $PastaCentral }
            if (-not [string]::IsNullOrWhiteSpace($UrlPesados))   { $prepArgs.UrlPesados   = $UrlPesados }
            & $prepScript @prepArgs
        } catch {
            Write-Warn "Preparacao automatica parcial: $($_.Exception.Message) (prosseguindo com os itens disponiveis)."
        }
        $BenchStartTime = Get-Date
    }
}

$Gpu3dAvailable = $false
$RenderTier = 0
$MaxTextureSize = "Desconhecido"
if (-not $SomenteAuditoria) {
    Write-Sec "1/8 - Carregando motores de benchmark (.NET + GPU DirectX)"
    Add-Type -TypeDefinition $coreCsharp -ReferencedAssemblies @("System.IO.Compression", "System.IO.Compression.FileSystem")
    Write-Ok "Motor principal KitBench.Core compilado."

    # Tenta carregar modulo opcional WPF 3D DirectX
    if (-not $NoGui) {
        try {
            Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase, System.Xaml -ErrorAction Stop
            $RenderTier = [System.Windows.Media.RenderCapability]::Tier -shr 16
            $mts = [System.Windows.Media.RenderCapability]::MaxHardwareTextureSize
            $MaxTextureSize = "$($mts.Width)x$($mts.Height)"

            $wpfRefs = @(
                ([System.Windows.Controls.Viewport3D].Assembly.Location),
                ([System.Windows.Media.Media3D.MeshGeometry3D].Assembly.Location),
                ([System.Windows.DependencyObject].Assembly.Location),
                ([System.Xaml.XamlReader].Assembly.Location)
            )

            $gpuCsharp = @"
using System;
using System.Diagnostics;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Media3D;
using System.Windows.Threading;

namespace KitBench
{
    public class Gpu3dResult
    {
        public bool Success;
        public int RenderTier;
        public int MaxFluidTriangles;
        public int PeakTriangles;
        public double AvgFpsAtPeak;
        public double MinFrameTimeMs;
        public string Notes;
    }

    public static class Gpu3dRunner
    {
        private static MeshGeometry3D BuildParametricMesh(int gridN)
        {
            MeshGeometry3D mesh = new MeshGeometry3D();
            Point3DCollection pts = new Point3DCollection(gridN * gridN);
            Vector3DCollection norms = new Vector3DCollection(gridN * gridN);
            Int32Collection indices = new Int32Collection((gridN - 1) * (gridN - 1) * 6);

            for (int j = 0; j < gridN; j++)
            {
                double v = (j / (double)(gridN - 1)) * Math.PI * 2.0;
                for (int i = 0; i < gridN; i++)
                {
                    double u = (i / (double)(gridN - 1)) * Math.PI * 2.0;
                    double r = 2.2 + 0.75 * Math.Cos(v * 3.0 + u);
                    double x = r * Math.Cos(u);
                    double y = 0.75 * Math.Sin(v * 3.0 + u);
                    double z = r * Math.Sin(u);
                    pts.Add(new Point3D(x, y, z));
                    Vector3D n = new Vector3D(Math.Cos(u), Math.Sin(v), Math.Sin(u));
                    n.Normalize();
                    norms.Add(n);
                }
            }

            for (int j = 0; j < gridN - 1; j++)
            {
                for (int i = 0; i < gridN - 1; i++)
                {
                    int i0 = j * gridN + i;
                    int i1 = i0 + 1;
                    int i2 = i0 + gridN;
                    int i3 = i2 + 1;
                    indices.Add(i0); indices.Add(i2); indices.Add(i1);
                    indices.Add(i1); indices.Add(i2); indices.Add(i3);
                }
            }

            mesh.Positions = pts;
            mesh.Normals = norms;
            mesh.TriangleIndices = indices;
            mesh.Freeze();
            return mesh;
        }

        public static Gpu3dResult RunViewportBench(int durationSeconds)
        {
            Gpu3dResult res = new Gpu3dResult();
            res.RenderTier = RenderCapability.Tier >> 16;

            Thread sta = new Thread(() =>
            {
                try
                {
                    int[] stepsGrid = new int[] { 91, 156, 236, 333, 425, 511 };
                    int[] stepsTris = new int[stepsGrid.Length];
                    for (int k = 0; k < stepsGrid.Length; k++)
                    {
                        stepsTris[k] = (stepsGrid[k] - 1) * (stepsGrid[k] - 1) * 2;
                    }

                    int stepIdx = 0;
                    int peakTris = stepsTris[0];
                    int maxFluidTris = 0;
                    double avgFpsPeak = 0;
                    double bestFrameMs = 9999.0;

                    Window win = new Window();
                    win.Title = "Kit Teste Maquinas - Estresse GPU 3D DirectX (fecha automaticamente)";
                    win.Width = 780;
                    win.Height = 500;
                    win.WindowStartupLocation = WindowStartupLocation.CenterScreen;
                    win.Background = new SolidColorBrush(Color.FromRgb(15, 23, 42));

                    Grid root = new Grid();
                    Viewport3D vp = new Viewport3D();

                    PerspectiveCamera cam = new PerspectiveCamera(new Point3D(0, 3.8, 6.2), new Vector3D(0, -0.55, -1.0), new Vector3D(0, 1, 0), 45);
                    vp.Camera = cam;

                    Model3DGroup grp = new Model3DGroup();
                    grp.Children.Add(new AmbientLight(Color.FromRgb(45, 55, 75)));
                    grp.Children.Add(new DirectionalLight(Colors.White, new Vector3D(-1, -1.2, -0.8)));
                    grp.Children.Add(new DirectionalLight(Color.FromRgb(110, 190, 255), new Vector3D(1.0, 0.5, 0.8)));

                    MaterialGroup mat = new MaterialGroup();
                    mat.Children.Add(new DiffuseMaterial(new SolidColorBrush(Color.FromRgb(37, 99, 235))));
                    mat.Children.Add(new SpecularMaterial(Brushes.White, 60.0));

                    GeometryModel3D model = new GeometryModel3D();
                    model.Material = mat;
                    model.BackMaterial = mat;
                    model.Geometry = BuildParametricMesh(stepsGrid[0]);

                    AxisAngleRotation3D rot = new AxisAngleRotation3D(new Vector3D(0, 1, 0.2), 0);
                    model.Transform = new RotateTransform3D(rot);
                    grp.Children.Add(model);

                    ModelVisual3D mv = new ModelVisual3D();
                    mv.Content = grp;
                    vp.Children.Add(mv);

                    TextBlock hud = new TextBlock();
                    hud.Foreground = Brushes.White;
                    hud.Background = new SolidColorBrush(Color.FromArgb(170, 15, 23, 42));
                    hud.Padding = new Thickness(12, 8, 12, 8);
                    hud.FontSize = 14;
                    hud.FontWeight = FontWeights.SemiBold;
                    hud.VerticalAlignment = VerticalAlignment.Top;
                    hud.HorizontalAlignment = HorizontalAlignment.Left;
                    hud.Margin = new Thickness(12);
                    hud.Text = "Iniciando teste 3D DirectX...";

                    root.Children.Add(vp);
                    root.Children.Add(hud);
                    win.Content = root;

                    Stopwatch totalSw = Stopwatch.StartNew();
                    Stopwatch stepSw = Stopwatch.StartNew();
                    Stopwatch frameSw = Stopwatch.StartNew();
                    int framesInStep = 0;

                    EventHandler onRender = null;
                    onRender = (s, e) =>
                    {
                        double fms = frameSw.Elapsed.TotalMilliseconds;
                        frameSw.Restart();
                        if (fms > 0.1 && fms < bestFrameMs) bestFrameMs = fms;

                        framesInStep++;
                        rot.Angle = (totalSw.Elapsed.TotalSeconds * 55.0) % 360.0;

                        if (stepSw.Elapsed.TotalSeconds >= 2.0)
                        {
                            double fps = framesInStep / Math.Max(0.1, stepSw.Elapsed.TotalSeconds);
                            int curTris = stepsTris[stepIdx];
                            if (fps >= 28.0 && curTris > maxFluidTris) maxFluidTris = curTris;
                            if (curTris >= peakTris)
                            {
                                peakTris = curTris;
                                avgFpsPeak = fps;
                            }

                            if (fps >= 45.0 && stepIdx < stepsGrid.Length - 1)
                            {
                                stepIdx++;
                                model.Geometry = BuildParametricMesh(stepsGrid[stepIdx]);
                            }
                            else if (fps < 20.0 && stepIdx > 0)
                            {
                                stepIdx--;
                                model.Geometry = BuildParametricMesh(stepsGrid[stepIdx]);
                            }

                            double rem = Math.Max(0.0, durationSeconds - totalSw.Elapsed.TotalSeconds);
                            hud.Text = string.Format(
                                "GPU 3D DirectX (Tier {0}) | Triangulos: {1:N0} | FPS: {2:0.0} | Restante: {3:0}s",
                                res.RenderTier, stepsTris[stepIdx], fps, rem);

                            framesInStep = 0;
                            stepSw.Restart();
                        }
                    };

                    CompositionTarget.Rendering += onRender;

                    DispatcherTimer closeTimer = new DispatcherTimer();
                    closeTimer.Interval = TimeSpan.FromSeconds(durationSeconds);
                    closeTimer.Tick += (s, e) =>
                    {
                        closeTimer.Stop();
                        CompositionTarget.Rendering -= onRender;
                        double fps = framesInStep / Math.Max(0.1, stepSw.Elapsed.TotalSeconds);
                        int curTris = stepsTris[stepIdx];
                        if (fps >= 28.0 && curTris > maxFluidTris) maxFluidTris = curTris;
                        if (curTris >= peakTris)
                        {
                            peakTris = curTris;
                            avgFpsPeak = fps;
                        }
                        win.Close();
                    };

                    win.Closed += (s, e) =>
                    {
                        CompositionTarget.Rendering -= onRender;
                        Dispatcher.CurrentDispatcher.BeginInvokeShutdown(DispatcherPriority.Background);
                    };

                    closeTimer.Start();
                    win.Show();
                    Dispatcher.Run();

                    res.Success = true;
                    res.MaxFluidTriangles = maxFluidTris;
                    res.PeakTriangles = peakTris;
                    res.AvgFpsAtPeak = Math.Round(avgFpsPeak, 1);
                    res.MinFrameTimeMs = Math.Round(bestFrameMs < 9000.0 ? bestFrameMs : 16.7, 2);
                    res.Notes = "Renderizacao 3D DirectX WPF concluida.";
                }
                catch (Exception ex)
                {
                    res.Success = false;
                    res.Notes = "WPF 3D indisponivel: " + ex.Message;
                }
            });

            sta.SetApartmentState(ApartmentState.STA);
            sta.IsBackground = true;
            sta.Start();
            if (!sta.Join((durationSeconds + 10) * 1000))
            {
                res.Success = false;
                res.Notes = "Timeout na janela 3D DirectX.";
            }
            return res;
        }
    }
}
"@
            Add-Type -TypeDefinition $gpuCsharp -ReferencedAssemblies $wpfRefs
            $Gpu3dAvailable = $true
            Write-Ok "Motor GPU 3D DirectX (WPF RenderTier $RenderTier, MaxTex $MaxTextureSize) pronto."
        } catch {
            Write-Warn "Modulo GPU 3D WPF nao carregou neste ambiente (seguindo sem janela 3D): $($_.Exception.Message)"
        }
    } else {
        Write-Info "Modo -NoGui ativo: teste de janela 3D sera pulado."
    }
} else {
    Write-Sec "1/3 - Modo Raio-X 5s ativo (pulando compilacao de motores de estresse)"
    $MaxTextureSize = "Modo Raio-X"
}

$IsAdmin = $false
try {
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

# =============================================================================
# AUDITORIA WINDOWS 7 DIAS (DESLIGAMENTOS, BSOD, TERMICO, DISCO, GPU TDR, APPS)
# =============================================================================
function Safe-QueryWinEvents {
    param(
        [string]$LogName,
        $Providers,
        [int[]]$Ids,
        [datetime]$Since,
        [int]$MaxEvents = 250
    )
    try {
        $ht = @{ LogName = $LogName; StartTime = $Since }
        if ($Providers) { $ht['ProviderName'] = $Providers }
        if ($Ids -and $Ids.Count -gt 0) { $ht['Id'] = $Ids }
        return @(Get-WinEvent -FilterHashtable $ht -MaxEvents $MaxEvents -ErrorAction SilentlyContinue)
    } catch {
        return @()
    }
}

function ConvertTo-WinHealthEventRow {
    param(
        $EventObj,
        [string]$Categoria,
        [string]$Severidade,
        [string]$Cor
    )
    $dt = if ($EventObj.TimeCreated) { [datetime]$EventObj.TimeCreated } else { Get-Date }
    $msg = if ($EventObj.Message) { ([string]$EventObj.Message -replace '\s+', ' ').Trim() } else { "Evento ID $($EventObj.Id) registrado sem texto descritivo." }
    if ($msg.Length -gt 180) { $msg = $msg.Substring(0, 177) + "..." }
    return [PSCustomObject]@{
        SortTicks  = $dt.Ticks
        Timestamp  = $dt.ToString("dd/MM/yyyy HH:mm:ss")
        Categoria  = $Categoria
        Severidade = $Severidade
        Cor        = $Cor
        EventId    = [int]$EventObj.Id
        Provider   = [string]$EventObj.ProviderName
        Mensagem   = $msg
    }
}

function Get-WindowsWeeklyHealthReport {
    param(
        [int]$LookbackDays = 7
    )
    $since = (Get-Date).AddDays(-$LookbackDays)

    $kp41Evts      = Safe-QueryWinEvents -LogName 'System' -Providers 'Microsoft-Windows-Kernel-Power' -Ids @(41) -Since $since -MaxEvents 100
    $ev6008Evts    = Safe-QueryWinEvents -LogName 'System' -Providers 'EventLog' -Ids @(6008) -Since $since -MaxEvents 100
    $bug1001Evts   = Safe-QueryWinEvents -LogName 'System' -Providers @('Microsoft-Windows-WER-SystemErrorReporting', 'BugCheck') -Ids @(1001) -Since $since -MaxEvents 100
    $thermEvts     = Safe-QueryWinEvents -LogName 'System' -Providers 'Microsoft-Windows-Kernel-Power' -Ids @(86, 87, 125) -Since $since -MaxEvents 50
    $diskCtrlEvts  = Safe-QueryWinEvents -LogName 'System' -Providers @('disk', 'Disk', 'stornvme', 'storahci', 'iaStorA', 'iaStorAC', 'iaStorV', 'nvme', 'SpacePort', 'volmgr', 'volsnap') -Ids @(7, 11, 51, 129, 153) -Since $since -MaxEvents 500
    $ntfsEvts      = Safe-QueryWinEvents -LogName 'System' -Providers @('Ntfs', 'Microsoft-Windows-Ntfs') -Ids @(55) -Since $since -MaxEvents 200
    $wheaEvts      = Safe-QueryWinEvents -LogName 'System' -Providers 'Microsoft-Windows-WHEA-Logger' -Ids @(17, 18, 19, 20, 47) -Since $since -MaxEvents 100
    $tdrEvts       = Safe-QueryWinEvents -LogName 'System' -Providers 'Display' -Ids @(4101) -Since $since -MaxEvents 100
    $appCrashEvts  = Safe-QueryWinEvents -LogName 'Application' -Providers @('Application Error', 'Application Hang') -Ids @(1000, 1002) -Since $since -MaxEvents 300
    $normal1074    = Safe-QueryWinEvents -LogName 'System' -Providers 'User32' -Ids @(1074) -Since $since -MaxEvents 100

    $kp41WithBugcheck = 0
    foreach ($ev in $kp41Evts) {
        try {
            if ($ev.Properties -and $ev.Properties.Count -gt 0 -and $ev.Properties[0].Value -ne $null) {
                if ([int64]$ev.Properties[0].Value -ne 0) { $kp41WithBugcheck++ }
            }
        } catch { }
    }

    $minidumpCount7d = 0
    try {
        $dmpDir = Join-Path $env:SystemRoot "Minidump"
        if (Test-Path $dmpDir) {
            $minidumpCount7d = @(Get-ChildItem -Path $dmpDir -Filter '*.dmp' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $since }).Count
        }
    } catch { }

    $unexpectedShutdowns = [Math]::Max($kp41Evts.Count, $ev6008Evts.Count)
    $bsodCount           = [Math]::Max($bug1001Evts.Count, [Math]::Max($kp41WithBugcheck, $minidumpCount7d))
    $thermalShutdowns    = $thermEvts.Count
    $diskErrors          = $diskCtrlEvts.Count + $ntfsEvts.Count
    $wheaErrors          = $wheaEvts.Count
    $gpuTdrCount         = $tdrEvts.Count
    $appCrashes          = $appCrashEvts.Count
    $normalShutdowns     = $normal1074.Count

    $appCounts = @{}
    foreach ($ev in $appCrashEvts) {
        $m = if ($ev.Message) { ([string]$ev.Message -replace '\s+', ' ').Trim() } else { "" }
        $appName = ""
        if ($m -match '(?:aplicativo com falha|Faulting application name):\s*([^,\r\n;]+)') {
            $appName = $Matches[1].Trim()
        } elseif ($m -match '(?:O programa|The program)\s+([^\s,\r\n]+)') {
            $appName = $Matches[1].Trim()
        }
        if (-not [string]::IsNullOrEmpty($appName)) {
            try { $appName = [System.IO.Path]::GetFileName($appName) } catch { }
            if ($appCounts.ContainsKey($appName)) { $appCounts[$appName] = [int]$appCounts[$appName] + 1 }
            else { $appCounts[$appName] = 1 }
        }
    }
    $topApps = @($appCounts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Key) ($($_.Value)x)" })

    $status = "ESTAVEL"
    $statusColor = "#22C55E"
    if ($thermalShutdowns -gt 0 -or $bsodCount -gt 0 -or $wheaErrors -gt 0 -or $unexpectedShutdowns -ge 2 -or $diskErrors -ge 5) {
        $status = "CRITICO"
        $statusColor = "#EF4444"
    } elseif ($unexpectedShutdowns -eq 1 -or $diskErrors -ge 1 -or $gpuTdrCount -ge 1 -or $appCrashes -ge 5) {
        $status = "ATENCAO"
        $statusColor = "#F59E0B"
    }

    $parts = New-Object System.Collections.Generic.List[string]
    if ($unexpectedShutdowns -gt 0) { $parts.Add("$unexpectedShutdowns desligamento(s) inesperado(s) [ID 41/6008]") }
    if ($bsodCount -gt 0)           { $parts.Add("$bsodCount BSOD/Tela Azul [ID 1001/Minidump]") }
    if ($wheaErrors -gt 0)          { $parts.Add("$wheaErrors erro(s) hardware WHEA [ID 17/18/19/20/47]") }
    if ($thermalShutdowns -gt 0)    { $parts.Add("$thermalShutdowns desligamento(s) termico(s) [ID 86/87/125]") }
    if ($diskErrors -gt 0)          { $parts.Add("$diskErrors erro(s) de disco/controladora [ID 7/11/51/55/129/153]") }
    if ($gpuTdrCount -gt 0)         { $parts.Add("$gpuTdrCount reset(s) driver de video [TDR 4101]") }
    if ($appCrashes -gt 0)          { $parts.Add("$appCrashes falha(s)/travamento(s) de apps [ID 1000/1002]") }

    $summary = if ($parts.Count -eq 0) {
        "Nenhum desligamento inesperado, BSOD, erro WHEA, evento termico, erro de disco ou falha grave nos ultimos $LookbackDays dias."
    } else {
        "Ultimos $LookbackDays dias: " + ($parts -join "; ") + "."
    }

    $critRows = New-Object System.Collections.Generic.List[object]
    foreach ($e in $thermEvts)   { $critRows.Add((ConvertTo-WinHealthEventRow $e "Desligamento Termico" "CRITICO" "#EF4444")) }
    foreach ($e in $bug1001Evts) { $critRows.Add((ConvertTo-WinHealthEventRow $e "BSOD / BugCheck" "CRITICO" "#EF4444")) }
    foreach ($e in $wheaEvts)    { $critRows.Add((ConvertTo-WinHealthEventRow $e "Erro Hardware (WHEA)" "CRITICO" "#EF4444")) }
    foreach ($e in $kp41Evts)    { $critRows.Add((ConvertTo-WinHealthEventRow $e "Desligamento Inesperado" "CRITICO" "#EF4444")) }
    foreach ($e in $ev6008Evts)  { $critRows.Add((ConvertTo-WinHealthEventRow $e "Desligamento Nao Planejado" "CRITICO" "#EF4444")) }
    foreach ($e in $tdrEvts)     { $critRows.Add((ConvertTo-WinHealthEventRow $e "Reset Driver Video (TDR)" "ATENCAO" "#F59E0B")) }
    $critTop = @($critRows | Sort-Object SortTicks -Descending | Select-Object -First 12)

    $diskRows = New-Object System.Collections.Generic.List[object]
    foreach ($e in $diskCtrlEvts) { $diskRows.Add((ConvertTo-WinHealthEventRow $e "Erro Disco / Controladora" "ATENCAO" "#F59E0B")) }
    foreach ($e in $ntfsEvts)     { $diskRows.Add((ConvertTo-WinHealthEventRow $e "Corrupcao Sistema Arquivos (NTFS)" "CRITICO" "#EF4444")) }
    $diskTop = @($diskRows | Sort-Object SortTicks -Descending | Select-Object -First 10)

    $appRows = New-Object System.Collections.Generic.List[object]
    foreach ($e in $appCrashEvts) {
        $catApp = if ([int]$e.Id -eq 1002) { "App Travado (Hang)" } else { "Crash de Aplicativo" }
        $appRows.Add((ConvertTo-WinHealthEventRow $e $catApp "ATENCAO" "#38BDF8"))
    }
    $appTop = @($appRows | Sort-Object SortTicks -Descending | Select-Object -First 8)

    $merged = @($critTop + $diskTop + $appTop | Sort-Object SortTicks -Descending | Select-Object -First 30)

    return [PSCustomObject]@{
        LookbackDays        = $LookbackDays
        Status              = $status
        StatusColor         = $statusColor
        Summary             = $summary
        UnexpectedShutdowns = $unexpectedShutdowns
        KernelPower41Count  = $kp41Evts.Count
        EventLog6008Count   = $ev6008Evts.Count
        BsodCount           = $bsodCount
        Bugcheck1001Count   = $bug1001Evts.Count
        MinidumpCount7d     = $minidumpCount7d
        ThermalShutdowns    = $thermalShutdowns
        DiskErrors          = $diskErrors
        WheaErrors          = $wheaErrors
        GpuTdrCount         = $gpuTdrCount
        AppCrashes          = $appCrashes
        NormalShutdowns7d   = $normalShutdowns
        TopCrashingApps     = $topApps
        RecentEvents        = $merged
    }
}

# =============================================================================
# SAUDE DO ARMAZENAMENTO (SMART / DESGASTE %) & SAUDE DA BATERIA (NOTEBOOKS)
# =============================================================================
function Get-StorageAndBatteryHealth {
    param(
        $ThermalState,
        [bool]$TemBateria
    )
    $lhmStorageLife = @{}
    $lhmStorageWriteGb = @{}
    if ($ThermalState -and $ThermalState.LhmAvailable -and $ThermalState.LhmComputer -ne $null) {
        try {
            foreach ($hw in $ThermalState.LhmComputer.Hardware) {
                if ([string]$hw.HardwareType -ne 'Storage') { continue }
                try { $hw.Update() } catch { }
                $hwName = ([string]$hw.Name).Trim()
                foreach ($s in $hw.Sensors) {
                    if ($s.Value -eq $null) { continue }
                    $stype = [string]$s.SensorType
                    $sname = [string]$s.Name
                    $v = [double]$s.Value
                    if ($stype -eq 'Level' -and $sname -match 'Remaining Life|Life') {
                        if ($v -ge 0.0 -and $v -le 100.0) { $lhmStorageLife[$hwName] = [Math]::Round($v, 0) }
                    } elseif ($stype -eq 'Data' -and $sname -match 'Data Written|Total Bytes Written') {
                        $lhmStorageWriteGb[$hwName] = [Math]::Round($v, 0)
                    }
                }
            }
        } catch { }
    }

    $diskList = New-Object System.Collections.Generic.List[object]
    $minLife = -1
    $totalSmartErrs = 0
    $maxHours = -1
    $worstHealth = "SAUDAVEL"
    $worstColor = "#22C55E"

    try {
        $pds = @(Get-PhysicalDisk -ErrorAction Stop)
        foreach ($pd in $pds) {
            $name = ([string]$pd.FriendlyName).Trim()
            $bus  = [string]$pd.BusType
            $szGb = if ($pd.Size) { [Math]::Round([double]$pd.Size / 1GB, 0) } else { 0 }
            $hSt  = [string]$pd.HealthStatus
            $lifePct = -1
            $errs = 0
            $hrs = -1
            $tempC = -1.0
            $writtenTxt = "N/D"

            try {
                $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop
                if ($rc) {
                    if ($rc.Wear -ne $null -and [double]$rc.Wear -ge 0 -and [double]$rc.Wear -le 100) {
                        $lifePct = [int][Math]::Round([Math]::Max(0.0, 100.0 - [double]$rc.Wear), 0)
                    }
                    if ($rc.ReadErrorsTotal -ne $null) { $errs += [int]$rc.ReadErrorsTotal }
                    if ($rc.WriteErrorsTotal -ne $null) { $errs += [int]$rc.WriteErrorsTotal }
                    if ($rc.PowerOnHours -ne $null -and [int]$rc.PowerOnHours -ge 0) { $hrs = [int]$rc.PowerOnHours }
                    if ($rc.Temperature -ne $null -and [double]$rc.Temperature -ge 15.0) { $tempC = [Math]::Round([double]$rc.Temperature, 1) }
                }
            } catch { }

            if ($lifePct -lt 0) {
                foreach ($kv in $lhmStorageLife.GetEnumerator()) {
                    if ($name -like "*$($kv.Key)*" -or $kv.Key -like "*$name*" -or $lhmStorageLife.Count -eq 1) {
                        $lifePct = [int]$kv.Value; break
                    }
                }
            }
            foreach ($kv in $lhmStorageWriteGb.GetEnumerator()) {
                if ($name -like "*$($kv.Key)*" -or $kv.Key -like "*$name*" -or $lhmStorageWriteGb.Count -eq 1) {
                    $writtenTxt = "$($kv.Value) GB gravados"; break
                }
            }

            if ($lifePct -ge 0) {
                if ($minLife -lt 0 -or $lifePct -lt $minLife) { $minLife = $lifePct }
            }
            $totalSmartErrs += $errs
            if ($hrs -gt $maxHours) { $maxHours = $hrs }

            if ($hSt -and $hSt -notin @('Healthy', 'Unknown', '')) {
                $worstHealth = "CRITICO"; $worstColor = "#EF4444"
            } elseif ($errs -gt 0 -or ($lifePct -ge 0 -and $lifePct -lt 20)) {
                $worstHealth = "CRITICO"; $worstColor = "#EF4444"
            } elseif ($lifePct -ge 0 -and $lifePct -lt 45 -and $worstHealth -ne "CRITICO") {
                $worstHealth = "ATENCAO"; $worstColor = "#F59E0B"
            }

            $diskList.Add([PSCustomObject]@{
                Nome        = $name
                Barramento  = $bus
                TamanhoGB   = $szGb
                HealthWin   = if ($hSt) { $hSt } else { "OK" }
                VidaUtilPct = $lifePct
                ErrosSMART  = $errs
                HorasLigado = $hrs
                TempC       = $tempC
                GravadoInfo = $writtenTxt
            })
        }
    } catch {
        try {
            $wds = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
            foreach ($wd in $wds) {
                $szGb = if ($wd.Size) { [Math]::Round([double]$wd.Size / 1GB, 0) } else { 0 }
                $diskList.Add([PSCustomObject]@{
                    Nome = [string]$wd.Model; Barramento = [string]$wd.InterfaceType; TamanhoGB = $szGb
                    HealthWin = [string]$wd.Status; VidaUtilPct = -1; ErrosSMART = 0; HorasLigado = -1; TempC = -1.0; GravadoInfo = "N/D"
                })
            }
        } catch { }
    }

    $batHealthPct = -1.0
    $batCycles = -1
    $batDesignMwh = 0
    $batFullMwh = 0
    $batStatus = if ($TemBateria) { "N/D" } else { "Desktop / AC Direto" }
    $batColor  = "#94A3B8"
    $batMfg    = ""

    if ($TemBateria) {
        $tmpXml = Join-Path $env:TEMP ("fury_bat_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".xml")
        try {
            $null = & powercfg /batteryreport /xml /output "$tmpXml" 2>$null
            if (Test-Path $tmpXml) {
                [xml]$bXml = Get-Content -Path $tmpXml -Raw -Encoding UTF8
                $batsXml = @($bXml.BatteryReport.Batteries.Battery)
                $sumDesign = 0.0; $sumFull = 0.0; $maxCyc = -1
                foreach ($bx in $batsXml) {
                    $dc = 0.0; $fc = 0.0; $cy = -1
                    $null = [double]::TryParse([string]$bx.DesignCapacity, [ref]$dc)
                    $null = [double]::TryParse([string]$bx.FullChargeCapacity, [ref]$fc)
                    $null = [int]::TryParse([string]$bx.CycleCount, [ref]$cy)
                    if ($dc -gt 0 -and $fc -gt 0) {
                        $sumDesign += $dc; $sumFull += $fc
                    }
                    if ($cy -gt $maxCyc) { $maxCyc = $cy }
                    if (-not $batMfg -and $bx.Manufacturer) { $batMfg = ([string]$bx.Manufacturer).Trim() }
                }
                if ($sumDesign -gt 0 -and $sumFull -gt 0) {
                    $batDesignMwh = [int]$sumDesign
                    $batFullMwh = [int]$sumFull
                    $batHealthPct = [Math]::Round([Math]::Min(100.0, ($sumFull / $sumDesign) * 100.0), 1)
                }
                if ($maxCyc -ge 0) { $batCycles = $maxCyc }
            }
        } catch {
        } finally {
            if (Test-Path $tmpXml) { Remove-Item $tmpXml -Force -ErrorAction SilentlyContinue }
        }

        if ($batHealthPct -lt 0) {
            try {
                $bStat = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop)
                $bFull = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop)
                $bCyc  = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount -ErrorAction SilentlyContinue)
                if ($bStat.Count -gt 0 -and $bFull.Count -gt 0 -and $bStat[0].DesignedCapacity -gt 0) {
                    $batDesignMwh = [int]$bStat[0].DesignedCapacity
                    $batFullMwh = [int]$bFull[0].FullChargedCapacity
                    $batHealthPct = [Math]::Round([Math]::Min(100.0, ([double]$batFullMwh / [double]$batDesignMwh) * 100.0), 1)
                }
                if ($bCyc.Count -gt 0 -and $bCyc[0].CycleCount -ne $null) { $batCycles = [int]$bCyc[0].CycleCount }
            } catch { }
        }

        if ($batHealthPct -ge 80.0) { $batStatus = "SAUDAVEL"; $batColor = "#22C55E" }
        elseif ($batHealthPct -ge 60.0) { $batStatus = "DESGASTE MODERADO"; $batColor = "#F59E0B" }
        elseif ($batHealthPct -ge 0.0) { $batStatus = "TROCA RECOMENDADA"; $batColor = "#EF4444" }
    }

    return [PSCustomObject]@{
        DiskHealthStatus     = $worstHealth
        DiskHealthColor      = $worstColor
        DiskRemainingLifePct = $minLife
        DiskSmartErrors      = $totalSmartErrs
        DiskPowerOnHours     = $maxHours
        DiskDetails          = $diskList.ToArray()
        HasBattery           = $TemBateria
        BatteryHealthPct     = $batHealthPct
        BatteryCycles        = $batCycles
        BatteryDesignMwh     = $batDesignMwh
        BatteryFullMwh       = $batFullMwh
        BatteryManufacturer  = $batMfg
        BatteryStatus        = $batStatus
        BatteryColor         = $batColor
    }
}

# =============================================================================
# MONITORAMENTO TERMICO MULTI-CAMADA (°C) — LIBREHARDWAREMONITOR + FALLBACKS
# =============================================================================
function New-CompTempBucket([string]$Name) {
    return [PSCustomObject]@{
        Name      = $Name
        StartC    = -1.0
        SumC      = 0.0
        Count     = 0
        PeakC     = -1.0
        PeakPhase = "-"
        LastC     = -1.0
    }
}

function Update-CompTempBucket($Bucket, [double]$TempC, [string]$PhaseLabel) {
    if ($TempC -lt 15.0 -or $TempC -gt 125.0) { return }
    $val = [Math]::Round($TempC, 1)
    if ($Bucket.StartC -lt 0) { $Bucket.StartC = $val }
    $Bucket.SumC += $val
    $Bucket.Count++
    $Bucket.LastC = $val
    if ($val -gt $Bucket.PeakC) {
        $Bucket.PeakC = $val
        if (-not [string]::IsNullOrEmpty($PhaseLabel)) { $Bucket.PeakPhase = $PhaseLabel }
    }
}

function Register-ThermalSource($State, [string]$SourceName) {
    if (-not [string]::IsNullOrEmpty($SourceName)) {
        $null = $State.SourcesUsed.Add($SourceName)
    }
}

function Read-NvidiaSmiTemp([string]$ExePath) {
    if ([string]::IsNullOrEmpty($ExePath)) { return -1.0 }
    try {
        $lines = @(& $ExePath --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>$null)
        $best = -1.0
        foreach ($ln in $lines) {
            $t = 0.0
            if ([double]::TryParse(([string]$ln).Trim(), [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$t)) {
                if ($t -ge 15.0 -and $t -le 125.0 -and $t -gt $best) { $best = $t }
            }
        }
        return $best
    } catch {
        return -1.0
    }
}

function Read-AcpiTzTemp {
    try {
        $zones = @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        $best = -1.0
        foreach ($z in $zones) {
            if ($z.CurrentTemperature -and $z.CurrentTemperature -gt 0) {
                $c = ([double]$z.CurrentTemperature / 10.0) - 273.15
                if ($c -ge 15.0 -and $c -le 125.0 -and $c -gt $best) { $best = $c }
            }
        }
        return [Math]::Round($best, 1)
    } catch {
        return -1.0
    }
}

function Read-PerfTzTemp {
    try {
        $zones = @(Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop)
        $best = -1.0
        foreach ($z in $zones) {
            $c = -1.0
            if ($z.HighPrecisionTemperature -and [double]$z.HighPrecisionTemperature -gt 2000.0) {
                $c = ([double]$z.HighPrecisionTemperature / 10.0) - 273.15
            } elseif ($z.Temperature -and [double]$z.Temperature -gt 200.0) {
                $c = [double]$z.Temperature - 273.15
            }
            if ($c -ge 15.0 -and $c -le 125.0 -and $c -gt $best) { $best = $c }
        }
        return [Math]::Round($best, 1)
    } catch {
        return -1.0
    }
}

function Read-StorageSmartTemp {
    try {
        $best = -1.0
        $pds = @(Get-PhysicalDisk -ErrorAction Stop)
        foreach ($pd in $pds) {
            try {
                $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop
                if ($rc -and $rc.Temperature -ne $null) {
                    $c = [double]$rc.Temperature
                    if ($c -ge 15.0 -and $c -le 115.0 -and $c -gt $best) { $best = $c }
                }
            } catch { }
        }
        return [Math]::Round($best, 1)
    } catch {
        return -1.0
    }
}

function Initialize-ThermalMonitor {
    param(
        [string]$KitRoot,
        [bool]$IsAdmin
    )
    $pawnIoInstalled = $false
    try {
        $pawnIoInstalled = (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\PawnIO") -or ($null -ne (Get-Service -Name "PawnIO" -ErrorAction SilentlyContinue))
    } catch { }

    $state = [PSCustomObject]@{
        LhmAvailable   = $false
        LhmComputer    = $null
        LhmNotes       = "LibreHardwareMonitor nao localizado em ferramentas\LibreHardwareMonitor\"
        PawnIoInstalled = $pawnIoInstalled
        NvidiaSmiExe   = ""
        ProbeAcpi      = $false
        ProbePerfTz    = $false
        SourcesUsed    = (New-Object System.Collections.Generic.HashSet[string])
        CpuBucket      = (New-CompTempBucket "CPU")
        GpuBucket      = (New-CompTempBucket "GPU")
        SsdBucket      = (New-CompTempBucket "SSD/NVMe")
        AcpiBucket     = (New-CompTempBucket "Placa-Mae / ACPI")
        PhaseSnapshots = (New-Object System.Collections.Generic.List[object])
        StressSamples  = (New-Object System.Collections.Generic.List[object])
        PeakOverallC   = -1.0
        PeakComponent  = "-"
        PeakPhase      = "-"
        LastFanRpm     = -1
        MaxFanRpm      = -1
        LastCpuWatts   = -1.0
        MaxCpuWatts    = -1.0
        LastGpuWatts   = -1.0
        MaxGpuWatts    = -1.0
        LastClockMhz   = -1.0
        IsAdmin        = $IsAdmin
    }

    $lhmDir = Join-Path $KitRoot "ferramentas\LibreHardwareMonitor"
    $lhmDll = Join-Path $lhmDir "LibreHardwareMonitorLib.dll"
    if (Test-Path $lhmDll) {
        try {
            if (-not $global:FuryLhmResolveRegistered) {
                $script:FuryLhmBaseDir = $lhmDir
                $handler = [System.ResolveEventHandler]{
                    param($sender, $args)
                    $name = ($args.Name -split ',')[0].Trim()
                    $cand = Join-Path $script:FuryLhmBaseDir ($name + ".dll")
                    if (Test-Path $cand) {
                        return [System.Reflection.Assembly]::LoadFrom($cand)
                    }
                    return $null
                }
                [System.AppDomain]::CurrentDomain.add_AssemblyResolve($handler)
                $global:FuryLhmResolveRegistered = $true
            }
            $null = [System.Reflection.Assembly]::LoadFrom($lhmDll)
            $comp = New-Object LibreHardwareMonitor.Hardware.Computer
            $comp.IsCpuEnabled = $true
            $comp.IsGpuEnabled = $true
            $comp.IsMotherboardEnabled = $true
            $comp.IsStorageEnabled = $true
            $comp.IsControllerEnabled = $true
            $comp.Open()
            $state.LhmComputer = $comp
            $state.LhmAvailable = $true
            if ($IsAdmin -and $pawnIoInstalled) {
                $state.LhmNotes = "LibreHardwareMonitorLib v0.9.6 + PawnIO ativos (Admin)"
            } elseif ($IsAdmin) {
                $state.LhmNotes = "LibreHardwareMonitorLib v0.9.6 ativo (Admin — instale 'Driver CPU C (PawnIO)' no Launcher se CPU ficar N/D)"
            } elseif ($pawnIoInstalled) {
                $state.LhmNotes = "LibreHardwareMonitorLib v0.9.6 ativo (PawnIO presente — clique em 'Elevar p/ Admin' para ler CPU/NVMe)"
            } else {
                $state.LhmNotes = "LibreHardwareMonitorLib v0.9.6 ativo (conta padrao sem PawnIO — use 'Elevar p/ Admin' + 'Driver CPU C')"
            }
        } catch {
            $state.LhmNotes = "Falha ao carregar LibreHardwareMonitorLib: $($_.Exception.Message)"
        }
    }

    $nvCands = @()
    try {
        $cmdNv = Get-Command "nvidia-smi" -ErrorAction SilentlyContinue
        if ($cmdNv -and $cmdNv.Source) { $nvCands += $cmdNv.Source }
    } catch { }
    if (-not [string]::IsNullOrEmpty($env:ProgramFiles)) { $nvCands += (Join-Path $env:ProgramFiles "NVIDIA Corporation\NVSMI\nvidia-smi.exe") }
    if (-not [string]::IsNullOrEmpty($env:SystemRoot)) { $nvCands += (Join-Path $env:SystemRoot "System32\nvidia-smi.exe") }
    foreach ($nc in $nvCands) {
        if (-not [string]::IsNullOrEmpty($nc) -and (Test-Path $nc)) {
            $testNv = Read-NvidiaSmiTemp $nc
            if ($testNv -ge 15.0) {
                $state.NvidiaSmiExe = $nc
                break
            }
        }
    }

    if ((Read-AcpiTzTemp) -ge 15.0) { $state.ProbeAcpi = $true }
    if ((Read-PerfTzTemp) -ge 15.0) { $state.ProbePerfTz = $true }
    return $state
}

function Sample-ThermalSnapshot {
    param(
        $State,
        [string]$PhaseLabel,
        [double]$ElapsedSec = 0.0,
        [switch]$IsStressTick,
        [switch]$IncludeStorageWmi
    )
    $cpuPref = -1.0; $cpuAny = -1.0
    $gpuPref = -1.0; $gpuAny = -1.0
    $ssdTemp = -1.0
    $mbTemp  = -1.0
    $fanMax  = -1
    $cpuWatt = -1.0
    $gpuWatt = -1.0
    $clkMax  = -1.0

    if ($State -and $State.LhmAvailable -and $State.LhmComputer -ne $null) {
        try {
            foreach ($hw in $State.LhmComputer.Hardware) {
                try { $hw.Update() } catch { }
                $hwType = [string]$hw.HardwareType
                $nodes = New-Object System.Collections.Generic.List[object]
                $nodes.Add($hw)
                foreach ($sub in $hw.SubHardware) {
                    try { $sub.Update() } catch { }
                    $nodes.Add($sub)
                }
                foreach ($nd in $nodes) {
                    $ndType = [string]$nd.HardwareType
                    $effType = if ($ndType -eq 'SuperIO' -or $ndType -eq 'EmbeddedController' -or $ndType -eq 'Motherboard') { 'Motherboard' } else { $hwType }
                    foreach ($s in $nd.Sensors) {
                        if ($s.Value -eq $null) { continue }
                        $sTypeStr = [string]$s.SensorType
                        $sName = [string]$s.Name
                        $v = [double]$s.Value
                        if ([double]::IsNaN($v)) { continue }

                        if ($sTypeStr -eq 'Fan' -and $v -gt 0.0) {
                            $rpm = [int][Math]::Round($v, 0)
                            if ($rpm -gt $fanMax) { $fanMax = $rpm }
                            continue
                        }
                        if ($sTypeStr -eq 'Power' -and $v -ge 0.0) {
                            if ($effType -eq 'Cpu') {
                                if ($sName -match 'Package|Total' -or $cpuWatt -lt 0) { $cpuWatt = [Math]::Round($v, 1) }
                            } elseif ($effType -in @('GpuNvidia', 'GpuAmd', 'GpuIntel')) {
                                if ($v -gt $gpuWatt) { $gpuWatt = [Math]::Round($v, 1) }
                            }
                            continue
                        }
                        if ($sTypeStr -eq 'Clock' -and $effType -eq 'Cpu' -and $v -gt 50.0) {
                            if ($v -gt $clkMax) { $clkMax = [Math]::Round($v, 0) }
                            continue
                        }

                        if ($sTypeStr -ne 'Temperature') { continue }
                        if ($sName -match 'Distance to TjMax|Thermal Margin|Critical|TjMax') { continue }
                        if ($v -lt 15.0 -or $v -gt 125.0) { continue }

                        if ($effType -eq 'Cpu') {
                            if ($v -gt $cpuAny) { $cpuAny = $v }
                            if ($sName -match 'Package|Tctl|Tdie|Core Max|Core Average') {
                                if ($v -gt $cpuPref) { $cpuPref = $v }
                            }
                            Register-ThermalSource $State "LHM CPU"
                        } elseif ($effType -in @('GpuNvidia', 'GpuAmd', 'GpuIntel')) {
                            if ($v -gt $gpuAny) { $gpuAny = $v }
                            if ($sName -match 'GPU Core|Hot Spot|GPU|Core') {
                                if ($v -gt $gpuPref) { $gpuPref = $v }
                            }
                            Register-ThermalSource $State "LHM GPU"
                        } elseif ($effType -eq 'Storage') {
                            if ($v -gt $ssdTemp) { $ssdTemp = $v }
                            Register-ThermalSource $State "LHM Storage"
                        } elseif ($effType -eq 'Motherboard') {
                            if ($v -gt $mbTemp) { $mbTemp = $v }
                            Register-ThermalSource $State "LHM Placa-Mae"
                        }
                    }
                }
            }
        } catch { }
    }
    if ($State) {
        if ($fanMax -gt 0) { $State.LastFanRpm = $fanMax; if ($fanMax -gt $State.MaxFanRpm) { $State.MaxFanRpm = $fanMax } }
        if ($cpuWatt -ge 0.0) { $State.LastCpuWatts = $cpuWatt; if ($cpuWatt -gt $State.MaxCpuWatts) { $State.MaxCpuWatts = $cpuWatt } }
        if ($gpuWatt -ge 0.0) { $State.LastGpuWatts = $gpuWatt; if ($gpuWatt -gt $State.MaxGpuWatts) { $State.MaxGpuWatts = $gpuWatt } }
        if ($clkMax -gt 0.0) { $State.LastClockMhz = $clkMax }
    }

    $cpuC  = if ($cpuPref -ge 15.0) { [Math]::Round($cpuPref, 1) } elseif ($cpuAny -ge 15.0) { [Math]::Round($cpuAny, 1) } else { -1.0 }
    $gpuC  = if ($gpuPref -ge 15.0) { [Math]::Round($gpuPref, 1) } elseif ($gpuAny -ge 15.0) { [Math]::Round($gpuAny, 1) } else { -1.0 }
    $ssdC  = if ($ssdTemp -ge 15.0) { [Math]::Round($ssdTemp, 1) } else { -1.0 }
    $acpiC = if ($mbTemp -ge 15.0) { [Math]::Round($mbTemp, 1) } else { -1.0 }

    if ($gpuC -lt 0 -and $State -and -not [string]::IsNullOrEmpty($State.NvidiaSmiExe)) {
        $nv = Read-NvidiaSmiTemp $State.NvidiaSmiExe
        if ($nv -ge 15.0) {
            $gpuC = [Math]::Round($nv, 1)
            Register-ThermalSource $State "nvidia-smi"
        }
    }
    if ($acpiC -lt 0 -and $State -and $State.ProbeAcpi) {
        $ac = Read-AcpiTzTemp
        if ($ac -ge 15.0) {
            $acpiC = $ac
            Register-ThermalSource $State "ACPI ThermalZone"
        }
    }
    if ($acpiC -lt 0 -and $State -and $State.ProbePerfTz) {
        $pf = Read-PerfTzTemp
        if ($pf -ge 15.0) {
            $acpiC = $pf
            Register-ThermalSource $State "Windows Perf ThermalZone"
        }
    }
    if ($ssdC -lt 0 -and $IncludeStorageWmi) {
        $sm = Read-StorageSmartTemp
        if ($sm -ge 15.0) {
            $ssdC = $sm
            Register-ThermalSource $State "Storage SMART"
        }
    }

    if ($State) {
        if ($cpuC -ge 15.0)  { Update-CompTempBucket $State.CpuBucket  $cpuC  $PhaseLabel }
        if ($gpuC -ge 15.0)  { Update-CompTempBucket $State.GpuBucket  $gpuC  $PhaseLabel }
        if ($ssdC -ge 15.0)  { Update-CompTempBucket $State.SsdBucket  $ssdC  $PhaseLabel }
        if ($acpiC -ge 15.0) { Update-CompTempBucket $State.AcpiBucket $acpiC $PhaseLabel }

        $pairList = @(
            @{ Name = "CPU"; Val = $cpuC },
            @{ Name = "GPU"; Val = $gpuC },
            @{ Name = "SSD/NVMe"; Val = $ssdC },
            @{ Name = "Placa-Mae/ACPI"; Val = $acpiC }
        )
        foreach ($pr in $pairList) {
            if ($pr.Val -gt $State.PeakOverallC) {
                $State.PeakOverallC  = $pr.Val
                $State.PeakComponent = $pr.Name
                $State.PeakPhase     = $PhaseLabel
            }
        }
    }

    $maxC = -1.0
    foreach ($cand in @($cpuC, $gpuC, $ssdC, $acpiC)) {
        if ($cand -gt $maxC) { $maxC = $cand }
    }

    $snap = [PSCustomObject]@{
        Phase      = $PhaseLabel
        ElapsedSec = [Math]::Round($ElapsedSec, 1)
        CpuC       = $cpuC
        GpuC       = $gpuC
        SsdC       = $ssdC
        AcpiC      = $acpiC
        MaxC       = $maxC
    }
    if ($State) {
        if ($IsStressTick) { $State.StressSamples.Add($snap) }
        else { $State.PhaseSnapshots.Add($snap) }
    }
    return $snap
}

function Register-ExternalThermalReading {
    param(
        $State,
        [string]$Component,
        [double]$TempC,
        [string]$SourceName,
        [string]$PhaseLabel
    )
    if (-not $State -or $TempC -lt 15.0 -or $TempC -gt 125.0) { return }
    $val = [Math]::Round($TempC, 1)
    Register-ThermalSource $State $SourceName
    if ($Component -eq "GPU") {
        Update-CompTempBucket $State.GpuBucket $val $PhaseLabel
        $compLabel = "GPU"
    } elseif ($Component -eq "CPU") {
        Update-CompTempBucket $State.CpuBucket $val $PhaseLabel
        $compLabel = "CPU"
    } elseif ($Component -eq "SSD") {
        Update-CompTempBucket $State.SsdBucket $val $PhaseLabel
        $compLabel = "SSD/NVMe"
    } else {
        Update-CompTempBucket $State.AcpiBucket $val $PhaseLabel
        $compLabel = "Placa-Mae/ACPI"
    }
    if ($val -gt $State.PeakOverallC) {
        $State.PeakOverallC  = $val
        $State.PeakComponent = $compLabel
        $State.PeakPhase     = $PhaseLabel
    }
    $State.PhaseSnapshots.Add([PSCustomObject]@{
        Phase = $PhaseLabel; ElapsedSec = 0.0
        CpuC = if ($Component -eq "CPU") { $val } else { -1.0 }
        GpuC = if ($Component -eq "GPU") { $val } else { -1.0 }
        SsdC = if ($Component -eq "SSD") { $val } else { -1.0 }
        AcpiC = if ($Component -notin @("CPU","GPU","SSD")) { $val } else { -1.0 }
        MaxC = $val
    })
}

function Get-ThermalSummary {
    param($State, [bool]$IsAdmin)
    function AvgOf($b) { if ($b.Count -gt 0) { [Math]::Round($b.SumC / $b.Count, 1) } else { -1.0 } }
    $peakOverall = if ($State -and $State.PeakOverallC -ge 15.0) { [Math]::Round($State.PeakOverallC, 1) } else { -1.0 }
    $anySensor = ($peakOverall -ge 15.0)
    $status = if (-not $anySensor) { if ($IsAdmin) { "N/D" } else { "N/D (SEM ADMIN)" } }
        elseif ($peakOverall -ge 87.0) { "CRITICO" }
        elseif ($peakOverall -ge 75.0) { "QUENTE" }
        else { "NORMAL" }
    $statusColor = if (-not $anySensor) { "#94A3B8" }
        elseif ($peakOverall -ge 87.0) { "#EF4444" }
        elseif ($peakOverall -ge 75.0) { "#F59E0B" }
        else { "#22C55E" }
    $sourcesTxt = if ($State -and $State.SourcesUsed.Count -gt 0) { (@($State.SourcesUsed) | Sort-Object) -join ", " } else { "Nenhum sensor acessivel nesta sessao" }

    return [PSCustomObject]@{
        AnySensorAvailable = $anySensor
        Status             = $status
        StatusColor        = $statusColor
        PeakOverallC       = $peakOverall
        PeakComponent      = if ($State -and $anySensor) { $State.PeakComponent } else { "-" }
        PeakPhase          = if ($State -and $anySensor) { $State.PeakPhase } else { "-" }
        StartCpuC          = if ($State) { $State.CpuBucket.StartC } else { -1.0 }
        AvgCpuC            = if ($State) { AvgOf $State.CpuBucket } else { -1.0 }
        PeakCpuC           = if ($State) { $State.CpuBucket.PeakC } else { -1.0 }
        PeakCpuPhase       = if ($State) { $State.CpuBucket.PeakPhase } else { "-" }
        StartGpuC          = if ($State) { $State.GpuBucket.StartC } else { -1.0 }
        AvgGpuC            = if ($State) { AvgOf $State.GpuBucket } else { -1.0 }
        PeakGpuC           = if ($State) { $State.GpuBucket.PeakC } else { -1.0 }
        PeakGpuPhase       = if ($State) { $State.GpuBucket.PeakPhase } else { "-" }
        StartSsdC          = if ($State) { $State.SsdBucket.StartC } else { -1.0 }
        AvgSsdC            = if ($State) { AvgOf $State.SsdBucket } else { -1.0 }
        PeakSsdC           = if ($State) { $State.SsdBucket.PeakC } else { -1.0 }
        PeakSsdPhase       = if ($State) { $State.SsdBucket.PeakPhase } else { "-" }
        StartAcpiC         = if ($State) { $State.AcpiBucket.StartC } else { -1.0 }
        AvgAcpiC           = if ($State) { AvgOf $State.AcpiBucket } else { -1.0 }
        PeakAcpiC          = if ($State) { $State.AcpiBucket.PeakC } else { -1.0 }
        PeakAcpiPhase      = if ($State) { $State.AcpiBucket.PeakPhase } else { "-" }
        SourcesLabel       = $sourcesTxt
        LhmNotes           = if ($State) { $State.LhmNotes } else { "" }
        PawnIoInstalled    = if ($State) { [bool]$State.PawnIoInstalled } else { $false }
        MaxFanRpm          = if ($State) { $State.MaxFanRpm } else { -1 }
        MaxCpuWatts        = if ($State) { $State.MaxCpuWatts } else { -1.0 }
        MaxGpuWatts        = if ($State) { $State.MaxGpuWatts } else { -1.0 }
        LastClockMhz       = if ($State) { $State.LastClockMhz } else { -1.0 }
        StressSamples      = if ($State) { $State.StressSamples } else { @() }
    }
}

function Close-ThermalMonitor($State) {
    if ($State -and $State.LhmComputer -ne $null) {
        try { $State.LhmComputer.Close() } catch { }
        $State.LhmComputer = $null
    }
}

# =============================================================================
# INVENTARIO PROFUNDO (TI/GLPI), SLOTS RAM, EDID, DRIVERS, REDE/WIFI & BANCADA
# =============================================================================
function Get-DeepInventoryAndNetwork {
    param([string]$GatewayIpGuess = "")

    $vendor = "N/D"; $model = "Estacao Windows"; $serviceTag = "N/D"; $uuid = "N/D"
    try {
        $csp = Get-CimInstance -ClassName Win32_ComputerSystemProduct -ErrorAction Stop | Select-Object -First 1
        if ($csp) {
            if ($csp.Vendor) { $vendor = [string]$csp.Vendor.Trim() }
            if ($csp.Name) { $model = [string]$csp.Name.Trim() }
            if ($csp.IdentifyingNumber) { $serviceTag = [string]$csp.IdentifyingNumber.Trim() }
            if ($csp.UUID) { $uuid = [string]$csp.UUID.Trim() }
        }
    } catch { }

    $biosVer = "N/D"; $biosDateStr = "N/D"; $biosAgeYears = 0.0; $biosOutdated = $false
    try {
        $bio = Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop | Select-Object -First 1
        if ($bio) {
            if ($bio.SMBIOSBIOSVersion) { $biosVer = [string]$bio.SMBIOSBIOSVersion.Trim() }
            if (($serviceTag -eq "N/D" -or [string]::IsNullOrWhiteSpace($serviceTag)) -and $bio.SerialNumber) { $serviceTag = [string]$bio.SerialNumber.Trim() }
            if ($bio.ReleaseDate -is [datetime]) {
                $biosDateStr = $bio.ReleaseDate.ToString("dd/MM/yyyy")
                $biosAgeYears = [Math]::Max(0.0, [Math]::Round(((Get-Date) - $bio.ReleaseDate).TotalDays / 365.25, 1))
                $biosOutdated = ($biosAgeYears -gt 2.0)
            }
        }
    } catch { }

    $boardName = "Placa-Mae"; $boardSerial = "N/D"
    try {
        $bb = Get-CimInstance -ClassName Win32_BaseBoard -ErrorAction Stop | Select-Object -First 1
        if ($bb) {
            $boardName = ("$($bb.Manufacturer) $($bb.Product) $(if($bb.Version){"Rev $($bb.Version)"})" -replace '\s+', ' ').Trim()
            if ($bb.SerialNumber) { $boardSerial = [string]$bb.SerialNumber.Trim() }
        }
    } catch { }

    # Mapa Slot-a-Slot de RAM
    $totalSlots = 0; $maxCapGb = 0.0; $installedGb = 0.0
    try {
        $arrs = @(Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction Stop)
        foreach ($ar in $arrs) {
            if ($ar.MemoryDevices) { $totalSlots += [int]$ar.MemoryDevices }
            $ck = if ($ar.MaxCapacityEx -and $ar.MaxCapacityEx -gt 0) { [double]$ar.MaxCapacityEx } elseif ($ar.MaxCapacity) { [double]$ar.MaxCapacity } else { 0.0 }
            if ($ck -gt 0) { $maxCapGb += [Math]::Round($ck / 1MB, 0) }
        }
    } catch { }

    $ramTypeMap = @{ 20="DDR"; 21="DDR2"; 24="DDR3"; 26="DDR4"; 29="DDR4"; 30="LPDDR4"; 34="DDR5"; 35="LPDDR5" }
    $ramSlotsList = New-Object System.Collections.Generic.List[object]
    $occupiedSlots = 0
    try {
        $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        foreach ($m in $mems) {
            $occupiedSlots++
            $gb = [Math]::Round([double]$m.Capacity / 1GB, 1)
            $installedGb += $gb
            $code = if ($m.SMBIOSMemoryType -and $m.SMBIOSMemoryType -ne 0) { [int]$m.SMBIOSMemoryType } else { [int]$m.MemoryType }
            $tp = if ($ramTypeMap.ContainsKey($code)) { $ramTypeMap[$code] } else { "RAM" }
            $spd = if ($m.ConfiguredClockSpeed -gt 0) { [int]$m.ConfiguredClockSpeed } else { [int]$m.Speed }
            $rawMfg = if ($m.Manufacturer) { ([string]$m.Manufacturer).Trim() } else { "N/D" }
            $upM = $rawMfg.ToUpperInvariant()
            $mfgClean = if ($upM -match 'SAMSUNG|80CE|CE00') { "Samsung" } elseif ($upM -match 'HYNIX|80AD|AD00') { "SK Hynix" } elseif ($upM -match 'MICRON|802C|2C00') { "Micron" } elseif ($upM -match 'KINGSTON|0198|9801') { "Kingston" } elseif ($upM -match 'ADATA|04CB|CB04') { "ADATA" } elseif ($upM -match 'CRUCIAL|859B|9B85') { "Crucial" } elseif ($upM -match 'CORSAIR|029E|9E02') { "Corsair" } else { $rawMfg }
            $ramSlotsList.Add([PSCustomObject]@{
                Occupied     = $true
                Locator      = if ($m.DeviceLocator) { [string]$m.DeviceLocator.Trim() } else { "DIMM$occupiedSlots" }
                CapacityGB   = $gb
                Type         = $tp
                SpeedMhz     = $spd
                Manufacturer = $mfgClean
                PartNumber   = if ($m.PartNumber) { [string]$m.PartNumber.Trim() } else { "N/D" }
                SerialNumber = if ($m.SerialNumber) { [string]$m.SerialNumber.Trim() } else { "N/D" }
            })
        }
    } catch { }
    if ($totalSlots -lt $occupiedSlots) { $totalSlots = $occupiedSlots }
    $freeSlots = [Math]::Max(0, $totalSlots - $occupiedSlots)
    for ($fs = 1; $fs -le $freeSlots; $fs++) {
        $ramSlotsList.Add([PSCustomObject]@{
            Occupied     = $false
            Locator      = "SLOT $($occupiedSlots + $fs) (LIVRE)"
            CapacityGB   = 0.0
            Type         = if ($ramSlotsList.Count -gt 0) { $ramSlotsList[0].Type } else { "RAM" }
            SpeedMhz     = 0
            Manufacturer = "-"
            PartNumber   = "Disponivel para Upgrade"
            SerialNumber = "-"
        })
    }

    # Monitores EDID + Resolucao
    $scrRes = New-Object System.Collections.Generic.List[string]
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
        foreach ($sc in [System.Windows.Forms.Screen]::AllScreens) {
            $scrRes.Add("$($sc.Bounds.Width) x $($sc.Bounds.Height)")
        }
    } catch { }

    $edidMap = @{ DEL="Dell"; GSM="LG"; SAM="Samsung"; HWP="HP"; LEN="Lenovo"; AOC="AOC"; ACR="Acer"; BNQ="BenQ"; PHL="Philips"; AUS="ASUS"; MSI="MSI" }
    $monitorsList = New-Object System.Collections.Generic.List[object]
    try {
        $wMons = @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop)
        $mIdx = 0
        foreach ($wm in $wMons) {
            $pnpCode = (([char[]]($wm.ManufacturerName | Where-Object { $_ -ge 32 -and $_ -le 126 })) -join '').Trim()
            $modTxt  = (([char[]]($wm.UserFriendlyName | Where-Object { $_ -ge 32 -and $_ -le 126 })) -join '').Trim()
            $serTxt  = (([char[]]($wm.SerialNumberID | Where-Object { $_ -ge 32 -and $_ -le 126 })) -join '').Trim()
            $mfgTxt  = if ($edidMap.ContainsKey($pnpCode.ToUpper())) { $edidMap[$pnpCode.ToUpper()] } elseif ($pnpCode) { $pnpCode } else { "Generico" }
            $resTxt  = if ($mIdx -lt $scrRes.Count) { $scrRes[$mIdx] } elseif ($scrRes.Count -gt 0) { $scrRes[0] } else { "N/D" }
            $monitorsList.Add([PSCustomObject]@{
                Manufacturer = $mfgTxt
                Model        = if ($modTxt) { $modTxt } else { "Monitor PnP" }
                SerialNumber = if ($serTxt) { $serTxt } else { "N/D" }
                Resolution   = $resTxt
            })
            $mIdx++
        }
    } catch { }

    # Erros Gerenciador de Dispositivos
    $pnpErrList = New-Object System.Collections.Generic.List[object]
    try {
        $errs = @(Get-CimInstance -ClassName Win32_PnPEntity -Filter "ConfigManagerErrorCode != 0" -ErrorAction Stop)
        foreach ($pe in $errs) {
            $pnpErrList.Add([PSCustomObject]@{
                Name      = if ($pe.Name) { [string]$pe.Name.Trim() } else { "Dispositivo" }
                ErrorCode = [int]$pe.ConfigManagerErrorCode
            })
        }
    } catch { }

    # Ficha Rede / MAC / DNS / VPN / Proxy + Wi-Fi + Ping Jitter rapido
    $macPrincipal = "N/D"; $ipv4Principal = "N/D"; $gwFinal = $GatewayIpGuess; $dnsPrincipal = "N/D"
    $vpnList = New-Object System.Collections.Generic.List[string]
    $proxySummary = "Conexao Direta (Sem Proxy)"
    try {
        $allNics = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
        foreach ($ni in $allNics) {
            $comb = "$($ni.Name) $($ni.Description)"
            if ($comb -match 'Forti|AnyConnect|Cisco|GlobalProtect|PAN-GP|OpenVPN|WireGuard|NordLynx|Tailscale|ZeroTier|TAP-Windows|Wintun|Pulse Secure|Check Point|\bVPN\b') {
                $vSt = if ($ni.OperationalStatus -eq 'Up') { "Conectada" } else { "Instalada" }
                $vpnList.Add("$($ni.Name) ($vSt)")
            }
            if ($ni.OperationalStatus -eq 'Up' -and $ni.NetworkInterfaceType -notin @('Loopback','Tunnel') -and $ni.Description -notmatch 'Hyper-V|Virtual|VMware|VirtualBox|vEthernet|Loopback|Bluetooth') {
                $ipProps = $ni.GetIPProperties()
                $hasGw = $false
                foreach ($ga in $ipProps.GatewayAddresses) {
                    if ($ga.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $ga.Address.ToString() -ne '0.0.0.0') {
                        $hasGw = $true
                        if ([string]::IsNullOrWhiteSpace($gwFinal)) { $gwFinal = $ga.Address.ToString() }
                        break
                    }
                }
                if ($macPrincipal -eq "N/D" -or $hasGw) {
                    $macBytes = $ni.GetPhysicalAddress().GetAddressBytes()
                    if ($macBytes -and $macBytes.Length -gt 0) {
                        $macPrincipal = ($macBytes | ForEach-Object { $_.ToString("X2") }) -join ":"
                    }
                    $u4 = $ipProps.UnicastAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1
                    if ($u4) { $ipv4Principal = $u4.Address.ToString() }
                    $d4 = @($ipProps.DnsAddresses | Where-Object { $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | ForEach-Object { $_.ToString() })
                    if ($d4.Count -gt 0) { $dnsPrincipal = $d4 -join ", " }
                }
            }
        }
    } catch { }
    try {
        $inet = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings" -ErrorAction SilentlyContinue
        if ($inet) {
            if ($inet.ProxyEnable -eq 1 -and $inet.ProxyServer) { $proxySummary = "Manual: $($inet.ProxyServer)" }
            elseif ($inet.AutoConfigURL) { $proxySummary = "Script PAC: $($inet.AutoConfigURL)" }
        }
    } catch { }
    $vpnResumo = if ($vpnList.Count -gt 0) { $vpnList -join " | " } else { "Nenhuma" }

    # Auditoria Wi-Fi rapida
    $wifiResumo = "Somente Cabeada (Sem Wi-Fi)"
    $wifiBandAlert = $false
    try {
        $wlanTxt = (& netsh.exe wlan show interfaces 2>$null) -join "`n"
        if ($wlanTxt -and $wlanTxt -notmatch 'nenhuma interface sem fio|no wireless interface') {
            if ($wlanTxt -match '(?:State|Estado)\s*:\s*(conectado|connected)') {
                $wSsid = if ($wlanTxt -match '(?m)^\s*SSID\s*:\s*(.+)$') { $Matches[1].Trim() } else { "-" }
                $wChan = if ($wlanTxt -match '(?m)^\s*(?:Channel|Canal)\s*:\s*(\d+)') { [int]$Matches[1] } else { 0 }
                $wSig  = if ($wlanTxt -match '(?m)^\s*(?:Signal|Sinal)\s*:\s*(\d+)%') { "$($Matches[1])%" } else { "N/D" }
                $wBand = if ($wChan -ge 1 -and $wChan -le 14) { $wifiBandAlert = $true; "2,4 GHz" } elseif ($wChan -ge 32) { "5 GHz" } else { "N/D" }
                $wifiResumo = "$wSsid ($wBand · Canal $wChan · Sinal $wSig)"
            } else {
                $wifiResumo = "Wi-Fi presente (Desconectado)"
            }
        }
    } catch { }

    # Qualidade de Rede (Jitter e Perda rapidos)
    function Invoke-QuickPing([string]$targetHost, [int]$cnt = 4) {
        $rtts = New-Object System.Collections.Generic.List[double]
        $fails = 0
        if ([string]::IsNullOrWhiteSpace($targetHost)) {
            return [PSCustomObject]@{ AvgMs = -1.0; JitterMs = 0.0; LossPct = 100.0; Ok = $false }
        }
        $pg = New-Object System.Net.NetworkInformation.Ping
        try {
            for ($i = 0; $i -lt $cnt; $i++) {
                try {
                    $rp = $pg.Send($targetHost, 500)
                    if ($rp.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) { $rtts.Add([double]$rp.RoundtripTime) }
                    else { $fails++ }
                } catch { $fails++ }
                if ($rtts.Count -eq 0 -and $fails -ge 2) { break }
            }
        } finally { $pg.Dispose() }
        $tot = $rtts.Count + $fails
        $loss = if ($tot -gt 0) { [Math]::Round(($fails / [double]$tot) * 100.0, 1) } else { 100.0 }
        $avg = -1.0; $jit = 0.0
        if ($rtts.Count -gt 0) {
            $avg = [Math]::Round(($rtts | Measure-Object -Average).Average, 1)
            if ($rtts.Count -ge 2) {
                $df = 0.0
                for ($k = 1; $k -lt $rtts.Count; $k++) { $df += [Math]::Abs($rtts[$k] - $rtts[$k - 1]) }
                $jit = [Math]::Round($df / ($rtts.Count - 1), 1)
            }
        }
        return [PSCustomObject]@{ AvgMs = $avg; JitterMs = $jit; LossPct = $loss; Ok = ($rtts.Count -gt 0) }
    }

    $gwQ  = Invoke-QuickPing $gwFinal 4
    $extTarget = "1.1.1.1"
    $extQ = Invoke-QuickPing $extTarget 4
    if (-not $extQ.Ok) {
        $extQ2 = Invoke-QuickPing "8.8.8.8" 2
        if ($extQ2.Ok) { $extTarget = "8.8.8.8"; $extQ = $extQ2 }
    }
    $dnsMs = -1.0
    if ($extQ.Ok) {
        try {
            $swD = [System.Diagnostics.Stopwatch]::StartNew()
            $null = [System.Net.Dns]::GetHostEntry("www.microsoft.com")
            $swD.Stop()
            $dnsMs = [Math]::Round($swD.Elapsed.TotalMilliseconds, 1)
        } catch { }
    }

    # Checklist Bancada Perifericos (%TEMP%\furybench_benchcheck.json)
    $benchSummary = "Nao preenchido no app"
    $benchMap = $null
    $benchPath = Join-Path $env:TEMP "furybench_benchcheck.json"
    if (Test-Path -LiteralPath $benchPath) {
        try {
            $bj = Get-Content -LiteralPath $benchPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($bj -and $bj.summary) {
                $benchSummary = [string]$bj.summary
                $benchMap = $bj
            }
        } catch { }
    }

    return [PSCustomObject]@{
        Vendor          = $vendor
        Model           = $model
        ServiceTag      = $serviceTag
        UUID            = $uuid
        BoardName       = $boardName
        BoardSerial     = $boardSerial
        BiosVersion     = $biosVer
        BiosDate        = $biosDateStr
        BiosAgeYears    = $biosAgeYears
        BiosOutdated    = $biosOutdated
        RamInstalledGB  = [Math]::Round($installedGb, 1)
        RamOccupiedSlots = $occupiedSlots
        RamTotalSlots   = $totalSlots
        RamFreeSlots    = $freeSlots
        RamMaxCapGB     = $maxCapGb
        RamSlots        = $ramSlotsList.ToArray()
        Monitors        = $monitorsList.ToArray()
        PnpErrors       = $pnpErrList.ToArray()
        MacPrincipal    = $macPrincipal
        Ipv4Principal   = $ipv4Principal
        GatewayIp       = if ($gwFinal) { $gwFinal } else { "N/D" }
        DnsPrincipal    = $dnsPrincipal
        VpnResumo       = $vpnResumo
        ProxySummary    = $proxySummary
        WifiResumo      = $wifiResumo
        WifiBandAlert   = $wifiBandAlert
        GwPingAvgMs     = $gwQ.AvgMs
        GwJitterMs      = $gwQ.JitterMs
        GwLossPct       = $gwQ.LossPct
        ExtTarget       = $extTarget
        ExtPingAvgMs    = $extQ.AvgMs
        ExtJitterMs     = $extQ.JitterMs
        ExtLossPct      = $extQ.LossPct
        DnsLookupMs     = $dnsMs
        BenchSummary    = $benchSummary
        BenchData       = $benchMap
    }
}

# =============================================================================
# AUDITORIA CORPORATIVA, REDE (100M vs 1G), DUAL-CHANNEL, PERIFERICOS & STARTUP
# =============================================================================
function Get-CorporateComplianceAudit {
    param([bool]$IsAdmin)

    # 1. RAM Single vs Dual-Channel
    $sticksCount = 0; $totalSlots = 0
    $ramChannelStatus = "Nao identificado"
    $ramSingleAlert = $false
    try {
        $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        $sticksCount = $sticks.Count
        $arr = Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($arr -and $arr.MemoryDevices) { $totalSlots = [int]$arr.MemoryDevices }
        if ($sticksCount -eq 1 -and $totalSlots -ge 2) {
            $ramChannelStatus = "Single-Channel (1/$totalSlots slots - ALERTA)"
            $ramSingleAlert = $true
        } elseif ($sticksCount -ge 2) {
            $slotsTxt = if ($totalSlots -gt 0) { "$sticksCount/$totalSlots" } else { "$sticksCount" }
            $ramChannelStatus = "Dual/Multi-Channel ($slotsTxt slots)"
        } elseif ($sticksCount -eq 1) {
            $ramChannelStatus = "1 modulo ($totalSlots slot(s))"
        }
    } catch { }

    # 1.5 PnP combinado em chamada unica (SecurityDevices, Camera, Image, AudioEndpoint)
    $pnpAll = @()
    try { $pnpAll = @(Get-PnpDevice -Class SecurityDevices, Camera, Image, AudioEndpoint -Status OK -ErrorAction SilentlyContinue) } catch { }

    # 2. TPM 2.0
    $tpmStatus = "Nao detectado"
    $tpmOk = $false
    if ($IsAdmin) {
        try {
            $tpm = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction Stop | Select-Object -First 1
            if ($tpm) {
                $spec = ([string]$tpm.SpecVersion -replace ',.*', '').Trim()
                if ($tpm.IsEnabled_InitialValue -and $tpm.IsActivated_InitialValue) {
                    $tpmStatus = "Ativo (v$spec)"
                    $tpmOk = $true
                } else {
                    $tpmStatus = "Desativado / Inativo (v$spec)"
                }
            }
        } catch { }
    }
    if (-not $tpmOk) {
        try {
            $tpmDev = $pnpAll | Where-Object { $_.Class -eq 'SecurityDevices' -and $_.FriendlyName -match 'TPM|Trusted Platform' } | Select-Object -First 1
            if ($tpmDev) {
                $tpmStatus = if ($tpmDev.FriendlyName -match '2\.0') { "Ativo (TPM 2.0 PnP)" } else { "Ativo ($($tpmDev.FriendlyName))" }
                $tpmOk = $true
            }
        } catch { }
    }

    # 3. Secure Boot
    $secureBootStatus = "Nao verificado"
    $secureBootOk = $false
    try {
        $sbReg = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State" -ErrorAction Stop
        if ($sbReg.UEFISecureBootEnabled -eq 1) {
            $secureBootStatus = "Ativo"
            $secureBootOk = $true
        } elseif ($sbReg.UEFISecureBootEnabled -eq 0) {
            $secureBootStatus = "Desativado"
        }
    } catch {
        try {
            if (Confirm-SecureBootUEFI -ErrorAction Stop) {
                $secureBootStatus = "Ativo"; $secureBootOk = $true
            } else {
                $secureBootStatus = "Desativado"
            }
        } catch { }
    }

    # 4. BitLocker (Unidade C:)
    $bitLockerStatus = "Nao verificado"
    $bitLockerOk = $false
    if ($IsAdmin) {
        try {
            $ev = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftVolumeEncryption -ClassName Win32_EncryptableVolume -ErrorAction Stop | Where-Object { $_.DriveLetter -eq 'C:' } | Select-Object -First 1
            if ($ev) {
                switch ([int]$ev.ProtectionStatus) {
                    1 { $bitLockerStatus = "Protegido (Ativo)"; $bitLockerOk = $true }
                    2 { $bitLockerStatus = "Em Andamento" }
                    default { $bitLockerStatus = "Desativado" }
                }
            }
        } catch { }
    }
    if ($bitLockerStatus -eq "Nao verificado") {
        try {
            $sh = New-Object -ComObject Shell.Application
            $blCode = $sh.NameSpace("C:").Self.ExtendedProperty("System.Volume.BitLockerProtection")
            switch ([int]$blCode) {
                1 { $bitLockerStatus = "Protegido (Ativo)"; $bitLockerOk = $true }
                2 { $bitLockerStatus = "Desativado" }
                3 { $bitLockerStatus = "Criptografando" }
                4 { $bitLockerStatus = "Descriptografando" }
                5 { $bitLockerStatus = "Suspenso" }
                6 { $bitLockerStatus = "Bloqueado" }
                7 { $bitLockerStatus = "Aguardando Ativacao" }
                8 { $bitLockerStatus = "Aguardando Ativacao" }
                default { $bitLockerStatus = "Codigo $blCode" }
            }
        } catch { }
    }

    # 5. Antivirus / EDR (SecurityCenter2)
    $avSummary = "Nenhum detectado"
    $avProtected = $false
    try {
        $avs = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop)
        $avParts = New-Object System.Collections.Generic.List[string]
        foreach ($av in $avs) {
            $stHex = [int]$av.productState
            $isEnabled = ((($stHex -band 0xF000) -shr 12) -eq 1)
            $lbl = if ($isEnabled) { $avProtected = $true; "$($av.displayName) (Ativo)" } else { "$($av.displayName) (Standby)" }
            $avParts.Add($lbl)
        }
        if ($avParts.Count -gt 0) { $avSummary = ($avParts -join " | ") }
    } catch {
        $avSummary = "Nao acessivel via WMI"
    }

    # 6. Ativacao do Windows (consulta rapida sem travar)
    $winActivationStatus = "Enterprise / Nao verificado"
    $winActivated = $false
    try {
        $lics = @(Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-98e3-d6ec3f16059f' AND PartialProductKey IS NOT NULL" -Property Name, LicenseStatus, PartialProductKey -ErrorAction Stop | Where-Object { $_.LicenseStatus -gt 0 -or $_.PartialProductKey })
        $licOk = $lics | Where-Object { $_.LicenseStatus -eq 1 } | Select-Object -First 1
        if ($licOk) {
            $winActivationStatus = "Ativado ($($licOk.Name))"
            $winActivated = $true
        } elseif ($lics.Count -gt 0) {
            $l0 = $lics[0]
            $winActivationStatus = switch ([int]$l0.LicenseStatus) {
                2 { "Periodo de Graca (OOB)" }
                5 { "Modo Notificacao (Sem Licenca)" }
                default { "Status $($l0.LicenseStatus) ($($l0.Name))" }
            }
        }
    } catch { }

    # 7. Rede (100 Mbps vs 1 Gbps / Wi-Fi) + Ping Gateway (.NET rapido com fallback WMI)
    $netAdapters = New-Object System.Collections.Generic.List[object]
    $netLinkSummary = "Sem conexao ativa"
    $netSlowAlert = $false
    $gwIp = ""
    try {
        $dotNics = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
            $_.OperationalStatus -eq 'Up' -and
            $_.NetworkInterfaceType -notin @('Loopback', 'Tunnel') -and
            $_.Description -notmatch 'Hyper-V|Virtual|VMware|VirtualBox|TAP-|WireGuard|ZeroTier|vEthernet|Loopback|Bluetooth|Wintun|Npcap|WAN Miniport'
        })
        foreach ($ad in $dotNics) {
            $spBps = [int64]$ad.Speed
            $ntStr = [string]$ad.NetworkInterfaceType
            $isWired = ($ntStr -in @('Ethernet', 'GigabitEthernet', 'FastEthernetT', 'FastEthernetFx', 'Ethernet3Megabit') -or $ad.Name -match 'Ethernet|LAN')
            $isSlow = ($isWired -and $spBps -gt 0 -and $spBps -lt 1000000000)
            if ($isSlow) { $netSlowAlert = $true }
            $spdFmt = if ($spBps -ge 1000000000) {
                "$([Math]::Round($spBps / 1000000000.0, 1).ToString([System.Globalization.CultureInfo]::InvariantCulture) -replace '\.0$', '') Gbps"
            } elseif ($spBps -ge 1000000) {
                "$([Math]::Round($spBps / 1000000.0, 0)) Mbps"
            } elseif ($spBps -gt 0) {
                "$spBps bps"
            } else {
                "N/D"
            }
            $netAdapters.Add([PSCustomObject]@{
                Nome      = [string]$ad.Name
                Interface = [string]$ad.Description
                LinkSpeed = $spdFmt
                Media     = $ntStr
                SlowAlert = $isSlow
            })
            if (-not $gwIp) {
                try {
                    $gObj = $ad.GetIPProperties().GatewayAddresses | Where-Object {
                        $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                        $_.Address.ToString() -ne '0.0.0.0'
                    } | Select-Object -First 1
                    if ($gObj) { $gwIp = $gObj.Address.ToString() }
                } catch { }
            }
        }
    } catch { }

    if ($netAdapters.Count -eq 0) {
        try {
            $ups = @(Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' })
            foreach ($ad in $ups) {
                $spBps = [int64]$ad.Speed
                $isWired = ([string]$ad.PhysicalMediaType -match '802\.3' -or $ad.Name -match 'Ethernet|LAN|Realtek PCIe|Intel\(R\) Ethernet')
                $isSlow = ($isWired -and $spBps -gt 0 -and $spBps -lt 1000000000)
                if ($isSlow) { $netSlowAlert = $true }
                $netAdapters.Add([PSCustomObject]@{
                    Nome      = [string]$ad.Name
                    Interface = [string]$ad.InterfaceDescription
                    LinkSpeed = [string]$ad.LinkSpeed
                    Media     = [string]$ad.PhysicalMediaType
                    SlowAlert = $isSlow
                })
            }
        } catch {
            $netLinkSummary = "Erro ao consultar adaptadores"
        }
    }
    if ($netAdapters.Count -gt 0) {
        $netLinkSummary = (@($netAdapters | ForEach-Object { "$($_.Nome): $($_.LinkSpeed)" }) -join " | ")
    }

    $gwLatencyMs = -1.0
    $gwLossPct = -1
    if (-not $gwIp) {
        try {
            $rt = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
            if ($rt -and $rt.NextHop -and $rt.NextHop -ne '0.0.0.0') { $gwIp = [string]$rt.NextHop }
        } catch { }
    }
    if ($gwIp) {
        try {
            $pinger = New-Object System.Net.NetworkInformation.Ping
            $rtts = New-Object System.Collections.Generic.List[long]
            $fails = 0
            for ($p = 0; $p -lt 3; $p++) {
                try {
                    $rep = $pinger.Send($gwIp, 700)
                    if ($rep.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                        $rtts.Add([long]$rep.RoundtripTime)
                    } else { $fails++ }
                } catch { $fails++ }
            }
            $pinger.Dispose()
            $gwLossPct = [int][Math]::Round(($fails / 3.0) * 100.0, 0)
            if ($rtts.Count -gt 0) {
                $gwLatencyMs = [Math]::Round(($rtts | Measure-Object -Average).Average, 1)
            }
        } catch { }
    }

    # 8. Perifericos de Reuniao (Camera & Audio) via lista PnP ja coletada
    $cameras = @($pnpAll | Where-Object { $_.Class -in @('Camera', 'Image') } | ForEach-Object { ([string]$_.FriendlyName).Trim() } | Where-Object { $_ })
    $audioEndpoints = @($pnpAll | Where-Object { $_.Class -eq 'AudioEndpoint' } | ForEach-Object { ([string]$_.FriendlyName).Trim() } | Where-Object { $_ })

    # 9. Programas na Inicializacao (Startup)
    $startupItems = New-Object System.Collections.Generic.List[object]
    try {
        $stRaw = @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop)
        foreach ($st in $stRaw) {
            $cmdTxt = ([string]$st.Command -replace '\s+', ' ').Trim()
            if ($cmdTxt.Length -gt 120) { $cmdTxt = $cmdTxt.Substring(0, 117) + "..." }
            $startupItems.Add([PSCustomObject]@{
                Nome        = ([string]$st.Name).Trim()
                Comando     = $cmdTxt
                Localizacao = ([string]$st.Location).Trim()
            })
        }
    } catch { }

    $pawnIoInstalled = $false
    try {
        $pawnIoInstalled = (Test-Path "$env:ProgramFiles\PawnIO\PawnIO.sys") -or (Test-Path "$env:SystemRoot\System32\drivers\PawnIO.sys") -or (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\PawnIO") -or ($null -ne (Get-Service -Name "PawnIO*" -ErrorAction SilentlyContinue))
    } catch { }

    return [PSCustomObject]@{
        RamChannelStatus    = $ramChannelStatus
        RamSingleAlert      = $ramSingleAlert
        RamSticksCount      = $sticksCount
        RamTotalSlots       = $totalSlots
        TpmStatus           = $tpmStatus
        TpmOk               = $tpmOk
        SecureBootStatus    = $secureBootStatus
        SecureBootOk        = $secureBootOk
        BitLockerStatus     = $bitLockerStatus
        BitLockerOk         = $bitLockerOk
        AvSummary           = $avSummary
        AvProtected         = $avProtected
        WinActivationStatus = $winActivationStatus
        WinActivated        = $winActivated
        NetAdapters         = $netAdapters.ToArray()
        NetLinkSummary      = $netLinkSummary
        NetSlowAlert        = $netSlowAlert
        GatewayIp           = $gwIp
        GatewayLatencyMs    = $gwLatencyMs
        GatewayLossPct      = $gwLossPct
        CamerasCount        = $cameras.Count
        CamerasList         = $cameras
        AudioCount          = $audioEndpoints.Count
        AudioList           = $audioEndpoints
        StartupCount        = $startupItems.Count
        StartupItems        = $startupItems.ToArray()
        PawnIoInstalled     = $pawnIoInstalled
    }
}

# =============================================================================
# CSV RETRY + CONSOLIDACAO PASTA CENTRAL DE REDE + NOTIFICACAO WEBHOOK
# =============================================================================
function Append-FuryCsvRow {
    param(
        [string]$CsvPath,
        [string]$CsvHeader,
        [string]$CsvLine,
        [string]$Stamp
    )
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $dir = Split-Path -Parent $CsvPath
            if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            if (-not (Test-Path $CsvPath)) {
                [System.IO.File]::WriteAllText($CsvPath, $CsvHeader + "`r`n", $utf8Bom)
            } else {
                $existingFirst = (Get-Content -Path $CsvPath -TotalCount 1 -Encoding UTF8 -ErrorAction Stop)
                if ($existingFirst -and ($existingFirst -ne $CsvHeader)) {
                    $bakPath = Join-Path $dir ("comparativo_maquinas_backup_{0}.csv" -f $Stamp)
                    Move-Item -Path $CsvPath -Destination $bakPath -Force
                    [System.IO.File]::WriteAllText($CsvPath, $CsvHeader + "`r`n", $utf8Bom)
                    Write-Warn "Comparativo CSV anterior movido para '$bakPath' devido a novas colunas."
                }
            }
            [System.IO.File]::AppendAllText($CsvPath, $CsvLine + "`r`n", $utf8Bom)
            return $true
        } catch {
            if ($attempt -eq 3) { throw }
            Start-Sleep -Milliseconds 350
        }
    }
    return $false
}

function Send-FuryWebhookNotification {
    param(
        [string]$WebhookUrl,
        [string]$Hostname,
        [string]$Patrimonio,
        [string]$Setor,
        [string]$Tecnico,
        [string]$TipoEstacao,
        [string]$ModoExecucao,
        [int]$ScoreGeral,
        $WinHealth,
        $ThermalSummary,
        $StorageBat,
        $Compliance,
        [bool]$AlertarSempre
    )
    if ([string]::IsNullOrWhiteSpace($WebhookUrl)) { return }
    $hasCritical = ($WinHealth.Status -eq "CRITICO" -or $WinHealth.WheaErrors -gt 0 -or $ThermalSummary.PeakOverallC -ge 87.0 -or $StorageBat.DiskHealthStatus -eq "CRITICO")
    $hasWarning  = ($WinHealth.Status -ne "ESTAVEL" -or $ThermalSummary.PeakOverallC -ge 85.0 -or $StorageBat.DiskHealthStatus -ne "SAUDAVEL" -or ($StorageBat.HasBattery -and $StorageBat.BatteryHealthPct -ge 0 -and $StorageBat.BatteryHealthPct -lt 60.0) -or $Compliance.NetSlowAlert)
    if (-not $AlertarSempre -and -not $hasWarning -and -not $hasCritical) {
        Write-Info "Webhook : nenhum alerta critico encontrado (envio suprimido — use -AlertarSempre se desejar notificar sempre)."
        return
    }

    $sevLabel = if ($hasCritical) { "CRITICO" } elseif ($hasWarning) { "ATENCAO" } else { "INFORMATIVO" }
    $colorDec = if ($hasCritical) { 15680580 } elseif ($hasWarning) { 16096779 } else { 2278750 }
    $colorHex = if ($hasCritical) { "EF4444" } elseif ($hasWarning) { "F59E0B" } else { "22C55E" }

    $picoTxt  = if ($ThermalSummary.AnySensorAvailable) { "$(Fmt-Inv $ThermalSummary.PeakOverallC 1) C ($($ThermalSummary.PeakComponent))" } else { "N/D" }
    $ssdTxt   = if ($StorageBat.DiskRemainingLifePct -ge 0) { "$($StorageBat.DiskHealthStatus) ($($StorageBat.DiskRemainingLifePct)% vida)" } else { $StorageBat.DiskHealthStatus }
    $batTxt   = if ($StorageBat.HasBattery -and $StorageBat.BatteryHealthPct -ge 0) { "$(Fmt-Inv $StorageBat.BatteryHealthPct 1)% ($($StorageBat.BatteryStatus))" } elseif ($StorageBat.HasBattery) { "N/D" } else { "AC Direto" }
    $notaTxt  = if ($ScoreGeral -ge 0) { "$ScoreGeral/100" } else { "Raio-X 5s" }
    $ativoTxt = @($Patrimonio, $Setor, $Tecnico) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $metaStr  = if ($ativoTxt.Count -gt 0) { " | " + ($ativoTxt -join " / ") } else { "" }

    $msgSummary = "Maquina: $Hostname$metaStr | Modo: $TipoEstacao/$ModoExecucao | Nota: $notaTxt | Pico: $picoTxt | Win7d: $($WinHealth.Status) (Desl:$($WinHealth.UnexpectedShutdowns), BSOD:$($WinHealth.BsodCount), WHEA:$($WinHealth.WheaErrors), Disco:$($WinHealth.DiskErrors)) | SSD: $ssdTxt | Bateria: $batTxt | Rede: $($Compliance.NetLinkSummary)"

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $payloadObj = $null
        if ($WebhookUrl -match 'discord(?:app)?\.com/api/webhooks') {
            $payloadObj = @{
                username = "FURYBENCH PRO"
                embeds   = @(@{
                    title       = "[$sevLabel] FURYBENCH PRO - $Hostname ($TipoEstacao / $ModoExecucao)"
                    description = $WinHealth.Summary
                    color       = $colorDec
                    fields      = @(
                        @{ name = "Nota / Modo"; value = $notaTxt; inline = $true },
                        @{ name = "Pico Termico"; value = $picoTxt; inline = $true },
                        @{ name = "Win 7d + WHEA"; value = "$($WinHealth.Status) (Desl:$($WinHealth.UnexpectedShutdowns) BSOD:$($WinHealth.BsodCount) WHEA:$($WinHealth.WheaErrors) Disco:$($WinHealth.DiskErrors))"; inline = $false },
                        @{ name = "SSD & Bateria"; value = "SSD: $ssdTxt | Bat: $batTxt"; inline = $true },
                        @{ name = "Rede"; value = $Compliance.NetLinkSummary; inline = $true }
                    )
                    timestamp   = (Get-Date).ToUniversalTime().ToString("o")
                })
            }
        } elseif ($WebhookUrl -match 'webhook\.office\.com|office365\.com|logic\.azure\.com|powerplatform') {
            $payloadObj = @{
                "@type"      = "MessageCard"
                "@context"   = "http://schema.org/extensions"
                themeColor   = $colorHex
                summary      = "FURYBENCH [$sevLabel] $Hostname"
                title        = "FURYBENCH PRO [$sevLabel] - $Hostname$metaStr"
                text         = $msgSummary
                sections     = @(@{
                    facts = @(
                        @{ name = "Estacao / Modo"; value = "$TipoEstacao / $ModoExecucao ($notaTxt)" },
                        @{ name = "Windows 7 Dias"; value = $WinHealth.Summary },
                        @{ name = "Pico Termico"; value = $picoTxt },
                        @{ name = "SSD / Bateria"; value = "$ssdTxt | $batTxt" },
                        @{ name = "Rede / RAM"; value = "$($Compliance.NetLinkSummary) | $($Compliance.RamChannelStatus)" }
                    )
                })
            }
        } else {
            $payloadObj = @{
                source        = "FURYBENCH PRO"
                severity      = $sevLabel
                timestamp     = (Get-Date).ToString("o")
                hostname      = $Hostname
                patrimonio    = $Patrimonio
                setor         = $Setor
                tecnico       = $Tecnico
                estacao       = $TipoEstacao
                modo          = $ModoExecucao
                score_geral   = $ScoreGeral
                pico_temp_c   = $ThermalSummary.PeakOverallC
                win7d_status  = $WinHealth.Status
                win7d_resumo  = $WinHealth.Summary
                win7d_deslig  = $WinHealth.UnexpectedShutdowns
                win7d_bsod    = $WinHealth.BsodCount
                win7d_whea    = $WinHealth.WheaErrors
                win7d_disco   = $WinHealth.DiskErrors
                ssd_status    = $StorageBat.DiskHealthStatus
                ssd_vida_pct  = $StorageBat.DiskRemainingLifePct
                bat_vida_pct  = $StorageBat.BatteryHealthPct
                rede_link     = $Compliance.NetLinkSummary
                ram_canal     = $Compliance.RamChannelStatus
                summary_text  = $msgSummary
            }
        }

        $jsonBody = ConvertTo-Json -InputObject $payloadObj -Depth 6 -Compress
        $utf8Bytes = [System.Text.Encoding]::UTF8.GetBytes($jsonBody)
        $null = Invoke-RestMethod -Uri $WebhookUrl -Method Post -Body $utf8Bytes -ContentType "application/json; charset=utf-8" -TimeoutSec 10
        Write-Ok "Webhook : Notificacao [$sevLabel] enviada com sucesso!"
    } catch {
        Write-Warn "Webhook : Falha ao enviar notificacao ($($_.Exception.Message))."
    }
}

function Sync-CentralShareAndNotify {
    param(
        [string]$PastaCentral,
        [string]$LocalHtmlPath,
        [string]$CsvHeader,
        [string]$CsvLine,
        [string]$Stamp,
        [string]$WebhookUrl,
        [string]$Hostname,
        [string]$Patrimonio,
        [string]$Setor,
        [string]$Tecnico,
        [string]$TipoEstacao,
        [string]$ModoExecucao,
        [int]$ScoreGeral,
        $WinHealth,
        $ThermalSummary,
        $StorageBat,
        $Compliance,
        [bool]$AlertarSempre
    )
    if (-not [string]::IsNullOrWhiteSpace($PastaCentral)) {
        try {
            if (-not (Test-Path $PastaCentral)) {
                New-Item -ItemType Directory -Path $PastaCentral -Force -ErrorAction Stop | Out-Null
            }
            $destHtml = Join-Path $PastaCentral (Split-Path -Leaf $LocalHtmlPath)
            Copy-Item -Path $LocalHtmlPath -Destination $destHtml -Force
            $centralCsv  = Join-Path $PastaCentral "comparativo_maquinas.csv"
            $centralDash = Join-Path $PastaCentral "DASHBOARD_FURYBENCH.html"
            $null = Append-FuryCsvRow -CsvPath $centralCsv -CsvHeader $CsvHeader -CsvLine $CsvLine -Stamp $Stamp
            Update-FuryBenchDashboard -CsvPath $centralCsv -DashboardPath $centralDash
            Write-Ok "Pasta Central: Laudo e Dashboard da empresa atualizados em '$PastaCentral'"
        } catch {
            Write-Warn "Pasta Central: Nao foi possivel gravar em '$PastaCentral' ($($_.Exception.Message))."
        }
    }

    Send-FuryWebhookNotification -WebhookUrl $WebhookUrl -Hostname $Hostname -Patrimonio $Patrimonio -Setor $Setor `
        -Tecnico $Tecnico -TipoEstacao $TipoEstacao -ModoExecucao $ModoExecucao -ScoreGeral $ScoreGeral `
        -WinHealth $WinHealth -ThermalSummary $ThermalSummary -StorageBat $StorageBat `
        -Compliance $Compliance -AlertarSempre $AlertarSempre
}

# =============================================================================
# DASHBOARD CONSOLIDADO OFFLINE DA FROTA (resultados\DASHBOARD_FURYBENCH.html)
# =============================================================================
function Update-FuryBenchDashboard {
    param(
        [string]$CsvPath,
        [string]$DashboardPath
    )
    if (-not (Test-Path $CsvPath)) { return }
    $lines = @([System.IO.File]::ReadAllLines($CsvPath, [System.Text.Encoding]::UTF8) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($lines.Count -lt 1) { return }

    $headers = $lines[0].Split(';')
    $idxMap = @{}
    for ($i = 0; $i -lt $headers.Length; $i++) {
        $k = $headers[$i].Trim()
        if (-not [string]::IsNullOrEmpty($k)) { $idxMap[$k] = $i }
    }

    function Get-Col($parts, [string]$colName, [string]$defVal = "") {
        if ($idxMap.ContainsKey($colName)) {
            $idx = [int]$idxMap[$colName]
            if ($idx -ge 0 -and $idx -lt $parts.Length) { return $parts[$idx].Trim() }
        }
        return $defVal
    }
    function Parse-InvNum([string]$s, [double]$defVal = 0.0) {
        if ([string]::IsNullOrWhiteSpace($s)) { return $defVal }
        $norm = $s.Trim().Replace(',', '.')
        $v = 0.0
        if ([double]::TryParse($norm, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) {
            return $v
        }
        return $defVal
    }

    $rowsList = New-Object System.Collections.Generic.List[object]
    for ($r = 1; $r -lt $lines.Count; $r++) {
        $parts = $lines[$r].Split(';')
        if ($parts.Length -lt 10) { continue }
        $rowsList.Add([PSCustomObject]@{
            Data_Hora           = Get-Col $parts 'Data_Hora'
            Maquina             = Get-Col $parts 'Maquina'
            Usuario             = Get-Col $parts 'Usuario'
            Tipo_Estacao        = Get-Col $parts 'Tipo_Estacao'
            Modo_Teste          = Get-Col $parts 'Modo_Teste'
            CPU                 = Get-Col $parts 'CPU'
            RAM_GB              = Parse-InvNum (Get-Col $parts 'RAM_GB') 0
            Disco_C_Tipo        = Get-Col $parts 'Disco_C_Tipo'
            GPU                 = Get-Col $parts 'GPU'
            Score_Geral         = [int](Parse-InvNum (Get-Col $parts 'Score_Geral' '-1') -1)
            Nota_Corporativo    = [int](Parse-InvNum (Get-Col $parts 'Nota_Corporativo' '-1') -1)
            Teto_Sustentavel    = [double](Parse-InvNum (Get-Col $parts 'Teto_Sustentavel_Pct' '0') 0)
            Estab_Termica       = [double](Parse-InvNum (Get-Col $parts 'Estabilidade_Termica_Pct' '0') 0)
            Limpeza_MB          = [double](Parse-InvNum (Get-Col $parts 'Limpeza_MB_Liberados' '0') 0)
            FurMark2_Score      = [int](Parse-InvNum (Get-Col $parts 'FurMark2_Score' '0') 0)
            FurMark2_FPS        = [int](Parse-InvNum (Get-Col $parts 'FurMark2_FPS' '0') 0)
            Pico_CPU_C          = [double](Parse-InvNum (Get-Col $parts 'Pico_CPU_C' '-1') -1)
            Pico_GPU_C          = [double](Parse-InvNum (Get-Col $parts 'Pico_GPU_C' '-1') -1)
            Pico_SSD_C          = [double](Parse-InvNum (Get-Col $parts 'Pico_SSD_C' '-1') -1)
            Pico_Geral_C        = [double](Parse-InvNum (Get-Col $parts 'Pico_Geral_C' '-1') -1)
            Status_Termico      = Get-Col $parts 'Status_Termico' 'N/D'
            Fonte_Termica       = Get-Col $parts 'Fonte_Termica' ''
            Win7d_Status        = Get-Col $parts 'Win7d_Status' 'N/D'
            Win7d_Desligamentos = [int](Parse-InvNum (Get-Col $parts 'Win7d_Desligamentos_Inesperados' '0') 0)
            Win7d_BSOD          = [int](Parse-InvNum (Get-Col $parts 'Win7d_BSOD' '0') 0)
            Win7d_Termico       = [int](Parse-InvNum (Get-Col $parts 'Win7d_Termico' '0') 0)
            Win7d_Erros_Disco   = [int](Parse-InvNum (Get-Col $parts 'Win7d_Erros_Disco' '0') 0)
            Win7d_Erros_Video   = [int](Parse-InvNum (Get-Col $parts 'Win7d_Erros_Video' '0') 0)
            Win7d_Crashes_App   = [int](Parse-InvNum (Get-Col $parts 'Win7d_Crashes_App' '0') 0)
            Win7d_WHEA          = [int](Parse-InvNum (Get-Col $parts 'Win7d_WHEA' '0') 0)
            Relatorio_HTML      = Get-Col $parts 'Relatorio_HTML' ''
            Recomendacao        = Get-Col $parts 'Recomendacao_Corporativa' ''
            Patrimonio          = Get-Col $parts 'Patrimonio' ''
            Setor               = Get-Col $parts 'Setor' ''
            Tecnico             = Get-Col $parts 'Tecnico' ''
            SSD_Saude           = Get-Col $parts 'SSD_Saude' 'N/D'
            SSD_Vida_Util_Pct   = [int](Parse-InvNum (Get-Col $parts 'SSD_Vida_Util_Pct' '-1') -1)
            SSD_Erros_SMART     = [int](Parse-InvNum (Get-Col $parts 'SSD_Erros_SMART' '0') 0)
            Bateria_Saude_Pct   = [double](Parse-InvNum (Get-Col $parts 'Bateria_Saude_Pct' '-1') -1)
            Bateria_Ciclos      = [int](Parse-InvNum (Get-Col $parts 'Bateria_Ciclos' '-1') -1)
            RAM_Canal           = Get-Col $parts 'RAM_Canal' 'N/D'
            TPM_Status          = Get-Col $parts 'TPM_Status' 'N/D'
            SecureBoot_Status   = Get-Col $parts 'SecureBoot_Status' 'N/D'
            BitLocker_Status    = Get-Col $parts 'BitLocker_Status' 'N/D'
            Antivirus_Resumo    = Get-Col $parts 'Antivirus_Resumo' 'N/D'
            Rede_Link           = Get-Col $parts 'Rede_Link' 'N/D'
            Startup_Qtd         = [int](Parse-InvNum (Get-Col $parts 'Startup_Qtd' '0') 0)
            Service_Tag         = Get-Col $parts 'Service_Tag' ''
            RAM_Slots_Livres    = [int](Parse-InvNum (Get-Col $parts 'RAM_Slots_Livres' '0') 0)
            WiFi_Resumo         = Get-Col $parts 'WiFi_Resumo' ''
            Rede_Jitter_ms      = [double](Parse-InvNum (Get-Col $parts 'Rede_Jitter_ms' '-1') -1)
            Bancada_Resumo      = Get-Col $parts 'Bancada_Resumo' ''
        })
    }

    $jsonPayload = if ($rowsList.Count -gt 0) {
        ConvertTo-Json -InputObject @($rowsList.ToArray()) -Depth 4 -Compress
    } else {
        "[]"
    }
    $jsonPayload = $jsonPayload -replace '<', '\u003c' -replace '>', '\u003e' -replace '&', '\u0026'

    $template = @'
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="UTF-8">
<title>FURYBENCH PRO — Painel Consolidado da Frota</title>
<style>
  * { box-sizing: border-box; }
  ::-webkit-scrollbar { width: 8px; height: 8px; }
  ::-webkit-scrollbar-track { background: rgba(7,22,16,0.65); }
  ::-webkit-scrollbar-thumb { background: rgba(62,107,85,0.65); border-radius: 999px; }
  ::-webkit-scrollbar-thumb:hover { background: rgba(232,193,90,0.65); }
  .cursor-glow { position: fixed; top: 0; left: 0; width: 520px; height: 520px; margin-left: -260px; margin-top: -260px; border-radius: 50%; pointer-events: none; z-index: 0; opacity: 0; background: radial-gradient(circle, rgba(232,193,90,0.13) 0%, rgba(233,247,217,0.055) 28%, rgba(62,107,85,0.04) 52%, rgba(11,31,23,0) 74%); filter: blur(28px); transform: translate3d(-999px,-999px,0); transition: opacity .45s ease; will-change: transform, opacity; }
  .cursor-glow.is-active { opacity: 1; }
  @media (prefers-reduced-motion: reduce) { .cursor-glow { display: none !important; } }
  body { font-family: 'Segoe UI', system-ui, -apple-system, sans-serif; background: linear-gradient(145deg, #071610 0%, #0B1F17 48%, #102B20 100%) fixed; color: #CCE3BA; margin: 0; padding: 22px; }
  .wrap { max-width: 1380px; margin: 0 auto; position: relative; z-index: 1; }
  .mono { font-family: 'Consolas', 'Cascadia Mono', ui-monospace, monospace; text-transform: uppercase; letter-spacing: .06em; }
  .header { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px) saturate(160%); -webkit-backdrop-filter: blur(12px) saturate(160%); border: 1px solid rgba(62,107,85,0.48); padding: 18px 22px; border-radius: 14px; box-shadow: 0 12px 32px rgba(4,12,9,0.52); display: flex; justify-content: space-between; align-items: center; gap: 16px; flex-wrap: wrap; margin-bottom: 14px; }
  .header h1 { margin: 0 0 5px 0; font-size: 21px; color: #E9F7D9; font-weight: 800; letter-spacing: -0.01em; }
  .header .sub { color: #89AE9A; font-size: 12.5px; }
  .pill { display: inline-block; padding: 4px 11px; border-radius: 999px; font-family: 'Consolas', monospace; font-size: 11px; font-weight: 700; letter-spacing: .06em; text-transform: uppercase; border: 1px solid rgba(232,193,90,0.45); background: rgba(232,193,90,0.14); color: #E8C15A; margin-bottom: 8px; }
  .kpis { display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 10px; margin-bottom: 14px; }
  .kpi { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px); border: 1px solid rgba(62,107,85,0.48); border-radius: 14px; padding: 15px 17px; box-shadow: 0 10px 26px rgba(4,12,9,0.44); }
  .kpi-lbl { font-family: 'Consolas', monospace; font-size: 11px; color: #89AE9A; text-transform: uppercase; letter-spacing: .06em; font-weight: 700; }
  .kpi-val { font-size: 24px; font-weight: 800; margin: 5px 0 3px 0; color: #E9F7D9; }
  .kpi-sub { font-size: 12px; color: #89AE9A; }
  .grid-2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(430px, 1fr)); gap: 14px; margin-bottom: 14px; }
  .card { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px) saturate(160%); -webkit-backdrop-filter: blur(12px) saturate(160%); border: 1px solid rgba(62,107,85,0.48); border-radius: 14px; box-shadow: 0 12px 32px rgba(4,12,9,0.46); padding: 16px 18px; margin-bottom: 14px; }
  .card h2 { margin: 0 0 12px 0; font-family: 'Consolas', monospace; font-size: 12.5px; text-transform: uppercase; letter-spacing: .06em; color: #E9F7D9; border-bottom: 1px solid rgba(62,107,85,0.44); padding-bottom: 8px; }
  .bar-row { margin-bottom: 11px; }
  .bar-meta { display: flex; justify-content: space-between; font-size: 12.5px; margin-bottom: 4px; gap: 8px; color: #E9F7D9; }
  .bar-track { background: rgba(7,22,16,0.82); border: 1px solid rgba(62,107,85,0.45); border-radius: 999px; height: 9px; overflow: hidden; }
  .bar-fill { height: 100%; border-radius: 999px; transition: width .2s ease; }
  .filters { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; margin-bottom: 14px; background: rgba(7,22,16,0.74); border: 1px solid rgba(62,107,85,0.45); border-radius: 12px; padding: 11px; }
  input[type="text"], select { background: rgba(7,22,16,0.86); color: #E9F7D9; border: 1px solid rgba(240,246,238,0.30); border-radius: 9px; padding: 8px 11px; font-size: 12.5px; outline: none; }
  input[type="text"]::placeholder { color: #89AE9A; }
  input[type="text"]:focus, select:focus { border-color: #E8C15A; background: #0B1F17; }
  select option { background: #0B1F17; color: #E9F7D9; }
  input[type="text"] { min-width: 240px; flex: 1; }
  .btn-pill { background: rgba(24,56,43,0.86); color: #E9F7D9; border: 1px solid rgba(240,246,238,0.30); border-radius: 9px; padding: 7px 12px; font-family: 'Segoe UI', sans-serif; font-size: 12px; font-weight: 700; cursor: pointer; transition: transform .16s ease, background .16s ease, border-color .16s ease; }
  .btn-pill:hover { background: rgba(33,72,56,0.95); border-color: #E8C15A; transform: translateY(-1px); }
  .btn-pill.active { background: #E8C15A; color: #0B1F17; border-color: #E8C15A; }
  .table-wrap { overflow-x: auto; border: 1px solid rgba(62,107,85,0.45); border-radius: 12px; background: rgba(7,22,16,0.68); }
  table { width: 100%; border-collapse: collapse; font-size: 12.5px; color: #E9F7D9; }
  th, td { text-align: left; padding: 10px 10px; border-bottom: 1px solid rgba(62,107,85,0.34); vertical-align: top; }
  th { background: rgba(7,22,16,0.88); color: #89AE9A; font-family: 'Consolas', monospace; font-weight: 700; font-size: 11px; text-transform: uppercase; letter-spacing: .05em; cursor: pointer; user-select: none; white-space: nowrap; }
  th:hover { color: #E8C15A; }
  .badge { padding: 3px 9px; border-radius: 999px; font-family: 'Consolas', monospace; font-weight: 700; font-size: 11px; display: inline-block; white-space: nowrap; border: 1px solid rgba(62,107,85,0.52); }
  .btn-open { display: inline-block; padding: 6px 11px; border-radius: 8px; background: #E8C15A; color: #0B1F17; border: 1px solid #F3D37A; text-decoration: none; font-size: 12px; font-weight: 700; white-space: nowrap; transition: transform .16s ease, background .16s ease; }
  .btn-open:hover { background: #F3D37A; transform: translateY(-1px); }
  .muted { color: #89AE9A; font-size: 12px; }
  .footer { text-align: center; font-family: 'Consolas', monospace; font-size: 11.5px; color: #89AE9A; margin-top: 12px; text-transform: uppercase; letter-spacing: .06em; }
</style>
</head>
<body>
<div id="cursorGlow" class="cursor-glow" aria-hidden="true"></div>
<div class="wrap">
  <div class="header">
    <div>
      <div class="pill">FURYBENCH PRO // PAINEL CONSOLIDADO DA FROTA</div>
      <h1>Telemetria Termica (&deg;C), Inventario, Rede e Conformidade</h1>
      <div class="sub">Atualizado automaticamente em __UPDATED_AT__ | Fonte: <code>comparativo_maquinas.csv</code> (98 indicadores KPI | Execucao Offline)</div>
    </div>
    <div>
      <button class="btn-pill" onclick="resetFilters()">Limpar Filtros</button>
    </div>
  </div>

  <div class="kpis" id="kpiRow"></div>

  <div class="grid-2">
    <div class="card">
      <h2>Ranking de Pico Termico Registrado (&deg;C)</h2>
      <div id="tempBars"></div>
    </div>
    <div class="card">
      <h2>Notas (0&ndash;100) &amp; Status Windows 7d / Raio-X</h2>
      <div id="scoreBars"></div>
    </div>
  </div>

  <div class="card">
    <h2>Historico Completo de Avaliacoes, Auditorias Raio-X &amp; Laudos</h2>
    <div class="filters">
      <input type="text" id="txtSearch" placeholder="Buscar maquina, Service Tag, patrimonio, setor, tecnico, CPU ou GPU..." oninput="renderAll()">
      <select id="selStation" onchange="renderAll()">
        <option value="ALL">Estacao: Todas</option>
        <option value="Desktop">Desktop</option>
        <option value="Notebook">Notebook</option>
      </select>
      <select id="selMode" onchange="renderAll()">
        <option value="ALL">Modo: Todos</option>
        <option value="Corporativo">Corporativo</option>
        <option value="Pesado">Pesado</option>
        <option value="Raio-X">Raio-X (5s)</option>
      </select>
      <button class="btn-pill active" id="fAll" onclick="setQuickFilter('ALL')">Todos</button>
      <button class="btn-pill" id="fWinAlert" onclick="setQuickFilter('WIN_ALERT')">Alertas Windows 7d</button>
      <button class="btn-pill" id="fHwAlert" onclick="setQuickFilter('HW_ALERT')">Alertas SSD / Bat / Rede</button>
      <button class="btn-pill" id="fHot" onclick="setQuickFilter('HOT')">Pico &ge; 80&deg;C</button>
      <button class="btn-pill" id="fRaioX" onclick="setQuickFilter('RAIOX')">Somente Raio-X</button>
      <button class="btn-pill" id="fLow" onclick="setQuickFilter('LOW')">Nota &lt; 70</button>
    </div>
    <div class="table-wrap">
      <table>
        <thead>
          <tr>
            <th onclick="sortBy('Data_Hora')">Data &#x21D5;</th>
            <th onclick="sortBy('Maquina')">Maquina / Tag / Hardware &#x21D5;</th>
            <th onclick="sortBy('Tipo_Estacao')">Estacao / Modo &#x21D5;</th>
            <th onclick="sortBy('Score_Geral')">Nota &#x21D5;</th>
            <th onclick="sortBy('Pico_Geral_C')">Pico (&deg;C) &#x21D5;</th>
            <th onclick="sortBy('SSD_Saude')">SSD / Bateria &#x21D5;</th>
            <th onclick="sortBy('Rede_Link')">Conformidade &amp; Rede &#x21D5;</th>
            <th onclick="sortBy('Win7d_Status')">Windows 7d + WHEA &#x21D5;</th>
            <th>Relatorio</th>
          </tr>
        </thead>
        <tbody id="tblBody"></tbody>
      </table>
    </div>
  </div>

  <div class="footer">FURYBENCH PRO | Dashboard Offline consolidado a partir de comparativo_maquinas.csv</div>
</div>

<script>
const RAW_ROWS = __DASHBOARD_JSON__;
let quickFilter = 'ALL';
let sortKey = 'Data_Hora';
let sortDir = -1;

function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}
function tempColor(t) {
  if (t < 15) return '#89AE9A';
  if (t >= 87) return '#F87171';
  if (t >= 75) return '#FB923C';
  return '#34D399';
}
function scoreColor(s) {
  if (s < 0) return '#E8C15A';
  if (s >= 75) return '#E8C15A';
  if (s >= 60) return '#FB923C';
  return '#F87171';
}
function winBadge(st) {
  if (st === 'CRITICO') return '<span class="badge" style="background:rgba(248,113,113,0.16);color:#F87171;">CRITICO</span>';
  if (st === 'ATENCAO') return '<span class="badge" style="background:rgba(251,146,60,0.16);color:#FB923C;">ATENCAO</span>';
  if (st === 'ESTAVEL') return '<span class="badge" style="background:rgba(52,211,153,0.16);color:#34D399;">ESTAVEL</span>';
  return '<span class="badge" style="background:rgba(7,22,16,0.72);color:#89AE9A;">' + esc(st || 'N/D') + '</span>';
}
function hasHwAlert(r) {
  const slowNet = /100\s*Mbps|10\s*Mbps/i.test(r.Rede_Link || '');
  const lowBat  = (typeof r.Bateria_Saude_Pct === 'number' && r.Bateria_Saude_Pct >= 0 && r.Bateria_Saude_Pct < 60);
  const badSsd  = (r.SSD_Saude === 'CRITICO' || r.SSD_Saude === 'ATENCAO' || r.SSD_Erros_SMART > 0);
  const singleRam = /Single-Channel/i.test(r.RAM_Canal || '');
  return slowNet || lowBat || badSsd || singleRam || (r.Win7d_WHEA > 0);
}
function setQuickFilter(mode) {
  quickFilter = mode;
  ['fAll','fWinAlert','fHwAlert','fHot','fRaioX','fLow'].forEach(id => document.getElementById(id).classList.remove('active'));
  const map = { ALL:'fAll', WIN_ALERT:'fWinAlert', HW_ALERT:'fHwAlert', HOT:'fHot', RAIOX:'fRaioX', LOW:'fLow' };
  if (map[mode]) document.getElementById(map[mode]).classList.add('active');
  renderAll();
}
function resetFilters() {
  document.getElementById('txtSearch').value = '';
  document.getElementById('selStation').value = 'ALL';
  document.getElementById('selMode').value = 'ALL';
  setQuickFilter('ALL');
}
function sortBy(key) {
  if (sortKey === key) sortDir = -sortDir;
  else { sortKey = key; sortDir = (key === 'Maquina' || key === 'Tipo_Estacao') ? 1 : -1; }
  renderAll();
}
function parseBrDate(s) {
  const m = String(s || '').match(/^(\d{2})\/(\d{2})\/(\d{4})\s+(\d{2}):(\d{2}):(\d{2})/);
  if (!m) return 0;
  return new Date(+m[3], +m[2]-1, +m[1], +m[4], +m[5], +m[6]).getTime();
}
function getFiltered() {
  const q = document.getElementById('txtSearch').value.trim().toLowerCase();
  const st = document.getElementById('selStation').value;
  const md = document.getElementById('selMode').value;
  return RAW_ROWS.filter(r => {
    if (st !== 'ALL' && r.Tipo_Estacao !== st) return false;
    if (md !== 'ALL' && r.Modo_Teste !== md) return false;
    if (quickFilter === 'WIN_ALERT' && r.Win7d_Status === 'ESTAVEL') return false;
    if (quickFilter === 'HW_ALERT' && !hasHwAlert(r)) return false;
    if (quickFilter === 'HOT' && !(r.Pico_Geral_C >= 80)) return false;
    if (quickFilter === 'RAIOX' && r.Modo_Teste !== 'Raio-X') return false;
    if (quickFilter === 'LOW' && !(r.Score_Geral >= 0 && r.Score_Geral < 70)) return false;
    if (q) {
      const hay = (r.Maquina + ' ' + (r.Service_Tag || '') + ' ' + (r.Patrimonio || '') + ' ' + (r.Setor || '') + ' ' + (r.Tecnico || '') + ' ' + r.CPU + ' ' + r.GPU + ' ' + r.Usuario + ' ' + r.Modo_Teste).toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  }).sort((a, b) => {
    if (sortKey === 'Data_Hora') return (parseBrDate(a.Data_Hora) - parseBrDate(b.Data_Hora)) * sortDir;
    const va = a[sortKey], vb = b[sortKey];
    if (typeof va === 'number' && typeof vb === 'number') return (va - vb) * sortDir;
    return String(va || '').localeCompare(String(vb || '')) * sortDir;
  });
}
function fmtT(v) { return (typeof v === 'number' && v >= 15) ? (v.toFixed(1) + '&deg;C') : 'N/D'; }

function renderAll() {
  const rows = getFiltered();
  const uniqueMachines = new Set(rows.map(r => r.Maquina)).size;
  const scoredRows = rows.filter(r => typeof r.Score_Geral === 'number' && r.Score_Geral >= 0);
  const avgScore = scoredRows.length ? Math.round(scoredRows.reduce((s, r) => s + r.Score_Geral, 0) / scoredRows.length) : -1;
  const avgCorp  = scoredRows.length ? Math.round(scoredRows.reduce((s, r) => s + (r.Nota_Corporativo >= 0 ? r.Nota_Corporativo : 0), 0) / scoredRows.length) : -1;
  const hotRow   = rows.reduce((best, r) => (r.Pico_Geral_C > (best ? best.Pico_Geral_C : -1) ? r : best), null);
  const maxTemp  = (hotRow && hotRow.Pico_Geral_C >= 15) ? hotRow.Pico_Geral_C : -1;
  const winAlertRows = rows.filter(r => r.Win7d_Status === 'CRITICO' || r.Win7d_Status === 'ATENCAO');
  const winAlertMachines = new Set(winAlertRows.map(r => r.Maquina)).size;
  const hwAlertCount = rows.filter(hasHwAlert).length;
  const sumMbCleaned = rows.reduce((s, r) => s + (r.Limpeza_MB || 0), 0);

  document.getElementById('kpiRow').innerHTML = `
    <div class="kpi"><div class="kpi-lbl">Testes / Maquinas</div><div class="kpi-val">${rows.length} <span style="font-size:14px;color:#89AE9A;font-weight:600;">(${uniqueMachines} PCs)</span></div><div class="kpi-sub">Total no historico filtrado: ${RAW_ROWS.length}</div></div>
    <div class="kpi"><div class="kpi-lbl">Nota Media Benchmarks</div><div class="kpi-val" style="color:${avgScore >= 0 ? scoreColor(avgScore) : '#E8C15A'};">${avgScore >= 0 ? avgScore + '<span style="font-size:14px;color:#89AE9A;">/100</span>' : 'Raio-X'}</div><div class="kpi-sub">${avgCorp >= 0 ? 'Corp media: <strong>' + avgCorp + '/100</strong> (' + scoredRows.length + ' bench)' : 'Apenas auditorias Raio-X'}</div></div>
    <div class="kpi"><div class="kpi-lbl">Maior Pico Termico</div><div class="kpi-val" style="color:${tempColor(maxTemp)};">${maxTemp >= 15 ? maxTemp.toFixed(1) + '&deg;C' : 'N/D'}</div><div class="kpi-sub">${maxTemp >= 15 ? esc(hotRow.Maquina + ' (' + hotRow.Modo_Teste + ')') : 'Admin + PawnIO para CPU/NVMe'}</div></div>
    <div class="kpi"><div class="kpi-lbl">Alertas Windows (7d)</div><div class="kpi-val" style="color:${winAlertMachines > 0 ? '#FB923C' : '#34D399'};">${winAlertMachines} <span style="font-size:14px;color:#89AE9A;font-weight:600;">PC(s)</span></div><div class="kpi-sub">${winAlertRows.length} log(s) c/ alerta | HW: ${hwAlertCount}</div></div>
    <div class="kpi"><div class="kpi-lbl">Lixo Removido (Total)</div><div class="kpi-val" style="color:#5EEAD4;">${sumMbCleaned.toFixed(1)} <span style="font-size:14px;">MB</span></div><div class="kpi-sub">Limpeza segura multi-usuario</div></div>
  `;

  const tempSorted = [...rows].sort((a, b) => (b.Pico_Geral_C || -1) - (a.Pico_Geral_C || -1)).slice(0, 12);
  document.getElementById('tempBars').innerHTML = tempSorted.length ? tempSorted.map(r => {
    const t = r.Pico_Geral_C >= 15 ? r.Pico_Geral_C : 0;
    const pct = t > 0 ? Math.min(100, Math.max(8, ((t - 15) / 85) * 100)) : 6;
    const col = tempColor(r.Pico_Geral_C);
    const det = `CPU ${fmtT(r.Pico_CPU_C)} | GPU ${fmtT(r.Pico_GPU_C)} | SSD ${fmtT(r.Pico_SSD_C)}`;
    return `<div class="bar-row">
      <div class="bar-meta"><span><strong>${esc(r.Maquina)}</strong> <span class="muted">(${esc(r.Modo_Teste)} | ${esc(r.Data_Hora)})</span></span><span style="color:${col};font-weight:700;">${r.Pico_Geral_C >= 15 ? r.Pico_Geral_C.toFixed(1)+'&deg;C' : 'N/D'}</span></div>
      <div class="bar-track"><div class="bar-fill" style="width:${pct.toFixed(1)}%;background:${col};"></div></div>
      <div class="muted" style="margin-top:2px;">${det}</div>
    </div>`;
  }).join('') : '<div class="muted">Nenhum registro para exibir.</div>';

  const scoreSlice = [...rows].slice(0, 12);
  document.getElementById('scoreBars').innerHTML = scoreSlice.length ? scoreSlice.map(r => {
    const isRx = r.Score_Geral < 0;
    const col = scoreColor(r.Score_Geral);
    const valTxt = isRx ? 'RAIO-X 5s' : `${r.Score_Geral}/100 <span class="muted">(Corp ${r.Nota_Corporativo})</span>`;
    const barW = isRx ? 100 : Math.min(100, Math.max(4, r.Score_Geral));
    return `<div class="bar-row">
      <div class="bar-meta"><span><strong>${esc(r.Maquina)}</strong> ${winBadge(r.Win7d_Status)}</span><span style="color:${col};font-weight:700;">${valTxt}</span></div>
      <div class="bar-track"><div class="bar-fill" style="width:${barW}%;background:${col};"></div></div>
    </div>`;
  }).join('') : '<div class="muted">Nenhum registro para exibir.</div>';

  document.getElementById('tblBody').innerHTML = rows.length ? rows.map(r => {
    const safeFile = (r.Relatorio_HTML && /^[a-zA-Z0-9_.\-]+\.html$/i.test(r.Relatorio_HTML)) ? encodeURI(r.Relatorio_HTML) : '';
    const linkHtml = safeFile ? `<a class="btn-open" href="${safeFile}">Abrir &nearr;</a>` : '<span class="muted">Legado</span>';
    const metaParts = [r.Service_Tag ? 'Tag:' + r.Service_Tag : '', r.Patrimonio ? 'Pat:' + r.Patrimonio : '', r.Setor ? 'Set:' + r.Setor : '', r.Tecnico ? 'Tec:' + r.Tecnico : ''].filter(Boolean);
    const metaHtml = metaParts.length ? `<br><span style="color:#E8C15A;font-size:11.5px;font-weight:600;">${esc(metaParts.join(' | '))}</span>` : '';
    const notaHtml = r.Score_Geral >= 0 ? `<strong style="color:${scoreColor(r.Score_Geral)};font-size:14.5px;">${r.Score_Geral}</strong><span class="muted">/100</span><br><span class="muted">Corp: ${r.Nota_Corporativo}/100</span>` : `<span class="badge" style="background:rgba(62,107,85,0.34);color:#E9F7D9;">RAIO-X</span><br><span class="muted">Auditoria</span>`;
    const ssdCol = r.SSD_Saude === 'CRITICO' ? '#F87171' : (r.SSD_Saude === 'ATENCAO' ? '#FB923C' : '#34D399');
    const ssdLifeTxt = r.SSD_Vida_Util_Pct >= 0 ? ` (${r.SSD_Vida_Util_Pct}% vida)` : '';
    const batTxt = r.Bateria_Saude_Pct >= 0 ? `Bat: ${r.Bateria_Saude_Pct.toFixed(0)}% (${r.Bateria_Ciclos >= 0 ? r.Bateria_Ciclos + ' cic' : 'N/D'})` : 'Desktop AC';
    const wifiLine = r.WiFi_Resumo ? `<br>Wi-Fi: ${esc(r.WiFi_Resumo)}` : '';
    const jitLine  = (typeof r.Rede_Jitter_ms === 'number' && r.Rede_Jitter_ms >= 0) ? ` · Jit:${r.Rede_Jitter_ms.toFixed(1)}ms` : '';
    const winStats = `Desl:${r.Win7d_Desligamentos} BSOD:${r.Win7d_BSOD} WHEA:${r.Win7d_WHEA || 0} Disco:${r.Win7d_Erros_Disco} TDR:${r.Win7d_Erros_Video} App:${r.Win7d_Crashes_App}`;
    return `<tr>
      <td style="white-space:nowrap;">${esc(r.Data_Hora)}</td>
      <td><strong>${esc(r.Maquina)}</strong> <span class="muted">(${esc(r.Usuario)})</span>${metaHtml}<br><span class="muted">${esc(r.CPU)} | ${r.RAM_GB} GB | ${esc(r.Disco_C_Tipo)}</span></td>
      <td><strong>${esc(r.Tipo_Estacao)}</strong><br><span class="muted">${esc(r.Modo_Teste)}</span></td>
      <td>${notaHtml}</td>
      <td><strong style="color:${tempColor(r.Pico_Geral_C)};font-size:14px;">${fmtT(r.Pico_Geral_C)}</strong><br><span class="muted">CPU:${fmtT(r.Pico_CPU_C)} GPU:${fmtT(r.Pico_GPU_C)} SSD:${fmtT(r.Pico_SSD_C)}</span></td>
      <td><strong style="color:${ssdCol};">${esc(r.SSD_Saude)}${esc(ssdLifeTxt)}</strong><br><span class="muted">${esc(batTxt)} | SMART:${r.SSD_Erros_SMART}</span></td>
      <td><span class="muted">${esc(r.RAM_Canal)}<br>TPM:${esc(r.TPM_Status)} | SB:${esc(r.SecureBoot_Status)}<br>BL:${esc(r.BitLocker_Status)}<br>Rede:${esc(r.Rede_Link)}${jitLine}${wifiLine}</span></td>
      <td>${winBadge(r.Win7d_Status)}<br><span class="muted">${esc(winStats)}</span></td>
      <td>${linkHtml}</td>
    </tr>`;
  }).join('') : '<tr><td colspan="9" style="text-align:center;color:#89AE9A;padding:24px;">Nenhum teste encontrado para o filtro selecionado.</td></tr>';
}

renderAll();
(function initCursorGlow() {
  var glow = document.getElementById('cursorGlow');
  if (!glow) return;
  if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  var tx = -999, ty = -999, cx = -999, cy = -999, rafId = 0, active = false;
  function tick() {
    var dx = tx - cx, dy = ty - cy;
    if (Math.abs(dx) < 0.25 && Math.abs(dy) < 0.25) {
      cx = tx; cy = ty;
      glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
      rafId = 0; return;
    }
    cx += dx * 0.14; cy += dy * 0.14;
    glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
    rafId = window.requestAnimationFrame(tick);
  }
  document.addEventListener('pointermove', function (e) {
    tx = e.clientX; ty = e.clientY;
    if (!active) {
      active = true; cx = tx; cy = ty;
      glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
      glow.classList.add('is-active');
    }
    if (!rafId) rafId = window.requestAnimationFrame(tick);
  }, { passive: true });
  function hideGlow() { active = false; glow.classList.remove('is-active'); }
  document.addEventListener('mouseleave', hideGlow);
  window.addEventListener('blur', hideGlow);
})();
</script>
</body>
</html>
'@

    $html = $template.Replace('__UPDATED_AT__', (Get-Date -Format "dd/MM/yyyy HH:mm:ss")).Replace('__DASHBOARD_JSON__', $jsonPayload)
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($DashboardPath, $html, $utf8Bom)
}

# =============================================================================
# 2. PREPARACAO E OTIMIZACAO DA MAQUINA (LIMPEZA SEGURA + ALTO DESEMPENHO)
# =============================================================================
$CleanupSummary = [PSCustomObject]@{
    TotalFilesRemoved = 0; TotalMBFreed = 0.0; ProfilesCleaned = 0; ProfilesScanned = 0; TotalSkipped = 0; ProfilesDenied = 0
    Categories = @(); UserProfiles = @()
}
$CleanupStatusNote = "Pulada por parametro"
$PowerPlanAntes = "Nao verificado"
$PowerPlanDepois = "Nao verificado"
$PowerActionStatus = "Mantido plano atual"
try {
    $pwrOut = (& powercfg /getactivescheme 2>$null) -join " "
    if ($pwrOut -match "\((.+)\)") { $PowerPlanAntes = $Matches[1].Trim() }
} catch { }

if (-not $SomenteAuditoria) {
    Write-Sec "2/8 - Preparando maquina (Limpeza segura + Modo Alto Desempenho)"
    $CleanupSummary = New-Object KitBench.CleanupSummary
    if (-not $SemOtimizacao -and -not $SemLimpeza) {
        $allUsersCleanup = (-not $SomenteUsuarioAtual)
        $usersRootDir = Split-Path -Parent $env:USERPROFILE
        $scopeTxt = if ($allUsersCleanup) { "todos os perfis acessiveis em $usersRootDir (multi-usuario)" } else { "somente usuario atual ($env:USERNAME)" }
        Write-Info "Executando limpeza segura ($scopeTxt): Temp, CrashDumps, WER, Teams e navegadores..."
        $winTempDir = Join-Path $env:SystemRoot "Temp"
        $CleanupSummary = [KitBench.Runner]::RunSafeCleanup($env:TEMP, $env:LOCALAPPDATA, $winTempDir, $env:ProgramData, $usersRootDir, $env:USERPROFILE, $allUsersCleanup)
        Write-Ok ("Limpeza concluida: {0} arquivos removidos ({1} MB liberados) | {2} perfis limpos | {3} em uso pulados." -f `
            $CleanupSummary.TotalFilesRemoved, $CleanupSummary.TotalMBFreed, $CleanupSummary.ProfilesCleaned, $CleanupSummary.TotalSkipped)
        foreach ($cat in $CleanupSummary.Categories) {
            if ($cat.FilesRemoved -gt 0 -or $cat.SkippedLocked -gt 0) {
                $catMb = [Math]::Round($cat.BytesFreed / 1MB, 1)
                Write-Info ("   - {0}: {1} removidos ({2} MB), {3} pulados" -f $cat.Name, $cat.FilesRemoved, $catMb, $cat.SkippedLocked)
            }
        }
        foreach ($up in $CleanupSummary.UserProfiles) {
            if ($up.AccessGranted) {
                if ($up.FilesRemoved -gt 0 -or $up.IsCurrentUser) {
                    Write-Info ("   - Usuario [{0}] ({1}): {2} removidos ({3} MB), {4} em uso" -f $up.UserName, $up.StatusNote, $up.FilesRemoved, $up.MBFreed, $up.SkippedLocked)
                }
            } else {
                Write-Warn ("   - Usuario [{0}]: {1}" -f $up.UserName, $up.StatusNote)
            }
        }
        if ($CleanupSummary.ProfilesDenied -gt 0 -and -not $IsAdmin) {
            Write-Warn "   $($CleanupSummary.ProfilesDenied) perfil(is) de outros usuarios exigem privilegio de Administrador. Use 'Elevar p/ Admin' no Launcher."
        } elseif (-not $IsAdmin) {
            Write-Info "   (Dica: executar como Administrador libera tambem C:\Windows\Temp e caches de outros perfis.)"
        }
        $CleanupStatusNote = "Executada em $($CleanupSummary.ProfilesCleaned) perfil(is) ($scopeTxt) — Documentos, Downloads, Cookies, Senhas e Lixeira preservados"
    } else {
        Write-Info "Limpeza automatica pulada por parametro (-SemOtimizacao / -SemLimpeza)."
    }

    if (-not $SemOtimizacao -and -not $SemAltoDesempenho) {
        $highPerfGuid = $null
        $schemeActivated = $false
        $overlayApplied = $false
        $guidPattern = "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"

        try {
            $listLines = @(& powercfg /list 2>$null)
            foreach ($ln in $listLines) {
                if ($ln -match "Alto desempenho|High performance|Desempenho M[aá]ximo|Ultimate Performance") {
                    if ($ln -match $guidPattern) {
                        $highPerfGuid = $Matches[0]
                        break
                    }
                }
            }

            if ($highPerfGuid) {
                $null = & powercfg /setactive $highPerfGuid 2>$null
                if ($LASTEXITCODE -eq 0) { $schemeActivated = $true }
            } else {
                $stdHigh = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
                $null = & powercfg /setactive $stdHigh 2>$null
                if ($LASTEXITCODE -eq 0) {
                    $schemeActivated = $true
                } else {
                    $dupOut = (& powercfg /duplicatescheme $stdHigh 2>$null) -join " "
                    if ($dupOut -match $guidPattern) {
                        $dupGuid = $Matches[0]
                        $null = & powercfg /setactive $dupGuid 2>$null
                        if ($LASTEXITCODE -eq 0) { $schemeActivated = $true }
                    }
                }
            }
        } catch { }

        $overlayApplied = [KitBench.Runner]::TrySetBestPerformanceOverlay()
        try {
            $null = & powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR PROCTHROTTLEMAX 100 2>$null
            $null = & powercfg /setactive SCHEME_CURRENT 2>$null
        } catch { }

        try {
            $pwrAfterOut = (& powercfg /getactivescheme 2>$null) -join " "
            if ($pwrAfterOut -match "\((.+)\)") { $PowerPlanDepois = $Matches[1].Trim() }
        } catch { $PowerPlanDepois = $PowerPlanAntes }

        if ($schemeActivated) {
            if ($PowerPlanAntes -eq $PowerPlanDepois) {
                $PowerActionStatus = "Ja estava em '$PowerPlanDepois' (confirmado)"
            } else {
                $PowerActionStatus = "Alterado para '$PowerPlanDepois'"
            }
            if ($overlayApplied) { $PowerActionStatus += " + Overlay 'Melhor Desempenho'" }
            Write-Ok "Plano de Energia : $PowerPlanAntes -> $PowerPlanDepois ($PowerActionStatus)"
        } elseif ($overlayApplied) {
            $PowerActionStatus = "Overlay 'Melhor Desempenho' (Windows 11) + CPU 100% AC aplicados"
            Write-Ok "Plano de Energia : $PowerPlanDepois ($PowerActionStatus)"
        } else {
            $PowerActionStatus = "Nao foi possivel trocar o plano automaticamente (mantido '$PowerPlanDepois')"
            Write-Warn $PowerActionStatus
        }
    } else {
        $PowerPlanDepois = $PowerPlanAntes
        Write-Info "Troca automatica de energia pulada (-SemOtimizacao / -SemAltoDesempenho). Plano: $PowerPlanDepois"
    }
} else {
    $CleanupStatusNote = "Modo Raio-X (nao altera arquivos nem plano de energia)"
    $PowerPlanDepois = $PowerPlanAntes
}

$TempBench = Join-Path $env:TEMP ("KitTesteMaquinas_Bench_" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $TempBench -Force | Out-Null
$stressEngine = $null
$ThermalState = $null

try {
    # =========================================================================
    # 3. INVENTARIO + AUDITORIA WINDOWS 7D + SSD/BATERIA + CONFORMIDADE TI
    # =========================================================================
    Write-Sec $(if ($SomenteAuditoria) { "2/3 - Coletando hardware, SSD/Bateria, Windows 7d e Conformidade TI" } else { "3/8 - Coletando inventario completo, saude Windows 7d e conformidade TI" })

    $Hostname = $env:COMPUTERNAME
    $Usuario  = $env:USERNAME
    $DataHora = Get-Date
    $DataStr  = $DataHora.ToString("dd/MM/yyyy HH:mm:ss")

    $OsCaption = [System.Environment]::OSVersion.VersionString
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        if ($os.Caption) { $OsCaption = ($os.Caption.Trim() + " (Build " + $os.BuildNumber + ")") }
    } catch { }

    $PowerPlan = $PowerPlanDepois
    $IsPowerSaver = ($PowerPlan -match "Economia|Power saver")

    $CpuName = "Desconhecido"
    $CpuCores = 0
    $CpuThreads = [int]$env:NUMBER_OF_PROCESSORS
    $CpuMaxMhz = 0
    try {
        $cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        if ($cpus.Count -gt 0) {
            $CpuName = ($cpus[0].Name -replace '\s+', ' ').Trim()
            $CpuCores = ($cpus | Measure-Object -Property NumberOfCores -Sum).Sum
            $CpuThreads = ($cpus | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
            $CpuMaxMhz = ($cpus | Measure-Object -Property MaxClockSpeed -Maximum).Maximum
        }
    } catch {
        try {
            $regCpu = Get-ItemProperty "HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0" -ErrorAction SilentlyContinue
            if ($regCpu.ProcessorNameString) { $CpuName = ($regCpu.ProcessorNameString -replace '\s+', ' ').Trim() }
            if ($regCpu.'~MHz') { $CpuMaxMhz = [int]$regCpu.'~MHz' }
        } catch { }
    }
    if ($CpuCores -le 0) { $CpuCores = [Math]::Max(1, [int]($CpuThreads / 2)) }

    $RamTotalBytes = 0L
    $RamAvailBytes = 0L
    if (-not $SomenteAuditoria) {
        $memStats = [KitBench.Runner]::GetMemoryBytes()
        $RamTotalBytes = $memStats[0]
        $RamAvailBytes = $memStats[1]
    }
    if ($RamTotalBytes -le 0) {
        try {
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            $RamTotalBytes = [long]$cs.TotalPhysicalMemory
        } catch { }
        try {
            if ($os -and $os.FreePhysicalMemory) { $RamAvailBytes = [long]$os.FreePhysicalMemory * 1024L }
        } catch { }
    }
    $RamTotalGB = [Math]::Round($RamTotalBytes / 1GB, 1)
    $RamAvailGB = [Math]::Round($RamAvailBytes / 1GB, 1)

    $RamDetails = "Detalhes de slots indisponiveis"
    try {
        $sticks = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        if ($sticks.Count -gt 0) {
            $typeMap = @{ 20 = "DDR"; 21 = "DDR2"; 24 = "DDR3"; 26 = "DDR4"; 34 = "DDR5" }
            $parts = @()
            foreach ($st in $sticks) {
                $gb = [Math]::Round($st.Capacity / 1GB, 0)
                $spd = if ($st.ConfiguredClockSpeed) { $st.ConfiguredClockSpeed } else { $st.Speed }
                $code = if ($st.SMBIOSMemoryType -and $st.SMBIOSMemoryType -ne 0) { [int]$st.SMBIOSMemoryType } else { [int]$st.MemoryType }
                $tp = if ($typeMap.ContainsKey($code)) { $typeMap[$code] } else { "RAM" }
                $parts += ("{0}GB {1} ({2} MHz)" -f $gb, $tp, $spd)
            }
            $RamDetails = "$($sticks.Count) modulo(s): " + ($parts -join " + ")
        }
    } catch { }

    $DiskList = @()
    try {
        $phys = @(Get-PhysicalDisk -ErrorAction Stop)
        foreach ($pd in $phys) {
            $szGb = [Math]::Round($pd.Size / 1GB, 0)
            $media = [string]$pd.MediaType
            $bus   = [string]$pd.BusType
            $tipoFmt = if ($bus -eq "NVMe") { "NVMe SSD" } elseif ($media -eq "SSD") { "SSD ($bus)" } elseif ($media -eq "HDD") { "HDD ($bus)" } else { "$media ($bus)" }
            $DiskList += "$($pd.FriendlyName) - $szGb GB [$tipoFmt]"
        }
    } catch {
        try {
            $wmiDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
            foreach ($wd in $wmiDisks) {
                $szGb = [Math]::Round($wd.Size / 1GB, 0)
                $DiskList += "$($wd.Model) - $szGb GB [$($wd.InterfaceType)]"
            }
        } catch { }
    }
    if ($DiskList.Count -eq 0) { $DiskList = @("Informacao fisica do disco restrita pelo ambiente") }

    $CDriveFreeGB = 0
    $CDriveTotalGB = 0
    try {
        $cInfo = New-Object System.IO.DriveInfo("C")
        $CDriveFreeGB  = [Math]::Round($cInfo.AvailableFreeSpace / 1GB, 1)
        $CDriveTotalGB = [Math]::Round($cInfo.TotalSize / 1GB, 0)
    } catch { }

    # GPU + VRAM 64-bit
    $GpuList = @()
    $BestVramGB = 0.0
    $HasDedicatedGpu = $false
    $PrimaryGpuName = "Nao identificada"

    $regVramMap = @{}
    try {
        $regKeys = Get-ChildItem "HKLM:\SYSTEM\ControlSet001\Control\Class\{4d36e968-e325-11ce-bfc1-08002b2e1031}\0*" -ErrorAction SilentlyContinue
        foreach ($rk in $regKeys) {
            $props = Get-ItemProperty $rk.PSPath -ErrorAction SilentlyContinue
            if ($props.'DriverDesc' -and $props.'HardwareInformation.qwMemorySize') {
                $desc = ([string]$props.'DriverDesc').Trim()
                $qw = $props.'HardwareInformation.qwMemorySize'
                if ($qw -is [byte[]]) {
                    if ($qw.Length -ge 8) { $vBytes = [BitConverter]::ToUInt64($qw, 0) }
                    elseif ($qw.Length -ge 4) { $vBytes = [BitConverter]::ToUInt32($qw, 0) }
                    else { $vBytes = 0 }
                } else { $vBytes = [uint64]$qw }
                $regVramMap[$desc] = [Math]::Round($vBytes / 1GB, 1)
            }
        }
    } catch { }

    try {
        $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction Stop)
        foreach ($g in $gpus) {
            $gName = ([string]$g.Name).Trim()
            if ([string]::IsNullOrEmpty($gName)) { continue }
            $vramGb = 0.0
            if ($regVramMap.ContainsKey($gName)) { $vramGb = $regVramMap[$gName] }
            elseif ($g.AdapterRAM -and $g.AdapterRAM -gt 0) { $vramGb = [Math]::Round([uint64]$g.AdapterRAM / 1GB, 1) }

            $isDed = ($gName -match "NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|FirePro|Arc\(TM\)|Intel Arc")
            if ($isDed) {
                $HasDedicatedGpu = $true
                if ($vramGb -gt $BestVramGB -or $PrimaryGpuName -eq "Nao identificada") {
                    $BestVramGB = $vramGb
                    $PrimaryGpuName = $gName
                }
            } elseif (-not $HasDedicatedGpu -and $PrimaryGpuName -eq "Nao identificada") {
                $PrimaryGpuName = $gName
                $BestVramGB = $vramGb
            }
            $tag = if ($isDed) { "Dedicada" } else { "Integrada" }
            $GpuList += "$gName (~$vramGb GB VRAM, $tag)"
        }
    } catch { }
    if ($GpuList.Count -eq 0 -and $regVramMap.Count -gt 0) {
        foreach ($kv in $regVramMap.GetEnumerator()) {
            $gName = [string]$kv.Key
            $vramGb = [double]$kv.Value
            $isDed = ($gName -match "NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|FirePro|Arc\(TM\)|Intel Arc")
            if ($isDed) {
                $HasDedicatedGpu = $true
                if ($vramGb -gt $BestVramGB -or $PrimaryGpuName -eq "Nao identificada") {
                    $BestVramGB = $vramGb
                    $PrimaryGpuName = $gName
                }
            } elseif (-not $HasDedicatedGpu -and $PrimaryGpuName -eq "Nao identificada") {
                $PrimaryGpuName = $gName
                $BestVramGB = $vramGb
            }
            $tag = if ($isDed) { "Dedicada" } else { "Integrada" }
            $GpuList += "$gName (~$vramGb GB VRAM, $tag)"
        }
    }
    $glProbe = [PSCustomObject]@{ Success = $false; Renderer = ""; GlVersion = ""; Notes = "Modo Raio-X" }
    if (-not $SomenteAuditoria) {
        $glProbe = [KitBench.FurGlRunner]::ProbeOpenGlInfo()
    }
    if ($glProbe.Success -and -not [string]::IsNullOrEmpty($glProbe.Renderer)) {
        if ($PrimaryGpuName -eq "Nao identificada") {
            $PrimaryGpuName = $glProbe.Renderer
            $HasDedicatedGpu = ($PrimaryGpuName -match "NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|FirePro|Arc\(TM\)|Intel Arc")
            $GpuList = @("$($glProbe.Renderer) (OpenGL $($glProbe.GlVersion))")
        } else {
            $GpuList += "OpenGL: $($glProbe.Renderer) ($($glProbe.GlVersion))"
        }
    }
    if ($GpuList.Count -eq 0) { $GpuList = @("GPU nao detectada via WMI/Registro/OpenGL") }

    Write-Info "Maquina  : $Hostname ($Usuario) | $OsCaption"
    Write-Info "Estacao  : $TipoEstacao ($ChassiDetectado) | $StatusBateria"
    if ($SomenteAuditoria) {
        Write-Info "Modo     : Raio-X (~5s — Somente Auditoria)"
    } else {
        Write-Info "Modo     : $Modo (Alvo ~$DuracaoMinutos min)"
    }
    Write-Info "Energia  : $PowerPlan"
    if ($IsPowerSaver) { Write-Warn "Plano 'Economia de energia' ativo! Isso reduz severamente o desempenho real da maquina." }
    Write-Info "CPU      : $CpuName ($CpuCores cores / $CpuThreads threads, max $CpuMaxMhz MHz)"
    Write-Info "RAM      : $RamTotalGB GB total ($RamAvailGB GB livre agora) | $RamDetails"
    Write-Info ("Disco(s) : " + ($DiskList -join " ; "))
    Write-Info "Drive C: : $CDriveFreeGB GB livres de $CDriveTotalGB GB"
    Write-Info ("GPU(s)   : " + ($GpuList -join " ; ") + " | WPF DirectX Tier: $RenderTier")

    Write-Info "Auditando logs do Windows (ultimos 7 dias: desligamentos inesperados, BSOD, termico, disco, GPU e apps)..."
    $WinHealth = Get-WindowsWeeklyHealthReport -LookbackDays 7
    if ($WinHealth.Status -eq "CRITICO") {
        Write-Err "Win 7d   : [$($WinHealth.Status)] $($WinHealth.Summary)"
    } elseif ($WinHealth.Status -eq "ATENCAO") {
        Write-Warn "Win 7d   : [$($WinHealth.Status)] $($WinHealth.Summary)"
    } else {
        Write-Ok "Win 7d   : [$($WinHealth.Status)] $($WinHealth.Summary)"
    }

    $ThermalState = Initialize-ThermalMonitor -KitRoot $KitRoot -IsAdmin $IsAdmin
    $baseTempSnap = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "Inicio / Repouso" -IncludeStorageWmi
    if ($baseTempSnap.MaxC -ge 15.0) {
        Write-Ok ("Sensores : {0} | Repouso: Max {1} C (CPU: {2} | GPU: {3} | SSD: {4})" -f `
            ((@($ThermalState.SourcesUsed) | Sort-Object) -join ", "),
            $baseTempSnap.MaxC,
            $(if ($baseTempSnap.CpuC -ge 15) { "$($baseTempSnap.CpuC)C" } else { "N/D" }),
            $(if ($baseTempSnap.GpuC -ge 15) { "$($baseTempSnap.GpuC)C" } else { "N/D" }),
            $(if ($baseTempSnap.SsdC -ge 15) { "$($baseTempSnap.SsdC)C" } else { "N/D" }))
    } else {
        Write-Info "Sensores : $($ThermalState.LhmNotes)"
    }

    Write-Info "Verificando saude SMART de SSD/Discos, bateria (notebooks), inventario profundo, rede/Wi-Fi e conformidade..."
    $StorageBat = Get-StorageAndBatteryHealth -ThermalState $ThermalState -TemBateria $TemBateria
    $Compliance = Get-CorporateComplianceAudit -IsAdmin $IsAdmin
    $DeepInv    = Get-DeepInventoryAndNetwork -GatewayIpGuess $Compliance.GatewayIp

    $ssdLifeStr = if ($StorageBat.DiskRemainingLifePct -ge 0) { "$($StorageBat.DiskRemainingLifePct)% vida util" } else { "vida util N/D (sem Admin/SMART)" }
    Write-Ok ("SSD/Disco: Status {0} ({1}) | Erros SMART: {2}" -f $StorageBat.DiskHealthStatus, $ssdLifeStr, $StorageBat.DiskSmartErrors)
    if ($StorageBat.HasBattery) {
        $batStr = if ($StorageBat.BatteryHealthPct -ge 0) { "$($StorageBat.BatteryHealthPct)% ($($StorageBat.BatteryCycles) ciclos)" } else { "N/D" }
        Write-Ok ("Bateria  : {0} | Saude: {1}" -f $StorageBat.BatteryStatus, $batStr)
    }
    $gwStr = if ($Compliance.GatewayLatencyMs -ge 0) { " | Ping GW: $($Compliance.GatewayLatencyMs)ms ($($Compliance.GatewayLossPct)% perda)" } else { "" }
    Write-Ok ("Rede/RAM : $($Compliance.NetLinkSummary)$gwStr | RAM: $($Compliance.RamChannelStatus)")
    Write-Ok ("Seguranca: TPM=$($Compliance.TpmStatus) | SecureBoot=$($Compliance.SecureBootStatus) | BitLocker=$($Compliance.BitLockerStatus) | AV=$($Compliance.AvSummary)")
    Write-Ok ("Midia/App: Cameras=$($Compliance.CamerasCount) | Audio=$($Compliance.AudioCount) | Startup=$($Compliance.StartupCount) item(ns) | PawnIO=$($Compliance.PawnIoInstalled)")
    Write-Ok ("Inv/GLPI : Tag=$($DeepInv.ServiceTag) | BIOS=$($DeepInv.BiosVersion) ($($DeepInv.BiosDate)) | Slots RAM=$($DeepInv.RamOccupiedSlots)/$($DeepInv.RamTotalSlots) ($($DeepInv.RamFreeSlots) livres) | Monitores=$($DeepInv.Monitors.Count) | PnP Erros=$($DeepInv.PnpErrors.Count)")
    Write-Ok ("Qualidade: MAC=$($DeepInv.MacPrincipal) | WiFi=$($DeepInv.WifiResumo) | Ping Ext=$($DeepInv.ExtPingAvgMs)ms Jitter=$($DeepInv.ExtJitterMs)ms Perda=$($DeepInv.ExtLossPct)%")

    function Invoke-RealBrowserTabsTest {
        param(
            [string]$WorkDir,
            [int]$TabCount,
            [int]$DurationSec,
            [double]$SystemRamGB
        )
        $resObj = [PSCustomObject]@{
            Executed       = $false
            BrowserName    = "Nao executado"
            TabCount       = $TabCount
            AllocatedMbTab = 0
            BrowserRamMB   = 0.0
            ProcessCount   = 0
            PeakSysRamPct  = 0.0
            AvgJitterMs    = 0.0
            LaunchSeconds  = 0.0
            Summary        = "Teste multi-abas real nao executado"
        }

        $browserExe = $null
        $browserName = ""
        $candidates = @(
            @{ Name = "Microsoft Edge"; Path = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe" },
            @{ Name = "Microsoft Edge"; Path = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" },
            @{ Name = "Google Chrome";  Path = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" },
            @{ Name = "Google Chrome";  Path = "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe" }
        )
        foreach ($cand in $candidates) {
            if (-not [string]::IsNullOrEmpty($cand.Path) -and (Test-Path $cand.Path)) {
                $browserExe = $cand.Path
                $browserName = $cand.Name
                break
            }
        }
        if (-not $browserExe) {
            $resObj.Summary = "Edge/Chrome nao encontrado nesta maquina (coberto pelo simulador interno .NET)"
            return $resObj
        }

        $token = "fury_prof_" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8)
        $profDir = Join-Path $WorkDir $token
        $appHtml = Join-Path $WorkDir "corp_tab_sim.html"
        $perTabMb = if ($SystemRamGB -ge 15.0) { 16 } elseif ($SystemRamGB -ge 9.5) { 10 } else { 5 }

        $tabPage = @"
<!DOCTYPE html>
<html lang="pt-BR">
<head><meta charset="UTF-8"><title>FURYBENCH Tab</title>
<style>body{background:#090D14;color:#E2E8F0;font-family:Segoe UI,Arial,sans-serif;margin:16px}canvas{background:#111827;border:1px solid #1F2937;border-radius:8px;width:100%;max-width:720px;height:140px}</style>
</head>
<body>
<h3 id="ttl">FURYBENCH App Corporativo</h3>
<canvas id="cv" width="720" height="140"></canvas>
<table id="tbl" style="width:100%;font-size:12px;margin-top:10px;border-collapse:collapse;"></table>
<script>
const p = new URLSearchParams(location.search);
const tid = p.get('tab') || '1';
document.title = 'FURYBENCH Aba #' + tid;
document.getElementById('ttl').textContent = 'Modulo ERP / BI - Aba Corporativa #' + tid;
const heapBuf = new Uint8Array($perTabMb * 1024 * 1024);
for (let i = 0; i < heapBuf.length; i += 4096) heapBuf[i] = (i + tid.length) & 255;
const tbl = document.getElementById('tbl');
let rows = '';
for (let r = 0; r < 450; r++) rows += '<tr><td>REG-' + tid + '-' + r + '</td><td>Ativo</td><td>' + ((r * 17.3) % 999).toFixed(2) + '</td></tr>';
tbl.innerHTML = rows;
const ctx = document.getElementById('cv').getContext('2d');
let tick = 0;
setInterval(function () {
  tick++;
  ctx.fillStyle = '#111827';
  ctx.fillRect(0, 0, 720, 140);
  ctx.strokeStyle = '#38BDF8';
  ctx.beginPath();
  for (let x = 0; x < 720; x += 12) {
    const y = 70 + Math.sin((x + tick * 8) * 0.04) * 42;
    if (x === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  }
  ctx.stroke();
  heapBuf[(tick * 4099) % heapBuf.length] = tick & 255;
}, 140);
</script>
</body></html>
"@
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($appHtml, $tabPage, $utf8NoBom)
        New-Item -ItemType Directory -Path $profDir -Force | Out-Null

        $baseUri = ([System.Uri]$appHtml).AbsoluteUri
        $argList = @(
            "--new-window",
            "--user-data-dir=`"$profDir`"",
            "--no-first-run",
            "--no-default-browser-check",
            "--disable-session-crashed-bubble",
            "--disable-extensions",
            "--disable-background-timer-throttling",
            "--disable-renderer-backgrounding"
        )
        for ($t = 1; $t -le $TabCount; $t++) {
            $argList += ($baseUri + "?tab=$t")
        }

        $proc = $null
        try {
            $swLaunch = [System.Diagnostics.Stopwatch]::StartNew()
            $proc = Start-Process -FilePath $browserExe -ArgumentList $argList -PassThru
            $swMon = [System.Diagnostics.Stopwatch]::StartNew()
            $jitList = New-Object System.Collections.Generic.List[double]
            $maxMemMb = 0.0
            $maxProcCnt = 0
            $maxSysRam = 0.0

            while ($swMon.Elapsed.TotalSeconds -lt $DurationSec) {
                $swTick = [System.Diagnostics.Stopwatch]::StartNew()
                Start-Sleep -Milliseconds 700
                $swTick.Stop()
                $j = [Math]::Max(0.0, ($swTick.Elapsed.TotalMilliseconds - 700.0))
                $jitList.Add($j)

                $isoProcs = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*$token*" })
                if ($isoProcs.Count -gt 0) {
                    if ($swLaunch.IsRunning -and $isoProcs.Count -ge 3) { $swLaunch.Stop() }
                    $sumWs = 0L
                    foreach ($ip in $isoProcs) { $sumWs += [long]$ip.WorkingSetSize }
                    $mb = [Math]::Round($sumWs / 1MB, 1)
                    if ($mb -gt $maxMemMb) { $maxMemMb = $mb }
                    if ($isoProcs.Count -gt $maxProcCnt) { $maxProcCnt = $isoProcs.Count }
                }
                $mNow = [KitBench.Runner]::GetMemoryBytes()
                if ($mNow[0] -gt 0) {
                    $sp = [Math]::Round((($mNow[0] - $mNow[1]) * 100.0) / $mNow[0], 1)
                    if ($sp -gt $maxSysRam) { $maxSysRam = $sp }
                }
            }
            if ($swLaunch.IsRunning) { $swLaunch.Stop() }

            $avgJ = if ($jitList.Count -gt 0) { [Math]::Round(($jitList | Measure-Object -Average).Average, 1) } else { 0.0 }
            $resObj.Executed = $true
            $resObj.BrowserName = $browserName
            $resObj.AllocatedMbTab = $perTabMb
            $resObj.BrowserRamMB = $maxMemMb
            $resObj.ProcessCount = $maxProcCnt
            $resObj.PeakSysRamPct = $maxSysRam
            $resObj.AvgJitterMs = $avgJ
            $resObj.LaunchSeconds = [Math]::Round($swLaunch.Elapsed.TotalSeconds, 2)
            $resObj.Summary = "$browserName ($TabCount abas isoladas): ${maxMemMb} MB RAM em $maxProcCnt processos (jitter medio ${avgJ}ms)"
        } catch {
            $resObj.Summary = "Falha controlada ao testar abas reais: $($_.Exception.Message)"
        } finally {
            $isoKill = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*$token*" })
            foreach ($ik in $isoKill) {
                try {
                    $pObj = Get-Process -Id $ik.ProcessId -ErrorAction SilentlyContinue
                    if ($pObj) { $null = $pObj.CloseMainWindow() }
                } catch { }
            }
            Start-Sleep -Milliseconds 700
            $isoRem = @(Get-CimInstance -ClassName Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like "*$token*" })
            foreach ($ir in $isoRem) {
                try { Stop-Process -Id $ir.ProcessId -Force -ErrorAction SilentlyContinue } catch { }
            }
            if ($proc -and -not $proc.HasExited) {
                try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
            }
            Start-Sleep -Milliseconds 350
            try { if (Test-Path $profDir) { Remove-Item $profDir -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
            try { if (Test-Path $appHtml) { Remove-Item $appHtml -Force -ErrorAction SilentlyContinue } } catch { }
        }
        return $resObj
    }

if (-not $SomenteAuditoria) {
    # =========================================================================
    # 4. BATERIA DE SUBSISTEMAS + CORPORATIVO MULTI-ABAS + GPU + FURMARK 2
    # =========================================================================
    Write-Sec "4/8 - Bateria de Subsistemas ($Modo / $TipoEstacao) + GPU + FurMark 2"

    $isPesado = ($Modo -eq "Pesado")
    $singleIter = if ($Quick) { 8 } elseif ($isPesado) { 42 } else { 24 }
    $multiUnits = if ($Quick) { [Math]::Max(32, $CpuThreads * 8) } elseif ($isPesado) { [Math]::Max(160, $CpuThreads * 34) } else { [Math]::Max(96, $CpuThreads * 20) }

    Write-Info "Testando CPU Single-Core (Crivo + FP64 + SHA-256 + Matriz 96x96 | x$singleIter)..."
    $cpuSingle = [KitBench.Runner]::RunCpuSingle($singleIter)
    Write-Ok "CPU Single-Core : $($cpuSingle.ElapsedSeconds.ToString('0.00')) s | Score: $($cpuSingle.Score)"

    Write-Info "Testando CPU Multi-Core (2 passadas paralelas + Matriz 112x112 | $multiUnits unidades)..."
    $cpuMulti = [KitBench.Runner]::RunCpuMulti($multiUnits)
    $scaleRatio = if ($cpuSingle.Score -gt 0) { [Math]::Round($cpuMulti.Score / $cpuSingle.Score, 2) } else { 1.0 }
    Write-Ok "CPU Multi-Core  : Pass1 $($cpuMulti.Pass1Seconds)s | Pass2 $($cpuMulti.Pass2Seconds)s | Score: $($cpuMulti.Score) (Escala: ${scaleRatio}x)"

    $rtW = if ($Quick) { 480 } elseif ($isPesado) { 1280 } else { 960 }
    $rtH = if ($Quick) { 270 } elseif ($isPesado) { 720 } else { 540 }
    $rtP = if ($Quick) { 4 } elseif ($isPesado) { 16 } else { 10 }
    Write-Info "Renderizando cena Raytracing 3D em CPU (${rtW}x${rtH} x${rtP}, AA 2x2, 6 esferas reflexivas)..."
    $rayRes = [KitBench.Runner]::RunRaytraceBench($rtW, $rtH, $rtP)
    Write-Ok "Raytracing 3D   : $($rayRes.ElapsedSeconds) s | $($rayRes.MegaRaysPerSec) MRays/s | Score: $($rayRes.Score)"

    $imW = if ($Quick) { 1920 } else { 3840 }
    $imH = if ($Quick) { 1080 } else { 2160 }
    $imP = if ($Quick) { 3 } elseif ($isPesado) { 14 } else { 6 }
    Write-Info "Aplicando Gaussian Blur 5x5 + Sobel em imagem ${imW}x${imH} (x${imP} passes)..."
    $imgRes = [KitBench.Runner]::RunImageFilterBench($imW, $imH, $imP)
    Write-Ok "Filtro Imagem 4K: $($imgRes.ElapsedSeconds) s | $($imgRes.MegaPixelsPerSec) MP/s | Score: $($imgRes.Score)"

    $cryMb = if ($Quick) { 64 } elseif ($isPesado) { 512 } else { 256 }
    Write-Info "Testando Criptografia AES-256 + SHA-256 + GZip paralelo ($cryMb MB)..."
    $cryRes = [KitBench.Runner]::RunCryptoCompressBench($cryMb)
    Write-Ok "Cripto & GZip   : AES-256 $($cryRes.AesMBs) MB/s | SHA-256 $($cryRes.Sha256MBs) MB/s | GZip $($cryRes.GzipMBs) MB/s"

    $erpN = if ($Quick) { 600000 } elseif ($isPesado) { 4500000 } else { 2500000 }
    Write-Info "Testando Ordenacao + Regex + Agregacao ERP ($erpN registros)..."
    $erpRes = [KitBench.Runner]::RunErpSortRegexBench($erpN)
    Write-Ok "ERP Sort/Regex  : $($erpRes.ElapsedSeconds) s | Score: $($erpRes.Score)"
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "CPU & Processamento"

    # Simulacao Corporativa Multitarefa + Multi-Abas Reais (foco no Modo Corporativo)
    $corpSimTabs = if ($TipoEstacao -eq "Desktop") { 32 } else { 24 }
    $corpSimSec  = if ($Quick) { 6 } elseif (-not $isPesado) { 16 } else { 8 }
    Write-Info "Simulando ambiente corporativo ($corpSimTabs abas SaaS + Excel + Reuniao 1080p + Docs I/O por ${corpSimSec}s)..."
    $corpMtRes = [KitBench.Runner]::RunCorporateMultitaskBench($TempBench, $corpSimSec, $corpSimTabs)
    Write-Ok "Multitarefa Corp: Fluidez $($corpMtRes.FluidityScore)/100 | $($corpMtRes.OpsPerSec) ops/s | Jitter P95 $($corpMtRes.P95JitterMs)ms | RAM Pico $($corpMtRes.PeakRamPct)%"

    $realTabsRes = [PSCustomObject]@{ Executed = $false; BrowserName = "Pulada por modo"; TabCount = 0; AllocatedMbTab = 0; BrowserRamMB = 0.0; ProcessCount = 0; PeakSysRamPct = 0.0; AvgJitterMs = 0.0; LaunchSeconds = 0.0; Summary = "Nao executado neste modo" }
    if ($Modo -eq "Corporativo" -and -not $NoGui -and -not $SemNavegadorAbas) {
        $realTabCnt = if ($Quick) { 6 } elseif ($TipoEstacao -eq "Desktop") { 25 } else { 18 }
        $realTabSec = if ($Quick) { 6 } else { 16 }
        Write-Info "Abrindo perfil isolado de navegador com $realTabCnt abas corporativas pesadas por ${realTabSec}s (nao afeta suas abas)..."
        $realTabsRes = Invoke-RealBrowserTabsTest -WorkDir $TempBench -TabCount $realTabCnt -DurationSec $realTabSec -SystemRamGB $RamTotalGB
        if ($realTabsRes.Executed) {
            Write-Ok "Multi-Abas Real : $($realTabsRes.Summary)"
        } else {
            Write-Warn "Multi-Abas Real : $($realTabsRes.Summary)"
        }
    } else {
        $realTabsRes.Summary = if ($NoGui -or $SemNavegadorAbas) { "Desativado por parametro (-NoGui / -SemNavegadorAbas)" } else { "Modo Pesado prioriza estresse bruto + FurMark 2" }
        Write-Info "Multi-Abas Real : $($realTabsRes.Summary)"
    }
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "Multi-Abas Corporativo"

    $gpu3dRes = $null
    if ($Gpu3dAvailable) {
        $gpuSec = if ($Quick) { 5 } elseif ($isPesado) { 18 } else { 10 }
        Write-Info "Executando estresse GPU 3D DirectX adaptativo (${gpuSec}s — janela fecha sozinha)..."
        $gpu3dRes = [KitBench.Gpu3dRunner]::RunViewportBench($gpuSec)
        if ($gpu3dRes.Success) {
            Write-Ok "GPU 3D DirectX  : Max fluido $($gpu3dRes.MaxFluidTriangles) tris | Pico $($gpu3dRes.PeakTriangles) tris @ $($gpu3dRes.AvgFpsAtPeak) FPS"
        } else {
            Write-Warn "GPU 3D DirectX  : $($gpu3dRes.Notes)"
        }
    } else {
        $gpu3dRes = [PSCustomObject]@{ Success = $false; RenderTier = $RenderTier; MaxFluidTriangles = 0; PeakTriangles = 0; AvgFpsAtPeak = 0; MinFrameTimeMs = 0; Notes = "Nao executado (-NoGui ou WPF indisponivel)" }
    }

    # FurBench OpenGL (Estilo FurMark Embutido)
    $furRes = New-Object KitBench.FurGlResult
    if (-not $NoGui -and $glProbe.Success -and $glProbe.HasShaders) {
        $furW = if ($Quick) { 960 } elseif ($isPesado -and $TipoEstacao -eq "Desktop") { 1920 } elseif ($isPesado) { 1600 } else { 1280 }
        $furH = if ($Quick) { 540 } elseif ($isPesado -and $TipoEstacao -eq "Desktop") { 1080 } elseif ($isPesado) { 900 } else { 720 }
        $furSec = if ($Quick) { 6 } elseif ($isPesado) { 42 } else { 18 }
        Write-Info "Executando FurBench OpenGL (${furW}x${furH} por ${furSec}s — janela fecha sozinha)..."
        $furRes = [KitBench.FurGlRunner]::RunFurBenchmark($furW, $furH, $furSec)
        if ($furRes.Success) {
            Write-Ok ("FurBench OpenGL : {0} | Score: {1} pts | Media: {2} FPS (Min: {3}, 1% Low: {4}) | Max Nv: {5}/10 | Reducoes: {6}" -f `
                $furRes.Renderer, $furRes.FurScore, $furRes.AvgFps, $furRes.MinFps, $furRes.P1LowFps, $furRes.MaxLevel, $furRes.Reductions)
        } else {
            Write-Warn "FurBench OpenGL : $($furRes.Notes)"
        }
    } else {
        $furRes.Notes = if ($NoGui) { "Nao executado (-NoGui)" } else { "OpenGL Shaders indisponivel ($($glProbe.Notes))" }
        Write-Info "FurBench OpenGL : $($furRes.Notes)"
    }
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "FurBench OpenGL"

    # FurMark 2 Portatil Oficial em ferramentas\FurMark\
    $officialFurRes = [PSCustomObject]@{
        Available    = $false
        Executed     = $false
        ExePath      = ""
        Resolution   = "-"
        DurationSec  = 0
        Score        = 0
        AvgFps       = 0
        MinFps       = 0
        MaxFps       = 0
        MaxTempC     = -1
        MaxCoreClock = ""
        MaxUsagePct  = ""
        Renderer     = ""
        Summary      = "Nao instalado em ferramentas\FurMark\ (execute BAIXAR_FURMARK_PORTATIL.bat; coberto pelo FurBench embutido)"
    }
    $furExeCandidates = @(
        (Join-Path $KitRoot "ferramentas\FurMark\furmark.exe"),
        (Join-Path $KitRoot "ferramentas\FurMark\FurMark.exe")
    )
    $foundFurExe = $furExeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($foundFurExe) {
        $officialFurRes.Available = $true
        $officialFurRes.ExePath = $foundFurExe
        if (-not $NoGui -and -not $SemFurMarkOficial) {
            $fmDir = Split-Path -Parent $foundFurExe
            $scoresCsv = Join-Path $fmDir "_scores.csv"
            $fmLog = Join-Path $fmDir "_furmark_log.txt"
            $beforeScoreCount = if (Test-Path $scoresCsv) { @(Get-Content $scoresCsv -ErrorAction SilentlyContinue).Count } else { 0 }

            $fmW = if ($Quick) { 1280 } elseif ($isPesado) { 1920 } else { 1280 }
            $fmH = if ($Quick) { 720 } elseif ($isPesado) { 1080 } else { 720 }
            $fmSec = if ($Quick) { 7 } elseif ($isPesado) { 60 } else { 25 }
            $officialFurRes.Resolution = "${fmW}x${fmH}"
            $officialFurRes.DurationSec = $fmSec

            try {
                Write-Info "FurMark 2 Oficial detectado! Executando benchmark OpenGL ${fmW}x${fmH} por ${fmSec}s..."
                $fmArgs = @("--demo", "furmark-gl", "--benchmark", "--width", "$fmW", "--height", "$fmH", "--max-time", "$fmSec", "--no-score-box", "--hpgfx", "1")
                $pFur = Start-Process -FilePath $foundFurExe -WorkingDirectory $fmDir -ArgumentList $fmArgs -NoNewWindow -PassThru
                $waitMs = ($fmSec + 35) * 1000
                if ($pFur.WaitForExit($waitMs)) {
                    $parsedRow = $false
                    if (Test-Path $scoresCsv) {
                        $afterLines = @(Get-Content $scoresCsv -ErrorAction SilentlyContinue)
                        if ($afterLines.Count -gt $beforeScoreCount) {
                            $lastRow = $afterLines[$afterLines.Count - 1]
                            $cols = $lastRow.Split(',')
                            if ($cols.Count -ge 16) {
                                $parsedRow = $true
                                $officialFurRes.Executed = $true
                                $officialFurRes.Renderer = $cols[4].Trim()
                                $tmpInt = 0
                                if ([int]::TryParse($cols[11].Trim(), [ref]$tmpInt)) { $officialFurRes.MaxTempC = $tmpInt }
                                if ([int]::TryParse($cols[12].Trim(), [ref]$tmpInt)) { $officialFurRes.Score = $tmpInt }
                                if ([int]::TryParse($cols[13].Trim(), [ref]$tmpInt)) { $officialFurRes.AvgFps = $tmpInt }
                                if ([int]::TryParse($cols[14].Trim(), [ref]$tmpInt)) { $officialFurRes.MinFps = $tmpInt }
                                if ([int]::TryParse($cols[15].Trim(), [ref]$tmpInt)) { $officialFurRes.MaxFps = $tmpInt }
                            }
                        }
                    }
                    if (Test-Path $fmLog) {
                        $logTxt = Get-Content $fmLog -Raw -ErrorAction SilentlyContinue
                        if ($logTxt -match '\.max usage:\s*([^\r\n]+)') { $officialFurRes.MaxUsagePct = $Matches[1].Trim() }
                        if ($logTxt -match '\.max core clock:\s*([^\r\n]+)') { $officialFurRes.MaxCoreClock = $Matches[1].Trim() }
                        if (-not $parsedRow -and $logTxt -match 'SCORE\s*:\s*(\d+)') {
                            $officialFurRes.Executed = $true
                            $officialFurRes.Score = [int]$Matches[1]
                            if ($logTxt -match 'FPS \(min/avg/max\)\s*:\s*(\d+)\s*/\s*(\d+)\s*/\s*(\d+)') {
                                $officialFurRes.MinFps = [int]$Matches[1]
                                $officialFurRes.AvgFps = [int]$Matches[2]
                                $officialFurRes.MaxFps = [int]$Matches[3]
                            }
                        }
                    }
                    $tempTxt = if ($officialFurRes.MaxTempC -gt 0) { "$($officialFurRes.MaxTempC) C" } else { "N/D (sensor indisponivel)" }
                    if ($officialFurRes.Executed) {
                        $officialFurRes.Summary = "Score: $($officialFurRes.Score) pts | Media: $($officialFurRes.AvgFps) FPS (Min $($officialFurRes.MinFps) / Max $($officialFurRes.MaxFps)) | Temp GPU: $tempTxt | ${fmW}x${fmH}"
                        Write-Ok "FurMark 2 Oficial: $($officialFurRes.Summary)"
                    } else {
                        $officialFurRes.Summary = "Executado (codigo $($pFur.ExitCode)), sem pontuacao gravada em _scores.csv"
                        Write-Warn "FurMark 2 Oficial: $($officialFurRes.Summary)"
                    }
                } else {
                    try { $pFur.Kill() } catch { }
                    $officialFurRes.Summary = "Timeout apos $($fmSec + 35)s (encerrado por seguranca)"
                    Write-Warn "FurMark 2 Oficial: $($officialFurRes.Summary)"
                }
            } catch {
                $officialFurRes.Summary = "Falha ao executar FurMark 2: $($_.Exception.Message)"
                Write-Warn "FurMark 2 Oficial: $($officialFurRes.Summary)"
            }
        } else {
            $officialFurRes.Summary = "Detectado em '$foundFurExe' (pulado por -NoGui / -SemFurMarkOficial)"
            Write-Info "FurMark 2 Oficial: $($officialFurRes.Summary)"
        }
    } else {
        Write-Info "FurMark 2 Oficial: $($officialFurRes.Summary)"
    }
    if ($officialFurRes.MaxTempC -ge 15 -and $officialFurRes.MaxTempC -le 125) {
        Register-ExternalThermalReading -State $ThermalState -Component "GPU" -TempC ([double]$officialFurRes.MaxTempC) -SourceName "FurMark 2" -PhaseLabel "FurMark 2 Oficial"
    }
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "FurMark 2 Oficial"

    # =========================================================================
    # 5. RAM (BANDA + LATENCIA) E DISCO INTERNO (SEQ, QD1, QD8, MISTO DB, BURST)
    # =========================================================================
    Write-Sec "5/8 - Testando RAM (Banda e Latencia ns) e Disco Interno ($env:TEMP)"

    $availMb = [int]($RamAvailBytes / 1MB)
    $ramCapMb = if ($isPesado) { 2048 } else { 1024 }
    $ramTestMb = if ($Quick) { 256 } else { [Math]::Min($ramCapMb, [Math]::Max(256, [int]($availMb * 0.35))) }
    $ramTestMb = [int]([Math]::Floor($ramTestMb / 2) * 2)
    $latSteps  = if ($Quick) { 3000000 } elseif ($isPesado) { 25000000 } else { 15000000 }

    Write-Info "Medindo banda da RAM ($ramTestMb MB) + latencia aleatoria DRAM ($latSteps saltos em 64 MB)..."
    $ramRes = [KitBench.Runner]::RunRamBench($ramTestMb, $latSteps)
    Write-Ok "RAM Banda/Lat   : Copy $($ramRes.CopyGBs) GB/s (R:$($ramRes.ReadGBs) / W:$($ramRes.WriteGBs)) | Latencia: $($ramRes.LatencyNs) ns"

    $seqMb      = if ($Quick) { 256 } elseif ($isPesado) { 2048 } else { 1024 }
    $randSec    = if ($Quick) { 2 } elseif ($isPesado) { 6 } else { 4 }
    $smallCount = if ($Quick) { 500 } elseif ($isPesado) { 4000 } else { 2500 }
    Write-Info "Testando Disco C: Seq ${seqMb} MB, Random 4K QD1, Multi-Thread QD8 (${randSec}s), Misto 70/30 DB e $smallCount arqs pequenos..."
    $diskRes = [KitBench.Runner]::RunDiskBench($TempBench, $seqMb, $randSec, $smallCount)

    $cacheMode = if ($diskRes.UsedUnbuffered) { "Sem Cache (Win32 Direct)" } else { "WriteThrough (Fallback)" }
    Write-Ok "Disco Seq ($cacheMode): Read $($diskRes.SeqReadMBs) MB/s | Write $($diskRes.SeqWriteMBs) MB/s"
    Write-Ok "Disco 4K QD1    : Read $($diskRes.RandReadIOPS) IOPS | Write $($diskRes.RandWriteIOPS) IOPS"
    Write-Ok "Disco 4K QD8/DB : QD8 Read $($diskRes.RandReadQd8IOPS) IOPS | QD8 Write $($diskRes.RandWriteQd8IOPS) IOPS | Misto 70/30 DB: $($diskRes.MixedDbIOPS) IOPS"
    Write-Ok "Arqs Pequenos   : $($diskRes.SmallFilesCount) arqs em $($diskRes.SmallFilesSeconds) s ($($diskRes.SmallFilesPerSec) arqs/s)"

    $DiskSummaryType = "SSD SATA / Intermediario"
    if ($DiskList -join " " -match "NVMe" -or $diskRes.SeqReadMBs -ge 1400) { $DiskSummaryType = "NVMe SSD" }
    elseif ($diskRes.RandReadIOPS -lt 700 -or $diskRes.SeqReadMBs -lt 220) { $DiskSummaryType = "HDD Mecanico ou SSD muito lento" }
    elseif ($diskRes.SeqReadMBs -ge 350 -and $diskRes.RandReadIOPS -ge 3000) { $DiskSummaryType = "SSD SATA / Bom" }
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "RAM & Disco C:" -IncludeStorageWmi

    # =========================================================================
    # 6. CARGAS REAIS COM OS ARQUIVOS DO KIT
    # =========================================================================
    Write-Sec "6/8 - Processando cargas reais com os arquivos do kit"

    $csvFile   = Join-Path $ArqDir "01_planilhas_e_dados\dados_vendas_2M_linhas.csv"
    $jsonlFile = Join-Path $ArqDir "04_dev_banco_e_compactacao\dataset_logs_json_250MB.jsonl"
    $zipFile   = Join-Path $ArqDir "04_dev_banco_e_compactacao\projeto_dev_15000_arquivos.zip"
    $videoFile = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_60fps_alto_bitrate.mp4"
    if (-not (Test-Path -LiteralPath $videoFile)) {
        $binAlt = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_streaming_pesado_270MB.bin"
        if (Test-Path -LiteralPath $binAlt) { $videoFile = $binAlt }
    }
    $tifFile   = Join-Path $ArqDir "02_design_imagem_e_video\imagem_ultra_alta_res_12000x8000.tif"

    $hasKitFiles = (Test-Path $csvFile) -or (Test-Path $jsonlFile) -or (Test-Path $zipFile) -or (Test-Path $videoFile) -or (Test-Path $tifFile)
    $kitBench = $null
    if ($hasKitFiles) {
        Write-Info "Lendo/agregando CSV 2M, JSONL 260MB, ZIP 15k arquivos e Streaming+SHA256 4K/TIFF..."
        $kitBench = [KitBench.Runner]::RunKitFilesBench($csvFile, $jsonlFile, $zipFile, $videoFile, $tifFile, $TempBench)
        if ($kitBench.CsvLines -gt 0)   { Write-Ok "CSV 2M Linhas   : $($kitBench.CsvLines) linhas em $($kitBench.CsvSeconds) s ($($kitBench.CsvMBs) MB/s)" }
        if ($kitBench.JsonlLines -gt 0) { Write-Ok "JSONL 260 MB    : $($kitBench.JsonlLines) linhas ($($kitBench.JsonlErrors500) HTTP 500) em $($kitBench.JsonlSeconds) s ($($kitBench.JsonlMBs) MB/s)" }
        if ($kitBench.ZipEntries -gt 0) { Write-Ok "ZIP 15k Arqs    : $($kitBench.ZipEntries) arqs extraidos em $($kitBench.ZipExtractSeconds) s | Compressao 128MB: $($kitBench.ZipCompressMBs) MB/s" }
        if ($kitBench.VideoSizeMB -gt 0){ Write-Ok "Video 4K + SHA  : $($kitBench.VideoSizeMB) MB em $($kitBench.VideoReadSeconds) s ($($kitBench.VideoReadMBs) MB/s)" }
        if ($kitBench.TifSizeMB -gt 0)  { Write-Ok "TIFF 96MP + SHA : $($kitBench.TifSizeMB) MB em $($kitBench.TifReadSeconds) s ($($kitBench.TifReadMBs) MB/s)" }
    } else {
        Write-Warn "Pasta arquivos_pesados nao encontrada — pulando cargas reais do kit."
        $kitBench = New-Object KitBench.KitFileBenchResult
    }
    if ($hasKitFiles) {
        $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "Arquivos Pesados do Kit"
    }

    # =========================================================================
    # 7. ESTRESSE SUSTENTADO ADAPTATIVO NO TETO MAXIMO (CORPORATIVO vs PESADO)
    # =========================================================================
    $elapsedSoFar = ((Get-Date) - $BenchStartTime).TotalSeconds
    $targetTotalSec = $DuracaoMinutos * 60
    $minStressSec = if ($isPesado) { 90 } else { 45 }
    $stressSeconds = if ($Quick) { $(if ($isPesado) { 20 } else { 15 }) } else { [Math]::Max($minStressSec, [int]($targetTotalSec - $elapsedSoFar)) }

    Write-Sec "7/8 - Estresse Combinado Full-System ($Modo / ${stressSeconds}s) — CPU + GPU + RAM + Disco"
    $useGpuInStress = (-not $NoGui -and $glProbe.Success -and $glProbe.HasShaders)
    if ($useGpuInStress) {
        $gpuResTxt = if ($isPesado) { "1024x600 PESADO" } else { "760x440" }
        Write-Info "Aplicando carga combinada CPU + GPU OpenGL ($gpuResTxt) + RAM + Disco em malha fechada..."
    } else {
        Write-Info "Aplicando carga combinada CPU + RAM + Disco em malha fechada com controle adaptativo de latencia..."
    }
    Write-Info "----------------------------------------------------------------------------------------------------"

    $stressEngine = New-Object KitBench.AdaptiveStressEngine
    $stressEngine.Start($TempBench, $RamTotalBytes, $useGpuInStress, $isPesado)

    $stressSw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($stressSw.Elapsed.TotalSeconds -lt $stressSeconds) {
        $stepSleep = [Math]::Min(3000, [Math]::Max(300, [int](($stressSeconds - $stressSw.Elapsed.TotalSeconds) * 1000)))
        Start-Sleep -Milliseconds $stepSleep
        $secNow = $stressSw.Elapsed.TotalSeconds
        $smp = $stressEngine.CollectSample($secNow)
        $tSmp = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "Estresse Full-System" -ElapsedSec $secNow -IsStressTick
        $rem = [Math]::Max(0, [int]($stressSeconds - $secNow))

        $gpuTxt = if ($useGpuInStress -and $smp.GpuFps -gt 0) { " | GPU: {0,4} FPS (Nv{1})" -f $smp.GpuFps.ToString('0.0'), $smp.GpuLevel } else { "" }
        $tmpStr = if ($tSmp.MaxC -ge 15.0) { " | Temp: {0,4}C" -f $tSmp.MaxC.ToString('0.0') } else { "" }
        $fanStr = if ($ThermalState -and $ThermalState.LastFanRpm -gt 0) { " | Fan: $($ThermalState.LastFanRpm) RPM" } else { "" }
        $pwrStr = if ($ThermalState -and $ThermalState.LastCpuWatts -ge 0) { " | CPU $($ThermalState.LastCpuWatts)W" } else { "" }
        $lineTxt = ("  [{0,3}s | resta {1,3}s] Carga: {2,3}% | CPU: {3,5}% | RAM: {4,4}%{5} | Ops/s: {6,6} ({7,5}%) | Jitter: {8,4}ms | Disco: {9,4}ms{10}{11}{12}" -f `
            [int]$smp.ElapsedSec, $rem, $smp.LoadPct, $smp.CpuPct.ToString('0.0'), $smp.RamPct.ToString('0.0'), $gpuTxt, `
            $smp.ThroughputOpsPerSec.ToString('0.0'), $smp.NormThroughputPct.ToString('0.0'), `
            $smp.MaxJitterMs.ToString('0.0'), $smp.DiskOpMs.ToString('0.0'), $tmpStr, $fanStr, $pwrStr)

        if ($smp.ActionNote -match "REDUCAO") {
            Write-Host ($lineTxt + "  << " + $smp.ActionNote) -ForegroundColor Yellow
        } elseif ($smp.ActionNote -match "SUBIDA") {
            Write-Host ($lineTxt + "  >> " + $smp.ActionNote) -ForegroundColor Green
        } else {
            Write-Host $lineTxt -ForegroundColor Gray
        }
    }
    $stressSw.Stop()
    $null = Sample-ThermalSnapshot -State $ThermalState -PhaseLabel "Fim Estresse Full-System" -ElapsedSec $stressSw.Elapsed.TotalSeconds -IncludeStorageWmi
    $stressSum = $stressEngine.Finish()
    $stressEngine = $null
    Close-ThermalMonitor -State $ThermalState
    $ThermalSummary = Get-ThermalSummary -State $ThermalState -IsAdmin $IsAdmin

    Write-Ok ("Teto Sustentavel Medio: {0}% (Min: {1}%) | Reducoes: {2} | Subidas: {3} | Estab. Termica: {4}% | Pior Jitter: {5}ms" -f `
        $stressSum.AvgLoadPct, $stressSum.MinLoadPct, $stressSum.ReductionsCount, $stressSum.RecoveriesCount, $stressSum.ThermalStabilityPct, $stressSum.WorstJitterMs)
    if ($ThermalSummary.AnySensorAvailable) {
        Write-Ok ("Pico Termico Medido    : {0} C ({1} em '{2}') | CPU Max: {3} C | GPU Max: {4} C | SSD Max: {5} C [{6}]" -f `
            $ThermalSummary.PeakOverallC, $ThermalSummary.PeakComponent, $ThermalSummary.PeakPhase,
            $(if ($ThermalSummary.PeakCpuC -ge 15) { "$($ThermalSummary.PeakCpuC)" } else { "N/D" }),
            $(if ($ThermalSummary.PeakGpuC -ge 15) { "$($ThermalSummary.PeakGpuC)" } else { "N/D" }),
            $(if ($ThermalSummary.PeakSsdC -ge 15) { "$($ThermalSummary.PeakSsdC)" } else { "N/D" }),
            $ThermalSummary.Status)
    } else {
        Write-Info "Pico Termico Medido    : $($ThermalSummary.Status) ($($ThermalSummary.LhmNotes))"
    }
} else {
    Close-ThermalMonitor -State $ThermalState
    $ThermalSummary = Get-ThermalSummary -State $ThermalState -IsAdmin $IsAdmin
    $DiskSummaryType = if ($DiskList -join " " -match "NVMe") { "NVMe SSD" } elseif ($DiskList -join " " -match "SSD") { "SSD" } else { "Disco Interno" }
    $cpuSingle = [PSCustomObject]@{ Score = 0; ElapsedSeconds = 0.0 }
    $cpuMulti  = [PSCustomObject]@{ Score = 0; Pass1Seconds = 0.0; Pass2Seconds = 0.0 }
    $rayRes    = [PSCustomObject]@{ Width = 0; Height = 0; ElapsedSeconds = 0.0; MegaRaysPerSec = 0.0; Score = 0 }
    $imgRes    = [PSCustomObject]@{ Width = 0; Height = 0; ElapsedSeconds = 0.0; MegaPixelsPerSec = 0.0; Score = 0 }
    $cryRes    = [PSCustomObject]@{ DataMB = 0; AesMBs = 0.0; Sha256MBs = 0.0; GzipMBs = 0.0 }
    $erpRes    = [PSCustomObject]@{ ItemCount = 0; ElapsedSeconds = 0.0; Score = 0 }
    $corpMtRes = [PSCustomObject]@{ SimulatedTabs = 0; DurationSeconds = 0; OpsPerSec = 0.0; P95JitterMs = 0.0; MaxJitterMs = 0.0; FluidityScore = 0; PeakRamPct = 0.0 }
    $realTabsRes = [PSCustomObject]@{ Executed = $false; BrowserName = "Modo Raio-X"; TabCount = 0; AllocatedMbTab = 0; BrowserRamMB = 0.0; ProcessCount = 0; PeakSysRamPct = 0.0; AvgJitterMs = 0.0; LaunchSeconds = 0.0; Summary = "Pulado (Raio-X 5s)" }
    $gpu3dRes  = [PSCustomObject]@{ Success = $false; RenderTier = $RenderTier; MaxFluidTriangles = 0; PeakTriangles = 0; AvgFpsAtPeak = 0.0; MinFrameTimeMs = 0.0; Notes = "Pulado (Raio-X 5s)" }
    $furRes    = [PSCustomObject]@{ Success = $false; Renderer = ""; Width = 0; Height = 0; FurScore = 0; AvgFps = 0.0; MinFps = 0.0; P1LowFps = 0.0; MaxFps = 0.0; MaxLevel = 0; Reductions = 0; GpuThermalStabilityPct = 0.0; Notes = "Pulado (Raio-X 5s)"; Samples = @() }
    $officialFurRes = [PSCustomObject]@{ Available = $false; Executed = $false; ExePath = ""; Resolution = "-"; DurationSec = 0; Score = 0; AvgFps = 0; MinFps = 0; MaxFps = 0; MaxTempC = -1; MaxCoreClock = ""; MaxUsagePct = ""; Renderer = ""; Summary = "Pulado (Raio-X 5s)" }
    $ramRes    = [PSCustomObject]@{ BufferMB = 0; CopyGBs = 0.0; ReadGBs = 0.0; WriteGBs = 0.0; LatencyNs = 0.0 }
    $diskRes   = [PSCustomObject]@{ UsedUnbuffered = $false; SeqSizeMB = 0; SeqReadMBs = 0.0; SeqWriteMBs = 0.0; RandReadIOPS = 0; RandWriteIOPS = 0; RandReadQd8IOPS = 0; RandWriteQd8IOPS = 0; MixedDbIOPS = 0; SmallFilesCount = 0; SmallFilesSeconds = 0.0; SmallFilesPerSec = 0.0 }
    $kitBench  = [PSCustomObject]@{ CsvLines = 0; CsvSeconds = 0.0; CsvMBs = 0.0; JsonlLines = 0; JsonlErrors500 = 0; JsonlSeconds = 0.0; JsonlMBs = 0.0; ZipEntries = 0; ZipExtractSeconds = 0.0; ZipCleanSeconds = 0.0; ZipCompressMBs = 0.0; VideoSizeMB = 0.0; VideoReadSeconds = 0.0; VideoReadMBs = 0.0; TifSizeMB = 0.0; TifReadSeconds = 0.0; TifReadMBs = 0.0 }
    $hasKitFiles = $false
    $stressSum = [PSCustomObject]@{ DurationSec = 0; AvgLoadPct = 0.0; MinLoadPct = 0; ReductionsCount = 0; RecoveriesCount = 0; ThermalStabilityPct = 0.0; WorstJitterMs = 0.0; PeakOpsPerSec = 0.0; PeakRamMB = 0; MaxRamPct = 0.0; MaxDiskOpMs = 0.0; Samples = @(); Events = @(); Bottlenecks = @() }
}

    # =========================================================================
    # 8. NOTA 0-100 / VEREDITO / LAUDO HTML / DASHBOARD / REDE+WEBHOOK
    # =========================================================================
    Write-Sec $(if ($SomenteAuditoria) { "3/3 - Gerando Laudo Raio-X Dark Mode, Dashboard e Alertas" } else { "8/8 - Calculando notas 0-100, diagnostico corporativo e gerando Laudo/Dashboard" })

    $TotalDurSec = [Math]::Round(((Get-Date) - $BenchStartTime).TotalSeconds, 1)
    function Clamp100([double]$v) { return [int][Math]::Round([Math]::Min(100.0, [Math]::Max(0.0, $v)), 0) }

    $ScoreGeral = -1
    $ScoreCorporativo = -1
    $ClasseNota = "RAIO-X PREVENTIVO (AUDITORIA 5s)"
    $fluidezEff = 0
    $normCpuSingle = 0; $normCpuMulti = 0; $normRam = 0; $normDisk = 0; $normSust = 0; $normGpu = 0; $scaleRatio = 1.0
    $UseScoreAdmin = 0; $UseScoreCorpMulti = 0; $UseScoreBi = 0; $UseScoreDesign = 0; $UseScoreCad = 0; $UseScoreDev = 0
    $UsosCorporativos = @()
    $IsHddSlow = $false
    $ResumoUsoCorporativo = ""
    $p1 = [PSCustomObject]@{ Perfil = "Planilhas"; Status = "RAIO-X"; Cor = "#38BDF8"; Motivo = "Auditoria 5s" }
    $p2 = [PSCustomObject]@{ Perfil = "Design/Video"; Status = "RAIO-X"; Cor = "#38BDF8"; Motivo = "Auditoria 5s" }
    $p3 = [PSCustomObject]@{ Perfil = "3D/CAD"; Status = "RAIO-X"; Cor = "#38BDF8"; Motivo = "Auditoria 5s" }
    $p4 = [PSCustomObject]@{ Perfil = "Dev/Banco"; Status = "RAIO-X"; Cor = "#38BDF8"; Motivo = "Auditoria 5s" }
    $Perfis = @($p1, $p2, $p3, $p4)

    $ListaVaiAguentar = New-Object System.Collections.Generic.List[string]
    $ListaNaoVaiAguentar = New-Object System.Collections.Generic.List[string]
    $ListaRecomendacoesTI = New-Object System.Collections.Generic.List[string]

if (-not $SomenteAuditoria) {

    $refSingle = if ($TipoEstacao -eq "Desktop") { 2000.0 } else { 1700.0 }
    $refMulti  = if ($TipoEstacao -eq "Desktop") { 12000.0 } else { 9000.0 }
    $refGpu    = if ($TipoEstacao -eq "Desktop") { 4500.0 } else { 2500.0 }

    $normCpuSingle = Clamp100 (($cpuSingle.Score / $refSingle) * 100.0)
    $normCpuMulti  = Clamp100 (($cpuMulti.Score / $refMulti) * 100.0)
    $normRam       = Clamp100 ((($RamTotalGB / 32.0) * 58.0) + (($ramRes.CopyGBs / 35.0) * 42.0))
    $normDisk      = Clamp100 ((([Math]::Min($diskRes.SeqReadMBs, 3000) / 3000.0) * 38.0) + (([Math]::Min($diskRes.RandReadQd8IOPS, 60000) / 60000.0) * 42.0) + (([Math]::Min($diskRes.SmallFilesPerSec, 1500) / 1500.0) * 20.0))
    $normSust      = Clamp100 (($stressSum.AvgLoadPct * 0.65) + ($stressSum.ThermalStabilityPct * 0.35))

    $gpuRawPts = 0.0
    if ($furRes.Success) { $gpuRawPts = $furRes.FurScore }
    elseif ($officialFurRes.Executed) { $gpuRawPts = $officialFurRes.Score * 1.6 }
    $normGpu = if ($HasDedicatedGpu) {
        Clamp100 (40.0 + (($gpuRawPts / $refGpu) * 45.0) + (([Math]::Min($BestVramGB, 8.0) / 8.0) * 15.0))
    } else {
        Clamp100 (15.0 + ([Math]::Min(1.0, $gpuRawPts / $refGpu) * 38.0))
    }

    $fluidezEff = $corpMtRes.FluidityScore
    if ($realTabsRes.Executed) {
        $realTabFlu = Clamp100 (96.0 - ([Math]::Max(0.0, $realTabsRes.AvgJitterMs - 20.0) * 0.65) - ([Math]::Max(0.0, $realTabsRes.PeakSysRamPct - 82.0) * 2.0))
        $fluidezEff = [Math]::Round(($corpMtRes.FluidityScore * 0.65) + ($realTabFlu * 0.35), 0)
    }

    $ScoreCorporativo = Clamp100 (($normCpuSingle * 0.22) + ($normRam * 0.25) + ($normDisk * 0.22) + ($fluidezEff * 0.18) + ($normSust * 0.13))
    $ScoreGeral = if ($isPesado) {
        Clamp100 (($normCpuSingle * 0.17) + ($normCpuMulti * 0.20) + ($normRam * 0.17) + ($normDisk * 0.18) + ($normGpu * 0.14) + ($normSust * 0.14))
    } else {
        Clamp100 (($normCpuSingle * 0.18) + ($normCpuMulti * 0.16) + ($normRam * 0.22) + ($normDisk * 0.20) + ($fluidezEff * 0.12) + ($normSust * 0.12))
    }

    $ClasseNota = if ($ScoreGeral -ge 90) { "CLASSE A+ (Workstation / Elite)" }
        elseif ($ScoreGeral -ge 75) { "CLASSE A (Excelente p/ Corporativo)" }
        elseif ($ScoreGeral -ge 60) { "CLASSE B (Boa c/ Ressalvas)" }
        elseif ($ScoreGeral -ge 40) { "CLASSE C (Uso Basico / Limitada)" }
        else { "CLASSE D (Inadequada / Gargalos Severos)" }

    $IsHddSlow = ($diskRes.RandReadIOPS -lt 700 -or $diskRes.SeqReadMBs -lt 220)
    if ($IsHddSlow) {
        $ScoreCorporativo = [Math]::Min(54, $ScoreCorporativo)
        $ScoreGeral = [Math]::Min(54, $ScoreGeral)
        $ClasseNota = "CLASSE C (Gargalo Critico de Disco)"
    }

    # Notas 0-100 para os 6 usos corporativos
    $UseScoreAdmin = Clamp100 (($normCpuSingle * 0.25) + ($normDisk * 0.28) + ([Math]::Min(100.0, ($RamTotalGB / 8.0) * 85.0) * 0.25) + ($fluidezEff * 0.22))
    $UseScoreCorpMulti = Clamp100 (($normCpuSingle * 0.20) + ($normCpuMulti * 0.15) + ([Math]::Min(100.0, ($RamTotalGB / 16.0) * 95.0) * 0.28) + ($normDisk * 0.17) + ($fluidezEff * 0.20))
    $UseScoreBi = Clamp100 (($normCpuSingle * 0.30) + ($normCpuMulti * 0.22) + ([Math]::Min(100.0, ($RamTotalGB / 16.0) * 92.0) * 0.28) + ($normDisk * 0.20))
    $UseScoreDesign = Clamp100 (($normCpuMulti * 0.22) + (([Math]::Min($imgRes.MegaPixelsPerSec, 180.0) / 180.0 * 100.0) * 0.18) + ($normGpu * 0.28) + ([Math]::Min(100.0, ($RamTotalGB / 32.0) * 100.0) * 0.18) + (([Math]::Min($diskRes.SeqReadMBs, 2500.0) / 2500.0 * 100.0) * 0.14))
    if (-not $HasDedicatedGpu) { $UseScoreDesign = [Math]::Min(72, $UseScoreDesign) }
    $UseScoreCad = Clamp100 (($normGpu * 0.42) + ($normCpuSingle * 0.20) + ([Math]::Min(100.0, ($RamTotalGB / 32.0) * 100.0) * 0.18) + ($normDisk * 0.10) + ($normSust * 0.10))
    if (-not $HasDedicatedGpu) { $UseScoreCad = [Math]::Min(48, $UseScoreCad) }
    $UseScoreDev = Clamp100 (($normCpuMulti * 0.28) + ($normDisk * 0.32) + ([Math]::Min(100.0, ($RamTotalGB / 24.0) * 100.0) * 0.24) + ($normSust * 0.16))

    function New-UsoTier($nome, [int]$nota, $descUso) {
        $st = if ($nota -ge 75) { "EXCELENTE" } elseif ($nota -ge 60) { "ATENDE c/ RESSALVAS" } else { "NAO INDICADO" }
        $cor = if ($nota -ge 75) { "#22C55E" } elseif ($nota -ge 60) { "#F59E0B" } else { "#EF4444" }
        return [PSCustomObject]@{ Nome = $nome; Nota = $nota; Status = $st; Cor = $cor; Descricao = $descUso }
    }
    $UsosCorporativos = @(
        (New-UsoTier "Administrativo, Pacote Office & Reunioes" $UseScoreAdmin "Word, Outlook, Teams/Zoom e ate 15 abas simultaneas."),
        (New-UsoTier "Corporativo Pesado Multitarefa (25-35 Abas)" $UseScoreCorpMulti "Navegador cheio de sistemas web + ERP + Excel + Reuniao ao mesmo tempo."),
        (New-UsoTier "Financeiro, Controladoria & BI" $UseScoreBi "Planilhas de 250k+ linhas com VLOOKUP/SUMIFS e Power BI pesado."),
        (New-UsoTier "Design, Fotografia & Video 4K" $UseScoreDesign "Photoshop 96MP, Illustrator 100k vetores, PDFs pesados e Premiere/Resolve 4K."),
        (New-UsoTier "Engenharia 3D, Arquitetura & CAD" $UseScoreCad "AutoCAD, Revit, SketchUp e Blender com viewport 3D em tempo real."),
        (New-UsoTier "Dev, TI, Containers & Bancos de Dados" $UseScoreDev "VS Code, builds pesados, 15k arquivos, SQLite/PostgreSQL e Docker.")
    )

    function Avaliar-Perfil($nome, $problemasCriticos, $ressalvas, $okMsg) {
        if ($problemasCriticos.Count -gt 0) {
            return [PSCustomObject]@{ Perfil = $nome; Status = "REPROVADA"; Cor = "#EF4444"; Motivo = ($problemasCriticos -join " | ") }
        } elseif ($ressalvas.Count -gt 0) {
            return [PSCustomObject]@{ Perfil = $nome; Status = "COM RESSALVAS"; Cor = "#F59E0B"; Motivo = ($ressalvas -join " | ") }
        } else {
            return [PSCustomObject]@{ Perfil = $nome; Status = "APROVADA"; Cor = "#22C55E"; Motivo = $okMsg }
        }
    }

    # Perfil 1: Planilhas e Dados
    $crit1 = @(); $res1 = @()
    if ($RamTotalGB -lt 7.5) { $crit1 += "RAM insuficiente ($RamTotalGB GB) para planilhas de alta densidade e Power BI" }
    elseif ($RamTotalGB -lt 15.0) { $res1 += "RAM de $RamTotalGB GB apresenta margem reduzida com Power BI e planilhas extensas simultaneas" }
    if ($IsHddSlow) { $crit1 += "Armazenamento com baixa taxa de IOPS ($($diskRes.RandReadIOPS) IOPS) limita carga de CSVs e cache" }
    if ($cpuSingle.Score -lt 650) { $crit1 += "Desempenho CPU Single-Core reduzido ($($cpuSingle.Score)) eleva tempo de recalculo" }
    elseif ($cpuSingle.Score -lt 1050) { $res1 += "CPU Single-Core intermediaria ($($cpuSingle.Score)): recalculos acima de 200k linhas demandam alguns segundos" }
    if ($stressSum.AvgLoadPct -lt 65) { $res1 += "Sob estresse sustentado o controlador reduziu a carga media para $($stressSum.AvgLoadPct)%" }
    $p1 = Avaliar-Perfil "Planilhas e Dados (Excel, CSV, Power BI)" $crit1 $res1 "Apta para planilhas de 250k+ linhas e bases extensas com margem operacional."

    # Perfil 2: Design, Imagem e Video
    $crit2 = @(); $res2 = @()
    if ($RamTotalGB -lt 7.5) { $crit2 += "RAM insuficiente ($RamTotalGB GB) para manipulacao de imagens 96MP e edicao 4K" }
    elseif ($RamTotalGB -lt 15.0) { $res2 += "RAM de $RamTotalGB GB limita projetos com multiplas camadas e edicao 4K simultanea (recomendado 32 GB)" }
    if ($IsHddSlow) { $crit2 += "Armazenamento lento ($($diskRes.SeqReadMBs) MB/s) ocasiona quedas de quadros em midia 4K e disco de trabalho" }
    elseif ($diskRes.SeqReadMBs -lt 450) { $res2 += "Leitura sequencial ($($diskRes.SeqReadMBs) MB/s) proxima ao limite minimo para fluxos 4K de alto bitrate" }
    if ($PrimaryGpuName -eq "Nao identificada") { $res2 += "GPU nao detectada: validar presenca de aceleradora grafica dedicada para fluxos 4K" }
    elseif (-not $HasDedicatedGpu) { $res2 += "Ausencia de GPU dedicada ($PrimaryGpuName): exportacao 4K e filtros complexos apresentam maior tempo de processamento" }
    elseif ($BestVramGB -gt 0 -and $BestVramGB -lt 3.5) { $res2 += "VRAM limitada (~$BestVramGB GB) para efeitos 4K complexos" }
    if ($furRes.Success -and $furRes.FurScore -lt 350) { $res2 += "Desempenho GPU OpenGL modesto ($($furRes.FurScore) pts FurBench): fluxos 4K com efeitos pesados podem apresentar quedas de fluidez" }
    if ($imgRes.MegaPixelsPerSec -lt 25) { $res2 += "Taxa de filtragem de imagem em CPU moderada ($($imgRes.MegaPixelsPerSec) MP/s)" }
    if ($cpuMulti.Score -lt 2500) { $crit2 += "Capacidade CPU Multi-Core reduzida ($($cpuMulti.Score)) para renderizacao de video e PDFs densos" }
    $p2 = Avaliar-Perfil "Design, Imagem e Video (Photoshop, PDF, 4K)" $crit2 $res2 "Capacidade adequada para imagens 96MP, filtragem, PDFs densos e edicao 4K."

    # Perfil 3: 3D, Arquitetura e CAD
    $crit3 = @(); $res3 = @()
    if ($PrimaryGpuName -eq "Nao identificada") { $res3 += "GPU nao detectada: validar manualmente disponibilidade de aceleradora grafica para 3D/CAD" }
    elseif (-not $HasDedicatedGpu) { $crit3 += "Ausencia de GPU dedicada ($PrimaryGpuName): viewports 3D/Revit/Blender complexos terao degradacao severa de FPS" }
    elseif ($BestVramGB -gt 0 -and $BestVramGB -lt 3.5) { $res3 += "VRAM de ~$BestVramGB GB restrita para cenas 3D de alta densidade (recomendado >= 6 GB)" }
    if ($furRes.Success -and ($furRes.MaxLevel -le 3 -or $furRes.FurScore -lt 450)) {
        $res3 += "Desempenho de shader GPU modesto ($($furRes.AvgFps) FPS medio no nivel $($furRes.MaxLevel)/10 do FurBench)"
    }
    if ($gpu3dRes.Success -and $gpu3dRes.MaxFluidTriangles -gt 0 -and $gpu3dRes.MaxFluidTriangles -lt 100000) {
        $res3 += "Viewport 3D DirectX manteve fluidez apenas ate $($gpu3dRes.MaxFluidTriangles) triangulos"
    }
    if ($RamTotalGB -lt 7.5) { $crit3 += "RAM de $RamTotalGB GB insuficiente para modelos 3D e plantas complexas" }
    elseif ($RamTotalGB -lt 15.0) { $res3 += "RAM de $RamTotalGB GB atende CAD 2D, porem apresenta restricao em projetos Revit/Blender extensos" }
    if ($cpuSingle.Score -lt 950) { $res3 += "CPU Single-Core ($($cpuSingle.Score)) abaixo do recomendado para responsividade de viewport CAD" }
    if ($IsHddSlow) { $crit3 += "Armazenamento lento eleva tempo de carga de bibliotecas, texturas e projetos CAD" }
    if ($stressSum.ThermalStabilityPct -lt 78) { $res3 += "Estabilidade termica de $($stressSum.ThermalStabilityPct)% em carga continua pode reduzir FPS em renderizacoes prolongadas" }
    $p3 = Avaliar-Perfil "3D, Arquitetura e CAD (AutoCAD, Revit, Blender)" $crit3 $res3 "Apta para modelagem 3D, plantas industriais complexas e renderizacao."

    # Perfil 4: Dev, Bancos de Dados e Compactacao
    $crit4 = @(); $res4 = @()
    if ($IsHddSlow -or $diskRes.SmallFilesPerSec -lt 120) { $crit4 += "I/O aleatorio e taxa de arquivos pequenos reduzidos ($($diskRes.RandReadIOPS) IOPS, $($diskRes.SmallFilesPerSec) arqs/s): builds, Git e bancos sofrerao alta latencia" }
    elseif ($diskRes.RandReadIOPS -lt 4500 -or $diskRes.SmallFilesPerSec -lt 250) { $res4 += "I/O aleatorio ou rajada de arquivos pequenos moderado ($($diskRes.RandReadIOPS) IOPS, $($diskRes.SmallFilesPerSec) arqs/s)" }
    if ($RamTotalGB -lt 7.5) { $crit4 += "RAM de $RamTotalGB GB insuficiente para execucao simultanea de IDE, containers/VMs e SGBD" }
    elseif ($RamTotalGB -lt 15.0) { $res4 += "RAM de $RamTotalGB GB atende desenvolvimento e SQLite, com margem reduzida para multiplas VMs/Docker" }
    if ($cpuMulti.Score -lt 2200) { $res4 += "CPU Multi-Core ($($cpuMulti.Score)) modesta para compilacoes paralelas" }
    $p4 = Avaliar-Perfil "Dev, Bancos e Compactacao (VS Code, SQLite, ZIP)" $crit4 $res4 "Alta responsividade para compilacao, consultas SQL, analise de logs e operacoes em lote."

    $Perfis = @($p1, $p2, $p3, $p4)

    # Gera sintese formal de adequacao por vertical, capacidades homologadas e restricoes tecnicas
    $usosAprovados = @($UsosCorporativos | Where-Object { $_.Nota -ge 75 } | ForEach-Object { "$($_.Nome) ($($_.Nota)/100)" })
    $usosRessalvas = @($UsosCorporativos | Where-Object { $_.Nota -ge 60 -and $_.Nota -lt 75 } | ForEach-Object { "$($_.Nome) ($($_.Nota)/100)" })
    $ResumoUsoCorporativo = if ($usosAprovados.Count -ge 5) {
        "Estacao $TipoEstacao homologada para operacao corporativa integral e cargas de alta exigencia ($($usosAprovados -join '; ')). Nota Corporativa $ScoreCorporativo/100 ($ClasseNota)."
    } elseif ($usosAprovados.Count -ge 2) {
        "Estacao $TipoEstacao homologada para as verticais: $($usosAprovados -join ', '). Nota Corporativa $ScoreCorporativo/100 ($ClasseNota)." + $(if ($usosRessalvas.Count -gt 0) { " Opera com ressalvas tecnicas em: $($usosRessalvas -join ', ')." } else { "" })
    } elseif ($UseScoreAdmin -ge 65) {
        "Estacao $TipoEstacao homologada prioritariamente para rotinas administrativas, sistemas web e pacote Office ($UseScoreAdmin/100), com restricoes em processamento pesado."
    } else {
        "Estacao $TipoEstacao com indice abaixo do padrao corporativo minimo ($ScoreCorporativo/100) — requer adequacao de hardware antes da entrada em producao."
    }

    $ListaVaiAguentar = New-Object System.Collections.Generic.List[string]
    $ListaNaoVaiAguentar = New-Object System.Collections.Generic.List[string]
    $ListaRecomendacoesTI = New-Object System.Collections.Generic.List[string]

    if ($corpMtRes.FluidityScore -ge 75 -and $RamTotalGB -ge 15.0) {
        $ListaVaiAguentar.Add("Operacao corporativa multitarefa (25 a 35+ abas simultaneas, sistemas ERP/CRM web, videoconferencia Full HD e planilhas) sem latencia perceptivel (Fluidez $($corpMtRes.FluidityScore)/100, $RamTotalGB GB RAM).")
    } elseif ($UseScoreAdmin -ge 65) {
        $ListaVaiAguentar.Add("Rotina administrativa padrao (Pacote Office, ate 15 abas simultaneas, ERP web e videoconferencia) com responsividade estavel.")
    }
    if ($p1.Status -eq "APROVADA") {
        $ListaVaiAguentar.Add("Planilhas financeiras complexas (250 mil+ linhas, VLOOKUP/SUMIFS) e bases Power BI / CSV de 2 milhoes de registros com baixa latencia (CPU Single $($cpuSingle.Score) pts).")
    }
    if ($p4.Status -eq "APROVADA") {
        $ListaVaiAguentar.Add("Desenvolvimento de software, Git, repositorios com milhares de arquivos ($($diskRes.SmallFilesPerSec) arqs/s) e consultas SQL intensivas ($($diskRes.MixedDbIOPS) IOPS mistos em $DiskSummaryType).")
    }
    if ($p2.Status -eq "APROVADA") {
        $ListaVaiAguentar.Add("Manipulacao de imagens em alta resolucao (96 MP), PDFs densos e edicao de video 4K com taxa de leitura de $($diskRes.SeqReadMBs) MB/s e CPU Multi $($cpuMulti.Score) pts.")
    } elseif ($HasDedicatedGpu -eq $false -and $cpuMulti.Score -ge 4500 -and $RamTotalGB -ge 15.0 -and -not $IsHddSlow) {
        $ListaVaiAguentar.Add("Edicao moderada de imagens, ilustracao vetorial e cortes lineares de video (com restricao em aceleracao 3D/GPU dedicada).")
    }
    if ($p3.Status -eq "APROVADA") {
        $ListaVaiAguentar.Add("Modelagem 3D, AutoCAD, Revit e Blender complexos com aceleracao grafica adequada ($PrimaryGpuName).")
    }
    if ($stressSum.AvgLoadPct -ge 85 -and $stressSum.ThermalStabilityPct -ge 82) {
        $ListaVaiAguentar.Add("Regime prolongado de carga sustentada mantendo teto medio de $($stressSum.AvgLoadPct)% e estabilidade termica de $($stressSum.ThermalStabilityPct)%.")
    }
} else {
    $ResumoUsoCorporativo = "Auditoria preventiva (Modo Raio-X) concluida em $TotalDurSec s. Windows 7d: $($WinHealth.Status) | SSD SMART: $($StorageBat.DiskHealthStatus) | Rede: $($Compliance.NetLinkSummary) | RAM: $($Compliance.RamChannelStatus)."
    if ($WinHealth.Status -eq "ESTAVEL") { $ListaVaiAguentar.Add("Estabilidade de sistema operacional validada nos registros dos ultimos 7 dias (ausencia de desligamentos inesperados, BSODs ou erros WHEA).") }
    if ($StorageBat.DiskHealthStatus -eq "SAUDAVEL") { $ListaVaiAguentar.Add("Subsistema de armazenamento com saude nominal ($DiskSummaryType | Erros SMART: $($StorageBat.DiskSmartErrors)).") }
    if ($Compliance.AvProtected -and $Compliance.TpmOk -and $Compliance.SecureBootOk) { $ListaVaiAguentar.Add("Conformidade de seguranca em dia: TPM, Secure Boot e Antivirus/EDR ativos ($($Compliance.AvSummary)).") }
    if (-not $Compliance.NetSlowAlert -and $Compliance.NetAdapters.Count -gt 0) { $ListaVaiAguentar.Add("Interface de rede operando em alta largura de banda ($($Compliance.NetLinkSummary)).") }
    if ($ListaVaiAguentar.Count -eq 0) { $ListaVaiAguentar.Add("Coleta preventiva de inventario, telemetria de hardware e conformidade concluida com exito.") }
}

    # Alertas gerais de Benchmarks + Hardware + Windows 7d + WHEA + SSD/Bateria + Conformidade (valem para TODOS os modos)
if (-not $SomenteAuditoria) {
    # Limitacoes Tecnicas e Restricoes de Benchmark/Hardware
    if ($IsHddSlow) {
        $ListaNaoVaiAguentar.Add("Inicializacao rapida, planilhas densas e operacoes em lote com arquivos pequenos: o dispositivo de armazenamento atual ($DiskSummaryType, $($diskRes.RandReadIOPS) IOPS / $($diskRes.SeqReadMBs) MB/s) gera fila elevada de I/O.")
        $ListaRecomendacoesTI.Add("Substituir a unidade de armazenamento por SSD NVMe ou SSD SATA para eliminacao imediata do gargalo de I/O.")
    }
    if ($RamTotalGB -lt 7.5) {
        $ListaNaoVaiAguentar.Add("Multitarefa intensa (15+ abas, Power BI, Excel extenso, Docker/VMs ou Photoshop): com $RamTotalGB GB de RAM ocorre pressao de paginacao em disco e degradacao acentuada.")
        $ListaRecomendacoesTI.Add("Expandir memoria RAM para no minimo 16 GB (ou 32 GB para perfis de Design, Desenvolvimento ou BI).")
    } elseif ($RamTotalGB -lt 15.0) {
        $ListaNaoVaiAguentar.Add("Cargas simultaneas extremas (30+ abas + Docker/VM + edicao 4K): $RamTotalGB GB de RAM operam proximos ao limite de saturacao nesses cenarios.")
        $ListaRecomendacoesTI.Add("Avaliar expansao para 16 GB ou 32 GB caso a estacao seja destinada a Engenharia, Design ou Desenvolvimento.")
    }
    if (-not $HasDedicatedGpu) {
        $ListaNaoVaiAguentar.Add("Modelagem 3D complexa (Revit, Blender, renderizacao por GPU) e timeline 4K com multiplos efeitos em tempo real: limitacao inerente ao grafico integrado ($PrimaryGpuName) com memoria compartilhada.")
        if ($TipoEstacao -eq "Desktop") {
            $ListaRecomendacoesTI.Add("Para fluxos 3D/CAD ou Video 4K, instalar aceleradora grafica dedicada (ex.: RTX/GTX/Radeon Pro >= 6 GB VRAM).")
        } else {
            $ListaRecomendacoesTI.Add("Alocar este notebook para operacoes Corporativas, BI ou Desenvolvimento; para 3D/CAD ou 4K, especificar estacao Workstation com GPU dedicada.")
        }
    } elseif ($BestVramGB -gt 0 -and $BestVramGB -lt 3.5) {
        $ListaNaoVaiAguentar.Add("Cenas 3D de alta densidade (>1M triangulos com texturas complexas) e projetos 4K extensos devido a VRAM de ~$BestVramGB GB.")
    }
    if ($furRes.Success -and $furRes.FurScore -lt 380) {
        $ListaNaoVaiAguentar.Add("Viewports 3D exigentes ou shaders OpenGL intensivos (pontuacao FurBench $($furRes.FurScore) pts / media $($furRes.AvgFps) FPS).")
    }
    if ($stressSum.ThermalStabilityPct -lt 78 -or $stressSum.AvgLoadPct -lt 68) {
        $ListaNaoVaiAguentar.Add("Operacao continua em carga maxima sem reducao de clock: sistema recuou carga media para $($stressSum.AvgLoadPct)% (estabilidade termica $($stressSum.ThermalStabilityPct)%), indicando throttling termico ou restricao energetica.")
        $ListaRecomendacoesTI.Add("Inspecionar sistema de arrefecimento, limpeza de dissipadores, substituicao de pasta termica e validar uso da fonte original.")
    }
    if ($NaBateria) {
        $ListaNaoVaiAguentar.Add("Rendimento maximo fora da rede eletrica: ensaio executado em BATERIA ($StatusBateria), condicao em que o gerenciamento de energia restringe CPU e GPU.")
        $ListaRecomendacoesTI.Add("Repetir o protocolo de homologacao conectado a alimentacao AC para afericao do desempenho nominal maximo.")
    }
    if ($IsPowerSaver) {
        $ListaNaoVaiAguentar.Add("Extracao do desempenho nominal com o plano de energia atual '$PowerPlan' ativo.")
        $ListaRecomendacoesTI.Add("Manter o plano de energia configurado em Alto Desempenho ou Melhor Desempenho durante operacao em AC.")
    }
}
    if ($WinHealth.WheaErrors -gt 0) {
        $ListaNaoVaiAguentar.Add("Confiabilidade de hardware em risco critico: registrados $($WinHealth.WheaErrors) evento(s) WHEA (IDs 17/18/19/20/47 — CPU, memoria ou barramento PCIe) nos ultimos 7 dias.")
        $ListaRecomendacoesTI.Add("CRITICO: Executar diagnostico completo de memoria RAM, atualizar BIOS/firmware e inspecionar fonte/placa-mae.")
    }
    if ($WinHealth.ThermalShutdowns -gt 0) {
        $ListaNaoVaiAguentar.Add("Estabilidade termica comprometida: registrados $($WinHealth.ThermalShutdowns) desligamento(s) por protecao termica nos ultimos 7 dias (IDs 86/87/125).")
        $ListaRecomendacoesTI.Add("Intervencao imediata recomendada: higienizacao de coolers/dissipadores, substituicao de pasta termica e verificacao de fluxo de ar.")
    }
    if ($WinHealth.UnexpectedShutdowns -gt 0) {
        $ListaNaoVaiAguentar.Add("Disponibilidade operacional sem auditoria eletrica previa: registrados $($WinHealth.UnexpectedShutdowns) desligamento(s) inesperado(s) (Kernel-Power 41 / EventLog 6008) nos ultimos 7 dias.")
        $ListaRecomendacoesTI.Add("Inspecionar fonte de alimentacao, alimentacao/nobreak, modulos de memoria e integridade de arquivos do sistema (sfc /scannow).")
    }
    if ($WinHealth.BsodCount -gt 0) {
        $ListaNaoVaiAguentar.Add("Execucao critica livre de interrupcoes: registradas $($WinHealth.BsodCount) ocorrencia(s) de Tela Azul / BSOD nos ultimos 7 dias (BugCheck 1001 / Minidump).")
        $ListaRecomendacoesTI.Add("Analisar arquivos de despejo em C:\Windows\Minidump, atualizar drivers/BIOS e testar integridade de RAM e SSD.")
    }
    if ($WinHealth.DiskErrors -gt 0) {
        $ListaNaoVaiAguentar.Add("Integridade de armazenamento em alerta: registrados $($WinHealth.DiskErrors) erro(s) de disco/controladora/NTFS (IDs 7/11/51/55/129/153) nos ultimos 7 dias.")
        $ListaRecomendacoesTI.Add("Verificar conexoes SATA/NVMe, saude SMART do SSD e executar chkdsk com backup preventivo imediato.")
    }
    if ($WinHealth.GpuTdrCount -gt 0) {
        $ListaNaoVaiAguentar.Add("Estabilidade grafica continua: registradas $($WinHealth.GpuTdrCount) reinicializacao(oes) de driver de video (Display TDR 4101) nos ultimos 7 dias.")
        $ListaRecomendacoesTI.Add("Atualizar driver de video para versao WHQL estavel e monitorar temperaturas e alimentacao da GPU.")
    }
    if ($WinHealth.AppCrashes -ge 8) {
        $appsTxt = if ($WinHealth.TopCrashingApps.Count -gt 0) { " (" + ($WinHealth.TopCrashingApps -join ", ") + ")" } else { "" }
        $ListaRecomendacoesTI.Add("Investigar falhas recorrentes de aplicativos nos ultimos 7 dias ($($WinHealth.AppCrashes) eventos ID 1000/1002$appsTxt).")
    }
    if ($StorageBat.DiskHealthStatus -eq "CRITICO" -or ($StorageBat.DiskRemainingLifePct -ge 0 -and $StorageBat.DiskRemainingLifePct -lt 30)) {
        $ListaNaoVaiAguentar.Add("Confiabilidade de armazenamento comprometida: unidade com status $($StorageBat.DiskHealthStatus) (vida util restante $($StorageBat.DiskRemainingLifePct)% | Erros SMART: $($StorageBat.DiskSmartErrors)).")
        $ListaRecomendacoesTI.Add("Executar backup imediato e programar substituicao preventiva da unidade de armazenamento.")
    } elseif ($StorageBat.DiskRemainingLifePct -ge 0 -and $StorageBat.DiskRemainingLifePct -lt 50) {
        $ListaRecomendacoesTI.Add("Monitorar desgaste progressivo do SSD ($($StorageBat.DiskRemainingLifePct)% de vida util restante) nas proximas auditorias.")
    }
    if ($StorageBat.HasBattery -and $StorageBat.BatteryHealthPct -ge 0 -and $StorageBat.BatteryHealthPct -lt 60.0) {
        $ListaNaoVaiAguentar.Add("Autonomia prolongada em operacao movel: bateria do notebook apresenta apenas $($StorageBat.BatteryHealthPct)% da capacidade de projeto ($($StorageBat.BatteryCycles) ciclos).")
        $ListaRecomendacoesTI.Add("Programar substituicao preventiva da bateria antes da alocacao em atividades externas.")
    }
    if ($Compliance.RamSingleAlert) {
        $ListaNaoVaiAguentar.Add("Largura de banda de memoria e desempenho grafico integrado reduzidos pela operacao em $($Compliance.RamChannelStatus).")
        $ListaRecomendacoesTI.Add("Instalar segundo modulo de memoria RAM compativel para habilitar topologia Dual-Channel.")
    }
    if ($Compliance.NetSlowAlert) {
        $ListaNaoVaiAguentar.Add("Taxa de transferencia em rede corporativa limitada: interface cabeada negociando abaixo de 1 Gbps ($($Compliance.NetLinkSummary)).")
        $ListaRecomendacoesTI.Add("Substituir cabeamento Ethernet (Cat5e/Cat6) ou revisar porta de switch e configuracao de negociacao da placa de rede.")
    }
    if (-not $Compliance.AvProtected) {
        $ListaRecomendacoesTI.Add("ALERTA DE SEGURANCA: Nenhum agente antivirus/EDR ativo detectado via SecurityCenter2 ($($Compliance.AvSummary)).")
    }
    if (-not $Compliance.TpmOk -or -not $Compliance.SecureBootOk) {
        $ListaRecomendacoesTI.Add("Habilitar TPM 2.0 ($($Compliance.TpmStatus)) e Secure Boot ($($Compliance.SecureBootStatus)) no firmware UEFI/BIOS para conformidade Windows 11/BitLocker.")
    }
    if ($Compliance.StartupCount -ge 12) {
        $ListaRecomendacoesTI.Add("Otimizar tempo de inicializacao do Windows: $($Compliance.StartupCount) aplicativos configurados no Startup.")
    }
    if ($ThermalSummary.AnySensorAvailable) {
        if ($ThermalSummary.PeakOverallC -ge 87.0) {
            $ListaNaoVaiAguentar.Add("Carga sustentada prolongada sem risco de estrangulamento termico: pico termico registrado de $($ThermalSummary.PeakOverallC) C em $($ThermalSummary.PeakComponent) (fase '$($ThermalSummary.PeakPhase)').")
            $ListaRecomendacoesTI.Add("Realizar manutencao preventiva no sistema de arrefecimento e substituicao de composto termico.")
        } elseif ($ThermalSummary.PeakOverallC -ge 75.0) {
            $ListaRecomendacoesTI.Add("Pico termico de $($ThermalSummary.PeakOverallC) C registrado em $($ThermalSummary.PeakComponent) — acompanhar evolucao no Dashboard e assegurar ventilacao adequada.")
        }
    } elseif (-not $IsAdmin) {
        $ListaRecomendacoesTI.Add("Sensores termicos de CPU/NVMe restritos sem privilegio Administrador; utilize 'Elevar p/ Admin' (e driver PawnIO se necessario) para registro termico integral em graus C.")
    }
    if ($ListaNaoVaiAguentar.Count -eq 0) {
        $ListaNaoVaiAguentar.Add("Nenhuma limitacao tecnica critica identificada nos criterios avaliados.")
    }
    if ($ListaRecomendacoesTI.Count -eq 0) {
        $ListaRecomendacoesTI.Add("Equipamento equilibrado e em conformidade tecnica para operacao corporativa imediata.")
    }

    if (-not $SomenteAuditoria) {
        Write-Host ("`n  --- VEREDITO FURYBENCH PRO ({0} / {1}) ---" -f $TipoEstacao, $ModoExecucao) -ForegroundColor White
        Write-Host ("  Nota Geral: {0}/100  |  Nota Corporativa: {1}/100  |  Teto Sustentavel: {2}%  |  {3}" -f `
            $ScoreGeral, $ScoreCorporativo, $stressSum.AvgLoadPct, $ClasseNota) -ForegroundColor Cyan
        foreach ($pf in $Perfis) {
            $fg = if ($pf.Status -eq "APROVADA") { "Green" } elseif ($pf.Status -eq "COM RESSALVAS") { "Yellow" } else { "Red" }
            Write-Host ("  [{0,-13}] {1}" -f $pf.Status, $pf.Perfil) -ForegroundColor $fg
            Write-Host ("                  -> " + $pf.Motivo) -ForegroundColor Gray
        }
    } else {
        Write-Host ("`n  --- VEREDITO RAIO-X 5s FURYBENCH PRO ({0}) ---" -f $TipoEstacao) -ForegroundColor White
        Write-Host ("  Win7d: {0} | SSD: {1} | Rede: {2} | Duracao: {3}s" -f $WinHealth.Status, $StorageBat.DiskHealthStatus, $Compliance.NetLinkSummary, $TotalDurSec) -ForegroundColor Cyan
    }

    function Get-LightSafeHex([string]$c) {
        switch (($c + "").ToUpperInvariant()) {
            "#22C55E" { return "#34D399" }
            "#4ADE80" { return "#34D399" }
            "#047857" { return "#34D399" }
            "#34D399" { return "#34D399" }
            "#38BDF8" { return "#E8C15A" }
            "#1D6FE2" { return "#E8C15A" }
            "#7C3AED" { return "#5EEAD4" }
            "#A78BFA" { return "#5EEAD4" }
            "#F59E0B" { return "#FB923C" }
            "#EAB308" { return "#FB923C" }
            "#B45309" { return "#FB923C" }
            "#EF4444" { return "#F87171" }
            "#B91C1C" { return "#F87171" }
            "#94A3B8" { return "#89AE9A" }
            "#3D5A80" { return "#89AE9A" }
            "#8BB4DD" { return "#89AE9A" }
            default   { if ($c) { return $c } else { return "#E8C15A" } }
        }
    }

    # Determina pasta de saida gravavel
    $OutDir = $ResDir
    try {
        if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
        $probe = Join-Path $OutDir ".write_probe"
        [System.IO.File]::WriteAllText($probe, "ok")
        Remove-Item $probe -Force
    } catch {
        $OutDir = Join-Path $env:USERPROFILE "Desktop\Resultados_FURYBENCH"
        New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
        Write-Warn "Sem permissao para gravar em '$ResDir'. Salvando em '$OutDir'."
    }

    $Stamp = $DataHora.ToString("yyyyMMdd_HHmmss")
    $HtmlPath = if ($SomenteAuditoria) {
        Join-Path $OutDir ("relatorio_raiox_{0}_{1}.html" -f $Hostname, $Stamp)
    } else {
        Join-Path $OutDir ("relatorio_{0}_{1}_{2}_{3}.html" -f $Hostname, $TipoEstacao.ToLower(), $Modo.ToLower(), $Stamp)
    }
    $CsvOutPath = Join-Path $OutDir "comparativo_maquinas.csv"

    # Dimensoes padrao para graficos SVG (usadas tambem pelo grafico termico)
    $svgW = 960.0; $svgH = 220.0; $padL = 44.0; $padR = 16.0; $padT = 16.0; $padB = 28.0
    $plotW = $svgW - $padL - $padR; $plotH = $svgH - $padT - $padB
    $y85 = Fmt-Inv ($padT + $plotH - (0.85 * $plotH)) 1
    $y50 = Fmt-Inv ($padT + $plotH - (0.50 * $plotH)) 1
    $xEnd = Fmt-Inv ($svgW - $padR) 1
    $yBot = Fmt-Inv ($padT + $plotH) 1
    $maxElapsed = 1.0
    $svgChart1 = ""; $svgChart2 = ""; $svgGauge = ""

    if (-not $SomenteAuditoria) {
        $samples = $stressSum.Samples
        $nPts = $samples.Count
        $maxElapsed = if ($nPts -gt 0 -and $samples[$nPts - 1].ElapsedSec -gt 0) { [double]$samples[$nPts - 1].ElapsedSec } else { 1.0 }

        $ptsLoad = New-Object System.Collections.Generic.List[string]
        $ptsThr  = New-Object System.Collections.Generic.List[string]
        $ptsCpu  = New-Object System.Collections.Generic.List[string]
        $ptsRam  = New-Object System.Collections.Generic.List[string]
        $jitterDots = ""

        for ($i = 0; $i -lt $nPts; $i++) {
            $s = $samples[$i]
            $x = $padL + (($s.ElapsedSec / $maxElapsed) * $plotW)
            $yLoad = $padT + $plotH - (([Math]::Min(100.0, [Math]::Max(0.0, $s.LoadPct)) / 100.0) * $plotH)
            $yThr  = $padT + $plotH - (([Math]::Min(110.0, [Math]::Max(0.0, $s.NormThroughputPct)) / 110.0) * $plotH)
            $yCpu  = $padT + $plotH - (([Math]::Min(100.0, [Math]::Max(0.0, $s.CpuPct)) / 100.0) * $plotH)
            $yRam  = $padT + $plotH - (([Math]::Min(100.0, [Math]::Max(0.0, $s.RamPct)) / 100.0) * $plotH)

            $xStr = Fmt-Inv $x 1
            $ptsLoad.Add("$xStr,$(Fmt-Inv $yLoad 1)")
            $ptsThr.Add("$xStr,$(Fmt-Inv $yThr 1)")
            $ptsCpu.Add("$xStr,$(Fmt-Inv $yCpu 1)")
            $ptsRam.Add("$xStr,$(Fmt-Inv $yRam 1)")

            if ($s.MaxJitterMs -gt 140.0) {
                $colDot = if ($s.MaxJitterMs -gt 300.0) { "#EF4444" } else { "#F59E0B" }
                $jitterDots += "<circle cx='$xStr' cy='$(Fmt-Inv $yCpu 1)' r='4.5' fill='$colDot'><title>$(Fmt-Inv $s.ElapsedSec 0)s: Jitter $(Fmt-Inv $s.MaxJitterMs 0)ms</title></circle>"
            }
        }

        $svgChart1 = @"
<svg viewBox="0 0 960 220" style="width:100%;height:auto;background:rgba(7,22,16,0.78);border-radius:10px;border:1px solid rgba(62,107,85,0.45);">
  <line x1="44" y1="16" x2="44" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$yBot" x2="$xEnd" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$y50" x2="$xEnd" y2="$y50" stroke="rgba(62,107,85,0.45)" stroke-dasharray="4,4" stroke-width="1"/>
  <text x="8" y="22" font-size="11" fill="#89AE9A">100%</text>
  <text x="14" y="$y50" font-size="11" fill="#89AE9A">50%</text>
  <text x="20" y="$yBot" font-size="11" fill="#89AE9A">0%</text>
  <text x="46" y="210" font-size="11" fill="#89AE9A">0s</text>
  <text x="895" y="210" font-size="11" fill="#89AE9A">$(Fmt-Inv $maxElapsed 0)s</text>
  <polyline fill="none" stroke="#5EEAD4" stroke-width="2.5" points="$($ptsLoad -join ' ')"/>
  <polyline fill="none" stroke="#E8C15A" stroke-width="2" stroke-dasharray="5,3" points="$($ptsThr -join ' ')"/>
</svg>
"@

        $svgChart2 = @"
<svg viewBox="0 0 960 220" style="width:100%;height:auto;background:rgba(7,22,16,0.78);border-radius:10px;border:1px solid rgba(62,107,85,0.45);">
  <line x1="44" y1="16" x2="44" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$yBot" x2="$xEnd" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$y85" x2="$xEnd" y2="$y85" stroke="#F87171" stroke-dasharray="5,4" stroke-width="1"/>
  <text x="8" y="22" font-size="11" fill="#89AE9A">100%</text>
  <text x="14" y="$y85" font-size="11" fill="#F87171">85%</text>
  <text x="20" y="$yBot" font-size="11" fill="#89AE9A">0%</text>
  <text x="46" y="210" font-size="11" fill="#89AE9A">0s</text>
  <text x="895" y="210" font-size="11" fill="#89AE9A">$(Fmt-Inv $maxElapsed 0)s</text>
  <polyline fill="none" stroke="#E8C15A" stroke-width="2.2" points="$($ptsCpu -join ' ')"/>
  <polyline fill="none" stroke="#5EEAD4" stroke-width="2.2" points="$($ptsRam -join ' ')"/>
  $jitterDots
</svg>
"@

        $gaugeColor = if ($ScoreGeral -ge 75) { "#E8C15A" } elseif ($ScoreGeral -ge 60) { "#FB923C" } else { "#F87171" }
        $circum = 2.0 * [Math]::PI * 44.0
        $dashFill = Fmt-Inv ($circum * ($ScoreGeral / 100.0)) 1
        $dashTotal = Fmt-Inv $circum 1
        $svgGauge = @"
<svg width="112" height="112" viewBox="0 0 112 112">
  <circle cx="56" cy="56" r="44" fill="none" stroke="rgba(62,107,85,0.40)" stroke-width="10"/>
  <circle cx="56" cy="56" r="44" fill="none" stroke="$gaugeColor" stroke-width="10" stroke-linecap="round"
    stroke-dasharray="$dashFill $dashTotal" transform="rotate(-90 56 56)"/>
  <text x="56" y="55" text-anchor="middle" font-size="26" font-weight="800" fill="#E9F7D9">$ScoreGeral</text>
  <text x="56" y="73" text-anchor="middle" font-size="10.5" fill="#89AE9A">NOTA / 100</text>
</svg>
"@
    }

    $usosHtml = ""
    if (-not $SomenteAuditoria) {
        foreach ($u in $UsosCorporativos) {
            $uBg = if ($u.Nota -ge 75) { "rgba(232,193,90,0.14)" } elseif ($u.Nota -ge 60) { "rgba(251,146,60,0.16)" } else { "rgba(248,113,113,0.16)" }
            $uCor = Get-LightSafeHex $u.Cor
            $usosHtml += @"
        <div class="uso-item">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;">
            <div>
              <strong style="color:#E9F7D9;font-size:13.5px;">$([System.Net.WebUtility]::HtmlEncode($u.Nome))</strong>
              <div style="font-size:12px;color:#89AE9A;margin-top:2px;">$([System.Net.WebUtility]::HtmlEncode($u.Descricao))</div>
            </div>
            <div style="text-align:right;white-space:nowrap;">
              <span style="font-size:18px;font-weight:800;color:$uCor;">$($u.Nota)</span><span style="font-size:11px;color:#89AE9A;">/100</span><br>
              <span class="badge" style="background:$uBg;color:$uCor;font-size:10.5px;">$($u.Status)</span>
            </div>
          </div>
          <div class="bar-wrap" style="margin-top:8px;"><div class="bar-fill" style="width:$(Fmt-Inv $u.Nota 0)%;background:$uCor;"></div></div>
        </div>
"@
        }
    }

    $vaiHtml = ($ListaVaiAguentar | ForEach-Object { "<li>$([System.Net.WebUtility]::HtmlEncode($_))</li>" }) -join "`n"
    $naoVaiHtml = ($ListaNaoVaiAguentar | ForEach-Object { "<li>$([System.Net.WebUtility]::HtmlEncode($_))</li>" }) -join "`n"
    $recHtml = ($ListaRecomendacoesTI | ForEach-Object { "<li>$([System.Net.WebUtility]::HtmlEncode($_))</li>" }) -join "`n"

    $perfisHtml = ""
    foreach ($pf in $Perfis) {
        $pfCor = Get-LightSafeHex $pf.Cor
        $badgeBg = if ($pf.Status -eq "APROVADA") { "rgba(5,150,105,0.14)" } elseif ($pf.Status -eq "COM RESSALVAS") { "rgba(217,119,6,0.15)" } else { "rgba(220,38,38,0.14)" }
        $perfisHtml += @"
        <tr>
          <td><strong>$([System.Net.WebUtility]::HtmlEncode($pf.Perfil))</strong></td>
          <td><span class="badge" style="background:$badgeBg;color:$pfCor;">$($pf.Status)</span></td>
          <td>$([System.Net.WebUtility]::HtmlEncode($pf.Motivo))</td>
        </tr>
"@
    }

    $eventsHtml = ($stressSum.Events | ForEach-Object { "<li>$([System.Net.WebUtility]::HtmlEncode($_))</li>" }) -join "`n"
    $bottlenecksHtml = ($stressSum.Bottlenecks | ForEach-Object { "<li>$([System.Net.WebUtility]::HtmlEncode($_))</li>" }) -join "`n"

    $adaptBannerClass = if ($stressSum.ReductionsCount -eq 0 -and $stressSum.AvgLoadPct -ge 90) { "alert-ok" } else { "alert-warn" }
    $adaptBannerTitle = if ($stressSum.ReductionsCount -eq 0 -and $stressSum.AvgLoadPct -ge 90) {
        "Maquina segurou o estresse continuo ($Modo) com $($stressSum.AvgLoadPct)% de carga sem recuar!"
    } else {
        "Motor adaptativo reduziu a carga $($stressSum.ReductionsCount) vez(es) para manter a maquina no teto sustentavel ($($stressSum.AvgLoadPct)% medio, minimo $($stressSum.MinLoadPct)%)."
    }

    $pwrAlertHtml = if ($IsPowerSaver -or $NaBateria) {
        "<div class='alert-warn'><strong>Alerta de Energia:</strong> $([System.Net.WebUtility]::HtmlEncode($StatusBateria)) | Plano: <strong>$([System.Net.WebUtility]::HtmlEncode($PowerPlan))</strong>. Conecte na tomada em Alto Desempenho para o maximo real.</div>"
    } else { "" }

    $win7dAlertHtml = ""
    if ($WinHealth.Status -eq "CRITICO") {
        $win7dAlertHtml = "<div class='alert-crit'><strong>Alerta Critico Windows (Ultimos 7 Dias):</strong> $([System.Net.WebUtility]::HtmlEncode($WinHealth.Summary))</div>"
    } elseif ($WinHealth.Status -eq "ATENCAO") {
        $win7dAlertHtml = "<div class='alert-warn'><strong>Atencao Historico Windows (Ultimos 7 Dias):</strong> $([System.Net.WebUtility]::HtmlEncode($WinHealth.Summary))</div>"
    }

    $thermalAlertHtml = ""
    if ($ThermalSummary.AnySensorAvailable -and $ThermalSummary.PeakOverallC -ge 87.0) {
        $thermalAlertHtml = "<div class='alert-crit'><strong>Alerta Termico:</strong> Temperatura atingiu pico critico de <strong>$($ThermalSummary.PeakOverallC) &deg;C</strong> em <strong>$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakComponent))</strong> durante '$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakPhase))'. Verifique cooler, pasta termica e fluxo de ar.</div>"
    } elseif (-not $ThermalSummary.AnySensorAvailable -and -not $IsAdmin) {
        $thermalAlertHtml = "<div class='alert-warn'><strong>Sensores Termicos (Conta Padrao):</strong> O Windows bloqueou leitura direta de CPU/SSD sem Administrador. Execute pelo Launcher clicando em <strong>Elevar p/ Admin</strong> para gravar o pico completo em &deg;C.</div>"
    }

    function Fmt-TempCell([double]$v) { if ($v -ge 15.0) { return ("$(Fmt-Inv $v 1) &deg;C") } else { return "N/D" } }
    function Temp-Badge($v) {
        if ($v -lt 15.0) { return "<span class='badge' style='background:rgba(7,22,16,0.72);color:#89AE9A;'>N/D</span>" }
        if ($v -ge 87.0) { return "<span class='badge' style='background:rgba(248,113,113,0.16);color:#F87171;'>CRITICO</span>" }
        if ($v -ge 75.0) { return "<span class='badge' style='background:rgba(251,146,60,0.16);color:#FB923C;'>QUENTE</span>" }
        return "<span class='badge' style='background:rgba(52,211,153,0.14);color:#34D399;'>NORMAL</span>"
    }

    $svgChartTemp = ""
    $tSamples = $ThermalSummary.StressSamples
    $tCount = $tSamples.Count
    $hasStressTempPts = $false
    if ($tCount -ge 1) {
        $tempMinY = 20.0
        $tempMaxY = [Math]::Max(100.0, [Math]::Ceiling(($ThermalSummary.PeakOverallC + 5.0) / 10.0) * 10.0)
        $tMaxElapsed = if ($tSamples[$tCount - 1].ElapsedSec -gt 0) { [double]$tSamples[$tCount - 1].ElapsedSec } else { $maxElapsed }
        $ptsTCpu  = New-Object System.Collections.Generic.List[string]
        $ptsTGpu  = New-Object System.Collections.Generic.List[string]
        $ptsTSsd  = New-Object System.Collections.Generic.List[string]
        $ptsTAcpi = New-Object System.Collections.Generic.List[string]

        foreach ($ts in $tSamples) {
            $tx = Fmt-Inv ($padL + (($ts.ElapsedSec / [Math]::Max(1.0, $tMaxElapsed)) * $plotW)) 1
            if ($ts.CpuC -ge 15.0) {
                $cl = [Math]::Min($tempMaxY, [Math]::Max($tempMinY, $ts.CpuC))
                $ty = $padT + $plotH - ((($cl - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)
                $ptsTCpu.Add("$tx,$(Fmt-Inv $ty 1)")
            }
            if ($ts.GpuC -ge 15.0) {
                $cl = [Math]::Min($tempMaxY, [Math]::Max($tempMinY, $ts.GpuC))
                $ty = $padT + $plotH - ((($cl - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)
                $ptsTGpu.Add("$tx,$(Fmt-Inv $ty 1)")
            }
            if ($ts.SsdC -ge 15.0) {
                $cl = [Math]::Min($tempMaxY, [Math]::Max($tempMinY, $ts.SsdC))
                $ty = $padT + $plotH - ((($cl - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)
                $ptsTSsd.Add("$tx,$(Fmt-Inv $ty 1)")
            }
            if ($ts.AcpiC -ge 15.0) {
                $cl = [Math]::Min($tempMaxY, [Math]::Max($tempMinY, $ts.AcpiC))
                $ty = $padT + $plotH - ((($cl - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)
                $ptsTAcpi.Add("$tx,$(Fmt-Inv $ty 1)")
            }
        }
        $hasStressTempPts = ($ptsTCpu.Count -gt 0 -or $ptsTGpu.Count -gt 0 -or $ptsTSsd.Count -gt 0 -or $ptsTAcpi.Count -gt 0)
        if ($hasStressTempPts) {
            $y75 = Fmt-Inv ($padT + $plotH - (((75.0 - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)) 1
            $y90 = Fmt-Inv ($padT + $plotH - (((90.0 - $tempMinY) / ($tempMaxY - $tempMinY)) * $plotH)) 1
            $shapes = ""
            if ($ptsTCpu.Count -ge 2)  { $shapes += "<polyline fill='none' stroke='#F97316' stroke-width='2.4' points='$($ptsTCpu -join ' ')'/>" }
            elseif ($ptsTCpu.Count -eq 1) { $xy = $ptsTCpu[0].Split(','); $shapes += "<circle cx='$($xy[0])' cy='$($xy[1])' r='4.5' fill='#F97316'/>" }
            if ($ptsTGpu.Count -ge 2)  { $shapes += "<polyline fill='none' stroke='#5EEAD4' stroke-width='2.4' points='$($ptsTGpu -join ' ')'/>" }
            elseif ($ptsTGpu.Count -eq 1) { $xy = $ptsTGpu[0].Split(','); $shapes += "<circle cx='$($xy[0])' cy='$($xy[1])' r='4.5' fill='#5EEAD4'/>" }
            if ($ptsTSsd.Count -ge 2)  { $shapes += "<polyline fill='none' stroke='#E8C15A' stroke-width='2.0' points='$($ptsTSsd -join ' ')'/>" }
            elseif ($ptsTSsd.Count -eq 1) { $xy = $ptsTSsd[0].Split(','); $shapes += "<circle cx='$($xy[0])' cy='$($xy[1])' r='4.5' fill='#E8C15A'/>" }
            if ($ptsTAcpi.Count -ge 2) { $shapes += "<polyline fill='none' stroke='#E9F7D9' stroke-width='1.8' stroke-dasharray='5,3' points='$($ptsTAcpi -join ' ')'/>" }
            elseif ($ptsTAcpi.Count -eq 1) { $xy = $ptsTAcpi[0].Split(','); $shapes += "<circle cx='$($xy[0])' cy='$($xy[1])' r='4.5' fill='#E9F7D9'/>" }

            $svgChartTemp = @"
<div class="legend" style="margin-top:14px;">
  <span class="dot" style="background:#F97316;"></span><strong>CPU (&deg;C)</strong> &nbsp;&nbsp;
  <span class="dot" style="background:#5EEAD4;"></span><strong>GPU (&deg;C)</strong> &nbsp;&nbsp;
  <span class="dot" style="background:#E8C15A;"></span><strong>SSD / NVMe (&deg;C)</strong> &nbsp;&nbsp;
  <span class="dot" style="background:#E9F7D9;"></span><strong>Placa-Mae / ACPI (&deg;C)</strong>
</div>
<svg viewBox="0 0 960 220" style="width:100%;height:auto;background:rgba(7,22,16,0.78);border-radius:10px;border:1px solid rgba(62,107,85,0.45);">
  <line x1="44" y1="16" x2="44" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$yBot" x2="$xEnd" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$y75" x2="$xEnd" y2="$y75" stroke="#FB923C" stroke-dasharray="4,4" stroke-width="1"/>
  <line x1="44" y1="$y90" x2="$xEnd" y2="$y90" stroke="#F87171" stroke-dasharray="5,4" stroke-width="1"/>
  <text x="4" y="22" font-size="11" fill="#89AE9A">$(Fmt-Inv $tempMaxY 0)&deg;C</text>
  <text x="6" y="$y90" font-size="11" fill="#F87171">90&deg;C</text>
  <text x="6" y="$y75" font-size="11" fill="#FB923C">75&deg;C</text>
  <text x="6" y="$yBot" font-size="11" fill="#89AE9A">$(Fmt-Inv $tempMinY 0)&deg;C</text>
  <text x="46" y="210" font-size="11" fill="#89AE9A">0s</text>
  <text x="895" y="210" font-size="11" fill="#89AE9A">$(Fmt-Inv $tMaxElapsed 0)s</text>
  $shapes
</svg>
"@
        }
    }
    if (-not $hasStressTempPts) {
        $svgChartTemp = "<div style='margin-top:12px;padding:12px 14px;background:rgba(7,22,16,0.74);border:1px solid rgba(62,107,85,0.45);border-radius:10px;color:#89AE9A;font-size:12.5px;'>Curva continua em &deg;C indisponivel durante o estresse nesta sessao ($([System.Net.WebUtility]::HtmlEncode($ThermalSummary.LhmNotes))). Execute como <strong>Administrador</strong> para liberar telemetria continua via LibreHardwareMonitor.</div>"
    }

    $thermStatusHex = Get-LightSafeHex $ThermalSummary.StatusColor
    $thermStBg = if ($ThermalSummary.Status -eq "CRITICO") { "rgba(248,113,113,0.16)" } elseif ($ThermalSummary.Status -eq "QUENTE") { "rgba(251,146,60,0.16)" } elseif ($ThermalSummary.Status -eq "NORMAL") { "rgba(52,211,153,0.14)" } else { "rgba(7,22,16,0.72)" }
    $physExtraTxt = ""
    if ($ThermalSummary.MaxFanRpm -gt 0 -or $ThermalSummary.MaxCpuWatts -ge 0 -or $ThermalSummary.LastClockMhz -gt 0) {
        $fanTxt = if ($ThermalSummary.MaxFanRpm -gt 0) { "Ventoinha Max: <strong>$($ThermalSummary.MaxFanRpm) RPM</strong>" } else { "Ventoinha: N/D" }
        $wTxt   = if ($ThermalSummary.MaxCpuWatts -ge 0) { "Consumo CPU Max: <strong>$($ThermalSummary.MaxCpuWatts) W</strong>" } else { "Consumo TDP: N/D" }
        $cTxt   = if ($ThermalSummary.LastClockMhz -gt 0) { "Clock Medido: <strong>$(Fmt-Inv ($ThermalSummary.LastClockMhz / 1000.0) 2) GHz</strong>" } else { "" }
        $physExtraTxt = "<br>$fanTxt &nbsp;|&nbsp; $wTxt $(if($cTxt){"&nbsp;|&nbsp; $cTxt"})"
    }
    $thermalHtml = @"
  <div class="card">
    <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;border-bottom:1px solid rgba(62,107,85,0.44);padding-bottom:9px;margin-bottom:12px;">
      <h2 style="margin:0;border:none;padding:0;">Monitoramento Termico, RPM &amp; Consumo Fisico (&deg;C)</h2>
      <span class="badge" style="background:$thermStBg;color:$thermStatusHex;">$($ThermalSummary.Status)</span>
    </div>
    <p style="margin:0 0 12px 0;font-size:13px;color:#CCE3BA;line-height:1.55;">
      <strong>Pico Geral Medido:</strong> <span style="color:$thermStatusHex;font-weight:700;">$(if ($ThermalSummary.AnySensorAvailable) { "$(Fmt-Inv $ThermalSummary.PeakOverallC 1) &deg;C ($($ThermalSummary.PeakComponent) em '$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakPhase))')" } else { $ThermalSummary.Status })</span>
      &nbsp;|&nbsp; <strong>Fontes ativas:</strong> $([System.Net.WebUtility]::HtmlEncode($ThermalSummary.SourcesLabel))$physExtraTxt
    </p>
    <table>
      <thead><tr><th>Componente</th><th>Inicio (&deg;C)</th><th>Media (&deg;C)</th><th>Pico Maximo (&deg;C)</th><th>Fase do Pico</th><th>Avaliacao</th></tr></thead>
      <tbody>
        <tr><td><strong>Processador (CPU)</strong></td><td>$(Fmt-TempCell $ThermalSummary.StartCpuC)</td><td>$(Fmt-TempCell $ThermalSummary.AvgCpuC)</td><td><strong>$(Fmt-TempCell $ThermalSummary.PeakCpuC)</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakCpuPhase))</td><td>$(Temp-Badge $ThermalSummary.PeakCpuC)</td></tr>
        <tr><td><strong>Placa de Video (GPU)</strong></td><td>$(Fmt-TempCell $ThermalSummary.StartGpuC)</td><td>$(Fmt-TempCell $ThermalSummary.AvgGpuC)</td><td><strong>$(Fmt-TempCell $ThermalSummary.PeakGpuC)</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakGpuPhase))</td><td>$(Temp-Badge $ThermalSummary.PeakGpuC)</td></tr>
        <tr><td><strong>Armazenamento (SSD / NVMe)</strong></td><td>$(Fmt-TempCell $ThermalSummary.StartSsdC)</td><td>$(Fmt-TempCell $ThermalSummary.AvgSsdC)</td><td><strong>$(Fmt-TempCell $ThermalSummary.PeakSsdC)</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakSsdPhase))</td><td>$(Temp-Badge $ThermalSummary.PeakSsdC)</td></tr>
        <tr><td><strong>Placa-Mae / Zona ACPI</strong></td><td>$(Fmt-TempCell $ThermalSummary.StartAcpiC)</td><td>$(Fmt-TempCell $ThermalSummary.AvgAcpiC)</td><td><strong>$(Fmt-TempCell $ThermalSummary.PeakAcpiC)</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($ThermalSummary.PeakAcpiPhase))</td><td>$(Temp-Badge $ThermalSummary.PeakAcpiC)</td></tr>
      </tbody>
    </table>
    $svgChartTemp
  </div>
"@

    $win7dStatusHex = Get-LightSafeHex $WinHealth.StatusColor
    $win7dStatusBg = if ($WinHealth.Status -eq "CRITICO") { "rgba(248,113,113,0.16)" } elseif ($WinHealth.Status -eq "ATENCAO") { "rgba(251,146,60,0.16)" } else { "rgba(52,211,153,0.14)" }
    $win7dTopAppsTxt = if ($WinHealth.TopCrashingApps.Count -gt 0) { $WinHealth.TopCrashingApps -join ", " } else { "Nenhum" }
    $win7dEventsRowsHtml = ""
    foreach ($we in $WinHealth.RecentEvents) {
        $weCor = Get-LightSafeHex $we.Cor
        $weBg = if ($weCor -eq "#F87171") { "rgba(248,113,113,0.16)" } elseif ($weCor -eq "#FB923C") { "rgba(251,146,60,0.16)" } else { "rgba(62,107,85,0.28)" }
        $win7dEventsRowsHtml += @"
        <tr>
          <td style="white-space:nowrap;">$([System.Net.WebUtility]::HtmlEncode($we.Timestamp))</td>
          <td><span class="badge" style="background:$weBg;color:$weCor;font-size:11px;">$([System.Net.WebUtility]::HtmlEncode($we.Categoria))</span></td>
          <td style="white-space:nowrap;">ID $($we.EventId)<br><span style="font-size:11px;color:#89AE9A;">$([System.Net.WebUtility]::HtmlEncode($we.Provider))</span></td>
          <td style="font-size:12.5px;color:#CCE3BA;">$([System.Net.WebUtility]::HtmlEncode($we.Mensagem))</td>
        </tr>
"@
    }
    if ([string]::IsNullOrEmpty($win7dEventsRowsHtml)) {
        $win7dEventsRowsHtml = "<tr><td colspan='4' style='color:#34D399;font-weight:600;'>Nenhum desligamento inesperado, BSOD, evento termico, erro de disco ou falha grave registrado nos ultimos 7 dias.</td></tr>"
    }

    $win7dHtml = @"
  <div class="card">
    <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;border-bottom:1px solid rgba(62,107,85,0.44);padding-bottom:9px;margin-bottom:12px;">
      <h2 style="margin:0;border:none;padding:0;">Auditoria de Estabilidade do Windows (Ultimos 7 Dias)</h2>
      <span class="badge" style="background:$win7dStatusBg;color:$win7dStatusHex;">$($WinHealth.Status)</span>
    </div>
    <p style="margin:0 0 12px 0;font-size:13px;color:#CCE3BA;">
      $([System.Net.WebUtility]::HtmlEncode($WinHealth.Summary))
      <span style="color:#89AE9A;"> | Reinicios normais (User32 1074): <strong>$($WinHealth.NormalShutdowns7d)</strong> | Minidumps (7d): <strong>$($WinHealth.MinidumpCount7d)</strong> | Top apps c/ falha: <strong>$([System.Net.WebUtility]::HtmlEncode($win7dTopAppsTxt))</strong></span>
    </p>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(145px,1fr));margin-bottom:14px;">
      <div class="uso-item"><div class="kv-title">Deslig. Inesperados</div><div class="kv-val" style="color:$(if($WinHealth.UnexpectedShutdowns -gt 0){'#F87171'}else{'#34D399'});">$($WinHealth.UnexpectedShutdowns)</div><div class="kv-sub">KP 41: $($WinHealth.KernelPower41Count) | 6008: $($WinHealth.EventLog6008Count)</div></div>
      <div class="uso-item"><div class="kv-title">Telas Azuis (BSOD)</div><div class="kv-val" style="color:$(if($WinHealth.BsodCount -gt 0){'#F87171'}else{'#34D399'});">$($WinHealth.BsodCount)</div><div class="kv-sub">BugCheck 1001: $($WinHealth.Bugcheck1001Count) | .dmp: $($WinHealth.MinidumpCount7d)</div></div>
      <div class="uso-item"><div class="kv-title">Erros HW (WHEA)</div><div class="kv-val" style="color:$(if($WinHealth.WheaErrors -gt 0){'#F87171'}else{'#34D399'});">$($WinHealth.WheaErrors)</div><div class="kv-sub">CPU/RAM/PCIe (17/18/19/47)</div></div>
      <div class="uso-item"><div class="kv-title">Deslig. Termico</div><div class="kv-val" style="color:$(if($WinHealth.ThermalShutdowns -gt 0){'#F87171'}else{'#34D399'});">$($WinHealth.ThermalShutdowns)</div><div class="kv-sub">ACPI IDs 86 / 87 / 125</div></div>
      <div class="uso-item"><div class="kv-title">Erros Disco / NTFS</div><div class="kv-val" style="color:$(if($WinHealth.DiskErrors -gt 0){'#FB923C'}else{'#34D399'});">$($WinHealth.DiskErrors)</div><div class="kv-sub">IDs 7/11/51/55/129/153</div></div>
      <div class="uso-item"><div class="kv-title">Reset Video (TDR)</div><div class="kv-val" style="color:$(if($WinHealth.GpuTdrCount -gt 0){'#FB923C'}else{'#34D399'});">$($WinHealth.GpuTdrCount)</div><div class="kv-sub">Display ID 4101</div></div>
      <div class="uso-item"><div class="kv-title">Crashes / Hangs Apps</div><div class="kv-val" style="color:$(if($WinHealth.AppCrashes -ge 5){'#FB923C'}else{'#34D399'});">$($WinHealth.AppCrashes)</div><div class="kv-sub">App Error/Hang 1000/1002</div></div>
    </div>
    <div style="max-height:290px;overflow-y:auto;border:1px solid rgba(62,107,85,0.45);border-radius:10px;background:rgba(7,22,16,0.70);">
      <table>
        <thead><tr><th>Data / Hora</th><th>Categoria</th><th>Evento / Origem</th><th>Resumo Registrado pelo Windows</th></tr></thead>
        <tbody>$win7dEventsRowsHtml</tbody>
      </table>
    </div>
  </div>
"@

    $gpu3dSummaryTxt = if ($gpu3dRes.Success) {
        "Max fluido $($gpu3dRes.MaxFluidTriangles) tris | Pico $($gpu3dRes.PeakTriangles) tris @ $($gpu3dRes.AvgFpsAtPeak) FPS (Frame min $($gpu3dRes.MinFrameTimeMs) ms)"
    } else {
        $gpu3dRes.Notes
    }

    $svgChart3 = ""
    $furHtml = ""
    if ($furRes.Success -or $officialFurRes.Executed) {
        if ($furRes.Success -and $furRes.Samples.Count -ge 1) {
            $furSmps = $furRes.Samples
            $fnPts = $furSmps.Count
            $fMaxSec = [Math]::Max(1.0, [double]$furSmps[$fnPts - 1].ElapsedSec)
            $fMaxFps = 60.0
            foreach ($fs in $furSmps) { if ($fs.Fps -gt $fMaxFps) { $fMaxFps = [double]$fs.Fps } }
            $fMaxFps = [Math]::Ceiling($fMaxFps / 10.0) * 10.0
            $ptsFurFps = New-Object System.Collections.Generic.List[string]
            $ptsFurLvl = New-Object System.Collections.Generic.List[string]
            for ($i = 0; $i -lt $fnPts; $i++) {
                $fs = $furSmps[$i]
                $fx = $padL + (($fs.ElapsedSec / $fMaxSec) * $plotW)
                $fyFps = $padT + $plotH - (($fs.Fps / $fMaxFps) * $plotH)
                $fyLvl = $padT + $plotH - (($fs.ShaderLevel / 10.0) * $plotH)
                $fxStr = Fmt-Inv $fx 1
                $ptsFurFps.Add("$fxStr,$(Fmt-Inv $fyFps 1)")
                $ptsFurLvl.Add("$fxStr,$(Fmt-Inv $fyLvl 1)")
            }
            $svgChart3 = @"
<svg viewBox="0 0 960 220" style="width:100%;height:auto;background:rgba(7,22,16,0.78);border-radius:10px;border:1px solid rgba(62,107,85,0.45);">
  <line x1="44" y1="16" x2="44" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$yBot" x2="$xEnd" y2="$yBot" stroke="#89AE9A" stroke-width="1"/>
  <line x1="44" y1="$y50" x2="$xEnd" y2="$y50" stroke="rgba(62,107,85,0.45)" stroke-dasharray="4,4" stroke-width="1"/>
  <text x="4" y="22" font-size="11" fill="#89AE9A">$(Fmt-Inv $fMaxFps 0) FPS</text>
  <text x="6" y="$y50" font-size="11" fill="#89AE9A">$(Fmt-Inv ($fMaxFps/2) 0)</text>
  <text x="20" y="$yBot" font-size="11" fill="#89AE9A">0</text>
  <text x="46" y="210" font-size="11" fill="#89AE9A">0s</text>
  <text x="895" y="210" font-size="11" fill="#89AE9A">$(Fmt-Inv $fMaxSec 0)s</text>
  <polyline fill="none" stroke="#E8C15A" stroke-width="2.5" points="$($ptsFurFps -join ' ')"/>
  <polyline fill="none" stroke="#5EEAD4" stroke-width="2" stroke-dasharray="5,3" points="$($ptsFurLvl -join ' ')"/>
</svg>
"@
        }
        $furChartLegend = if ($svgChart3) {
            "<div class='legend'><span class='dot' style='background:#E8C15A;'></span><strong>FPS OpenGL Real</strong> &nbsp;&nbsp;<span class='dot' style='background:#5EEAD4;'></span><strong>Nivel Adaptativo do Shader (1..10)</strong></div>$svgChart3"
        } else { "" }
        $furHtml = @"
  <div class="card">
    <h2>FurMark 2 Oficial &amp; FurBench OpenGL — Estresse Grafico GPU</h2>
    <p style="margin:0 0 10px 0;font-size:13.5px;color:#CCE3BA;line-height:1.6;">
      <strong>FurMark 2 Oficial (Geeks3D):</strong> $([System.Net.WebUtility]::HtmlEncode($officialFurRes.Summary))<br>
      $(if ($furRes.Success) { "<strong>FurBench Embutido:</strong> $([System.Net.WebUtility]::HtmlEncode($furRes.Renderer)) ($($furRes.Width)x$($furRes.Height)) | Score: <strong>$($furRes.FurScore) pts</strong> | Media: <strong>$($furRes.AvgFps) FPS</strong> (Min $($furRes.MinFps) / 1% Low $($furRes.P1LowFps) / Max $($furRes.MaxFps)) | Shader Max: Nv $($furRes.MaxLevel)/10 | Estab. Termica: $($furRes.GpuThermalStabilityPct)%" } else { "<strong>FurBench Embutido:</strong> $([System.Net.WebUtility]::HtmlEncode($furRes.Notes))" })
    </p>
    $furChartLegend
  </div>
"@
    }

    $cleanupRowsHtml = ""
    foreach ($cat in $CleanupSummary.Categories) {
        $catMb = [Math]::Round($cat.BytesFreed / 1MB, 2)
        $cleanupRowsHtml += "<tr><td>$([System.Net.WebUtility]::HtmlEncode($cat.Name))</td><td>$($cat.FilesRemoved)</td><td>$catMb MB</td><td>$($cat.SkippedLocked)</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($cleanupRowsHtml)) {
        $cleanupRowsHtml = "<tr><td colspan='4'>Limpeza nao executada nesta rodada ($CleanupStatusNote).</td></tr>"
    }

    $cleanupUsersHtml = ""
    foreach ($up in $CleanupSummary.UserProfiles) {
        $uBadgeBg = if (-not $up.AccessGranted) { "rgba(251,146,60,0.16)" } elseif ($up.IsCurrentUser) { "rgba(94,234,212,0.14)" } else { "rgba(52,211,153,0.14)" }
        $uBadgeCor = if (-not $up.AccessGranted) { "#FB923C" } elseif ($up.IsCurrentUser) { "#5EEAD4" } else { "#34D399" }
        $uStLbl = if (-not $up.AccessGranted) { "ACESSO NEGADO (SEM ADMIN)" } elseif ($up.IsCurrentUser) { "ATUAL (LIMPO)" } else { "OUTRO PERFIL (LIMPO)" }
        $cleanupUsersHtml += "<tr><td><strong>$([System.Net.WebUtility]::HtmlEncode($up.UserName))</strong></td><td><span class='badge' style='background:$uBadgeBg;color:$uBadgeCor;'>$uStLbl</span></td><td>$([System.Net.WebUtility]::HtmlEncode($up.StatusNote))</td><td>$($up.FilesRemoved)</td><td>$($up.MBFreed) MB</td><td>$($up.SkippedLocked)</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($cleanupUsersHtml)) {
        $cleanupUsersHtml = "<tr><td colspan='6'>Nenhum perfil de usuario verificado nesta rodada ($CleanupStatusNote).</td></tr>"
    }
    $cleanupDeniedBanner = if ($CleanupSummary.ProfilesDenied -gt 0) {
        "<div class='alert-warn' style='margin:10px 0 12px 0;'><strong>Perfis Bloqueados Sem Privilegio Admin:</strong> $($CleanupSummary.ProfilesDenied) perfil(is) de outro usuario nao puderam ser acessados nesta conta padrao. Clique em <strong>Elevar p/ Admin</strong> no Launcher ou execute como Administrador para limpar todos os perfis de <code>C:\Users\*</code>.</div>"
    } else { "" }

    $kitHtml = ""
    if ($hasKitFiles) {
        $kitHtml = @"
  <div class="card">
    <h2>Cargas Reais com Arquivos do Kit (Origem: $([System.Net.WebUtility]::HtmlEncode($OrigemKit)))</h2>
    <table>
      <thead><tr><th>Arquivo / Tarefa</th><th>Volume Processado</th><th>Tempo</th><th>Velocidade</th></tr></thead>
      <tbody>
        <tr><td>CSV Vendas (Parse + Agregacao UF)</td><td>$($kitBench.CsvLines) linhas</td><td>$($kitBench.CsvSeconds) s</td><td>$($kitBench.CsvMBs) MB/s</td></tr>
        <tr><td>JSONL Logs (Scan + Busca HTTP 500)</td><td>$($kitBench.JsonlLines) linhas ($($kitBench.JsonlErrors500) erros)</td><td>$($kitBench.JsonlSeconds) s</td><td>$($kitBench.JsonlMBs) MB/s</td></tr>
        <tr><td>ZIP Projeto Dev (Extracao em C:)</td><td>$($kitBench.ZipEntries) arquivos</td><td>$($kitBench.ZipExtractSeconds) s (limpeza $($kitBench.ZipCleanSeconds) s)</td><td>Compressao 128MB: $($kitBench.ZipCompressMBs) MB/s</td></tr>
        <tr><td>Video 4K 60fps (Streaming + SHA-256)</td><td>$($kitBench.VideoSizeMB) MB</td><td>$($kitBench.VideoReadSeconds) s</td><td>$($kitBench.VideoReadMBs) MB/s</td></tr>
        <tr><td>Imagem TIFF 96MP (Streaming + SHA-256)</td><td>$($kitBench.TifSizeMB) MB</td><td>$($kitBench.TifReadSeconds) s</td><td>$($kitBench.TifReadMBs) MB/s</td></tr>
      </tbody>
    </table>
  </div>
"@
    }

    $diskHealthRowsHtml = ""
    foreach ($dd in $StorageBat.DiskDetails) {
        $lifeStr = if ($dd.VidaUtilPct -ge 0) { "$($dd.VidaUtilPct)% restante" } else { "N/D (sem Admin)" }
        $hrsStr  = if ($dd.HorasLigado -ge 0) { "$($dd.HorasLigado) h" } else { "N/D" }
        $tmpStr  = if ($dd.TempC -ge 15.0) { "$(Fmt-Inv $dd.TempC 1) &deg;C" } else { "N/D" }
        $diskHealthRowsHtml += "<tr><td><strong>$([System.Net.WebUtility]::HtmlEncode($dd.Nome))</strong><br><span style='font-size:12px;color:#89AE9A;'>$($dd.Barramento) | $($dd.TamanhoGB) GB | $($dd.GravadoInfo)</span></td><td>$($dd.HealthWin)</td><td><strong>$lifeStr</strong></td><td>$($dd.ErrosSMART)</td><td>$hrsStr</td><td>$tmpStr</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($diskHealthRowsHtml)) {
        $diskHealthRowsHtml = "<tr><td colspan='6'>Informacoes fisicas SMART indisponiveis.</td></tr>"
    }
    $ssdStatusHex = Get-LightSafeHex $StorageBat.DiskHealthColor
    $batStatusHex = Get-LightSafeHex $StorageBat.BatteryColor
    $ssdBadgeBg = if ($StorageBat.DiskHealthStatus -eq "CRITICO") { "rgba(248,113,113,0.16)" } elseif ($StorageBat.DiskHealthStatus -eq "ATENCAO") { "rgba(251,146,60,0.16)" } else { "rgba(52,211,153,0.14)" }
    $batBoxHtml = if ($StorageBat.HasBattery) {
        $batLifeStr = if ($StorageBat.BatteryHealthPct -ge 0) { "$(Fmt-Inv $StorageBat.BatteryHealthPct 1)%" } else { "N/D" }
        $cycStr = if ($StorageBat.BatteryCycles -ge 0) { "$($StorageBat.BatteryCycles)" } else { "N/D" }
        "<div style='margin-top:12px;padding:12px 14px;background:rgba(7,22,16,0.74);border:1px solid rgba(62,107,85,0.45);border-radius:10px;'><strong>Saude da Bateria (Notebook):</strong> <span class='badge' style='background:rgba(52,211,153,0.14);color:$batStatusHex;'>$($StorageBat.BatteryStatus) ($batLifeStr)</span> &nbsp;|&nbsp; Ciclos: <strong>$cycStr</strong> &nbsp;|&nbsp; Capacidade Atual/Fabrica: <strong>$($StorageBat.BatteryFullMwh) / $($StorageBat.BatteryDesignMwh) mWh</strong></div>"
    } else {
        "<div style='margin-top:12px;padding:10px 14px;background:rgba(7,22,16,0.74);border:1px solid rgba(62,107,85,0.45);border-radius:10px;color:#89AE9A;font-size:12.5px;'><strong>Alimentacao / Bateria:</strong> Estacao Desktop em alimentacao AC direta (sem bateria interna).</div>"
    }
    $storageBatHtml = @"
  <div class="card">
    <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;border-bottom:1px solid rgba(62,107,85,0.44);padding-bottom:9px;margin-bottom:12px;">
      <h2 style="margin:0;border:none;padding:0;">Saude do Armazenamento (SMART) &amp; Bateria</h2>
      <span class="badge" style="background:$ssdBadgeBg;color:$ssdStatusHex;">$($StorageBat.DiskHealthStatus)</span>
    </div>
    <table>
      <thead><tr><th>Unidade Fisica</th><th>Status Windows</th><th>Vida Util SSD</th><th>Erros SMART</th><th>Horas Uso</th><th>Temp Atual</th></tr></thead>
      <tbody>$diskHealthRowsHtml</tbody>
    </table>
    $batBoxHtml
  </div>
"@

    $camTxt = if ($Compliance.CamerasCount -gt 0) { "$($Compliance.CamerasCount) ativa(s): " + (($Compliance.CamerasList | Select-Object -First 2) -join ", ") } else { "Nenhuma detectada" }
    $audTxt = if ($Compliance.AudioCount -gt 0) { "$($Compliance.AudioCount) dispositivo(s): " + (($Compliance.AudioList | Select-Object -First 3) -join ", ") } else { "Nenhum detectado" }
    $gwTxt  = if ($DeepInv.GwPingAvgMs -ge 0) { "GW $($DeepInv.GatewayIp): $($DeepInv.GwPingAvgMs)ms (Jit $($DeepInv.GwJitterMs)ms / Perda $($DeepInv.GwLossPct)%)" } elseif ($Compliance.GatewayLatencyMs -ge 0) { "Gateway $($Compliance.GatewayIp): $($Compliance.GatewayLatencyMs) ms ($($Compliance.GatewayLossPct)% perda)" } else { "Gateway local nao respondeu / offline" }
    $ramChColor = if ($Compliance.RamSingleAlert) { "#FB923C" } else { "#34D399" }
    $netLinkColor = if ($Compliance.NetSlowAlert) { "#F87171" } else { "#34D399" }
    $complianceHtml = @"
  <div class="card">
    <h2>Auditoria de Conformidade Corporativa, Rede &amp; Perifericos</h2>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(220px,1fr));margin-bottom:0;">
      <div class="uso-item"><div class="kv-title">Canal da Memoria RAM</div><div class="kv-val" style="color:$ramChColor;font-size:14.5px;">$([System.Net.WebUtility]::HtmlEncode($Compliance.RamChannelStatus))</div><div class="kv-sub">$([System.Net.WebUtility]::HtmlEncode($RamDetails))</div></div>
      <div class="uso-item"><div class="kv-title">Seguranca Hardware (TPM / Boot)</div><div class="kv-val" style="font-size:14.5px;">TPM: $([System.Net.WebUtility]::HtmlEncode($Compliance.TpmStatus))</div><div class="kv-sub">Secure Boot: <strong>$([System.Net.WebUtility]::HtmlEncode($Compliance.SecureBootStatus))</strong> | BitLocker C: <strong>$([System.Net.WebUtility]::HtmlEncode($Compliance.BitLockerStatus))</strong></div></div>
      <div class="uso-item"><div class="kv-title">Protecao &amp; Licenca Windows</div><div class="kv-val" style="color:$(if($Compliance.AvProtected){'#34D399'}else{'#F87171'});font-size:14.5px;">$([System.Net.WebUtility]::HtmlEncode($Compliance.AvSummary))</div><div class="kv-sub">Windows: $([System.Net.WebUtility]::HtmlEncode($Compliance.WinActivationStatus))</div></div>
      <div class="uso-item"><div class="kv-title">Link de Rede &amp; Latencia</div><div class="kv-val" style="color:$netLinkColor;font-size:14.5px;">$([System.Net.WebUtility]::HtmlEncode($Compliance.NetLinkSummary))</div><div class="kv-sub">$([System.Net.WebUtility]::HtmlEncode($gwTxt))</div></div>
      <div class="uso-item"><div class="kv-title">Perifericos Home Office / Teams</div><div class="kv-val" style="font-size:14.5px;">Cam: $($Compliance.CamerasCount) | Audio: $($Compliance.AudioCount)</div><div class="kv-sub">$([System.Net.WebUtility]::HtmlEncode($camTxt))<br>$([System.Net.WebUtility]::HtmlEncode($audTxt))</div></div>
    </div>
  </div>
"@

    # Blocos: Inventario Profundo (GLPI/EDID/RAM Slots) + Rede/Wi-Fi + Bancada Perifericos
    $ramSlotRowsHtml = ""
    foreach ($rs in $DeepInv.RamSlots) {
        $occBadge = if ($rs.Occupied) { "<span class='badge' style='background:rgba(52,211,153,0.14);color:#34D399;'>OCUPADO</span>" } else { "<span class='badge' style='background:rgba(232,193,90,0.16);color:#E8C15A;'>LIVRE (UPGRADE)</span>" }
        $capCell = if ($rs.Occupied) { "$($rs.CapacityGB) GB $($rs.Type) @ $($rs.SpeedMhz) MHz" } else { "Slot Vazio" }
        $ramSlotRowsHtml += "<tr><td><strong>$([System.Net.WebUtility]::HtmlEncode($rs.Locator))</strong></td><td>$occBadge</td><td>$capCell</td><td>$([System.Net.WebUtility]::HtmlEncode($rs.Manufacturer))</td><td style='font-family:Consolas,monospace;font-size:12px;'>$([System.Net.WebUtility]::HtmlEncode($rs.PartNumber))</td><td style='font-family:Consolas,monospace;font-size:12px;'>$([System.Net.WebUtility]::HtmlEncode($rs.SerialNumber))</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($ramSlotRowsHtml)) {
        $ramSlotRowsHtml = "<tr><td colspan='6'>Informacoes detalhadas de slots SMBIOS indisponiveis.</td></tr>"
    }

    $monRowsHtml = ""
    foreach ($mn in $DeepInv.Monitors) {
        $monRowsHtml += "<tr><td><strong>$([System.Net.WebUtility]::HtmlEncode($mn.Manufacturer))</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($mn.Model))</td><td style='font-family:Consolas,monospace;'>$([System.Net.WebUtility]::HtmlEncode($mn.SerialNumber))</td><td style='font-family:Consolas,monospace;'>$([System.Net.WebUtility]::HtmlEncode($mn.Resolution))</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($monRowsHtml)) {
        $monRowsHtml = "<tr><td colspan='4'>Nenhum monitor EDID detectado localmente.</td></tr>"
    }

    $pnpErrTxt = if ($DeepInv.PnpErrors.Count -gt 0) {
        "<div class='alert-warn' style='margin-top:10px;margin-bottom:0;'><strong>Dispositivos com Erro no Gerenciador ($($DeepInv.PnpErrors.Count)):</strong> " + ((@($DeepInv.PnpErrors | ForEach-Object { "$($_.Name) (Cod $($_.ErrorCode))" })) -join "; ") + "</div>"
    } else {
        "<div class='alert-ok' style='margin-top:10px;margin-bottom:0;'><strong>Gerenciador de Dispositivos:</strong> 0 dispositivos com codigo de erro (<code>ConfigManagerErrorCode != 0</code>).</div>"
    }

    $deepInventoryHtml = @"
  <div class="card">
    <h2>Inventario Profundo (TI / GLPI), Firmware BIOS e Planejamento de Upgrade</h2>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(220px,1fr));margin-bottom:12px;">
      <div class="uso-item"><div class="kv-title">Equipamento</div><div class="kv-val" style="font-size:14.5px;">$([System.Net.WebUtility]::HtmlEncode($DeepInv.Vendor)) · $([System.Net.WebUtility]::HtmlEncode($DeepInv.Model))</div><div class="kv-sub">Placa-Mae: $([System.Net.WebUtility]::HtmlEncode($DeepInv.BoardName))</div></div>
      <div class="uso-item"><div class="kv-title">Service Tag / Numero de Serie</div><div class="kv-val" style="font-size:15px;color:#E8C15A;font-family:Consolas,monospace;">$([System.Net.WebUtility]::HtmlEncode($DeepInv.ServiceTag))</div><div class="kv-sub">UUID: $([System.Net.WebUtility]::HtmlEncode($DeepInv.UUID))</div></div>
      <div class="uso-item"><div class="kv-title">Versao e Data da BIOS</div><div class="kv-val" style="font-size:14.5px;color:$(if($DeepInv.BiosOutdated){'#FB923C'}else{'#34D399'});">$([System.Net.WebUtility]::HtmlEncode($DeepInv.BiosVersion)) ($([System.Net.WebUtility]::HtmlEncode($DeepInv.BiosDate)))</div><div class="kv-sub">Idade estimada: $($DeepInv.BiosAgeYears) ano(s)</div></div>
      <div class="uso-item"><div class="kv-title">Capacidade &amp; Slots de RAM</div><div class="kv-val" style="font-size:14.5px;">$($DeepInv.RamInstalledGB) GB instalados ($($DeepInv.RamOccupiedSlots)/$($DeepInv.RamTotalSlots) slots)</div><div class="kv-sub">Livres: <strong>$($DeepInv.RamFreeSlots)</strong> | Max Placa: $($DeepInv.RamMaxCapGB) GB</div></div>
    </div>
    <h3 style="font-size:12px;color:#89AE9A;margin:10px 0 6px 0;font-family:Consolas,monospace;text-transform:uppercase;">Mapa Slot-a-Slot de Memoria RAM</h3>
    <table>
      <thead><tr><th>Slot</th><th>Estado</th><th>Modulo</th><th>Fabricante JEDEC</th><th>Part Number</th><th>Serial</th></tr></thead>
      <tbody>$ramSlotRowsHtml</tbody>
    </table>
    <h3 style="font-size:12px;color:#89AE9A;margin:14px 0 6px 0;font-family:Consolas,monospace;text-transform:uppercase;">Monitores Conectados (Leitura Direta EDID)</h3>
    <table>
      <thead><tr><th>Fabricante</th><th>Modelo</th><th>Serial EDID</th><th>Resolucao Atual</th></tr></thead>
      <tbody>$monRowsHtml</tbody>
    </table>
    $pnpErrTxt
  </div>
"@

    $deepNetworkBenchHtml = @"
  <div class="card">
    <h2>Auditoria Avancada de Rede, Wi-Fi, Qualidade ICMP &amp; Bancada de Perifericos</h2>
    <div class="grid" style="grid-template-columns:repeat(auto-fit,minmax(220px,1fr));margin-bottom:0;">
      <div class="uso-item"><div class="kv-title">MAC Address &amp; IP Principal</div><div class="kv-val" style="font-size:14.5px;font-family:Consolas,monospace;color:#E8C15A;">$([System.Net.WebUtility]::HtmlEncode($DeepInv.MacPrincipal))</div><div class="kv-sub">IPv4: $([System.Net.WebUtility]::HtmlEncode($DeepInv.Ipv4Principal)) | DNS: $([System.Net.WebUtility]::HtmlEncode($DeepInv.DnsPrincipal))</div></div>
      <div class="uso-item"><div class="kv-title">VPN Corporativa &amp; Proxy</div><div class="kv-val" style="font-size:14px;">$([System.Net.WebUtility]::HtmlEncode($DeepInv.VpnResumo))</div><div class="kv-sub">Proxy: $([System.Net.WebUtility]::HtmlEncode($DeepInv.ProxySummary))</div></div>
      <div class="uso-item"><div class="kv-title">Auditoria Wi-Fi</div><div class="kv-val" style="font-size:14px;color:$(if($DeepInv.WifiBandAlert){'#FB923C'}else{'#E9F7D9'});">$([System.Net.WebUtility]::HtmlEncode($DeepInv.WifiResumo))</div><div class="kv-sub">$(if($DeepInv.WifiBandAlert){'Alerta: operando em 2,4 GHz — priorize 5 GHz'}else{'Diagnostico de banda/sinal sem fio'})</div></div>
      <div class="uso-item"><div class="kv-title">Qualidade Externa ($($DeepInv.ExtTarget)) &amp; DNS</div><div class="kv-val" style="font-size:14.5px;color:$(if($DeepInv.ExtLossPct -gt 0){'#FB923C'}else{'#34D399'});">$(if($DeepInv.ExtPingAvgMs -ge 0){"$($DeepInv.ExtPingAvgMs) ms (Jit $($DeepInv.ExtJitterMs)ms)"}else{"Sem resposta"})</div><div class="kv-sub">Perda: $($DeepInv.ExtLossPct)% | Resolucao DNS: $(if($DeepInv.DnsLookupMs -ge 0){"$($DeepInv.DnsLookupMs) ms"}else{"N/D"})</div></div>
      <div class="uso-item"><div class="kv-title">Checklist de Bancada (Perifericos)</div><div class="kv-val" style="font-size:14px;">$([System.Net.WebUtility]::HtmlEncode($DeepInv.BenchSummary))</div><div class="kv-sub">Webcam, Microfone, Audio L/R, Tela e Teclado</div></div>
    </div>
  </div>
"@

    $startupRowsHtml = ""
    foreach ($si in $Compliance.StartupItems) {
        $startupRowsHtml += "<tr><td><strong>$([System.Net.WebUtility]::HtmlEncode($si.Nome))</strong></td><td style='font-size:12px;color:#89AE9A;'>$([System.Net.WebUtility]::HtmlEncode($si.Localizacao))</td><td style='font-size:12px;color:#CCE3BA;word-break:break-all;'>$([System.Net.WebUtility]::HtmlEncode($si.Comando))</td></tr>`n"
    }
    if ([string]::IsNullOrEmpty($startupRowsHtml)) {
        $startupRowsHtml = "<tr><td colspan='3'>Nenhum programa listado no Startup WMI.</td></tr>"
    }
    $startupHtml = @"
  <div class="card">
    <div style="display:flex;justify-content:space-between;align-items:center;gap:12px;flex-wrap:wrap;border-bottom:1px solid rgba(62,107,85,0.44);padding-bottom:9px;margin-bottom:12px;">
      <h2 style="margin:0;border:none;padding:0;">Programas na Inicializacao do Windows (Startup)</h2>
      <span class="badge" style="background:rgba(62,107,85,0.28);color:$(if($Compliance.StartupCount -ge 12){'#FB923C'}else{'#E8C15A'});">$($Compliance.StartupCount) item(ns)</span>
    </div>
    <div style="max-height:240px;overflow-y:auto;border:1px solid rgba(62,107,85,0.45);border-radius:10px;background:rgba(7,22,16,0.70);">
      <table>
        <thead><tr><th>Programa</th><th>Origem</th><th>Comando Executado no Boot</th></tr></thead>
        <tbody>$startupRowsHtml</tbody>
      </table>
    </div>
  </div>
"@

    $stBadgeColor = if ($TipoEstacao -eq "Desktop") { "#E8C15A" } else { "#5EEAD4" }
    $mdBadgeColor = if ($SomenteAuditoria) { "#5EEAD4" } elseif ($Modo -eq "Pesado") { "#F97316" } else { "#E8C15A" }

    $ativoLineParts = @()
    if (-not [string]::IsNullOrWhiteSpace($Patrimonio)) { $ativoLineParts += "Patrimonio: <strong>$([System.Net.WebUtility]::HtmlEncode($Patrimonio))</strong>" }
    if (-not [string]::IsNullOrWhiteSpace($Setor))      { $ativoLineParts += "Setor: <strong>$([System.Net.WebUtility]::HtmlEncode($Setor))</strong>" }
    if (-not [string]::IsNullOrWhiteSpace($Tecnico))    { $ativoLineParts += "Tecnico: <strong>$([System.Net.WebUtility]::HtmlEncode($Tecnico))</strong>" }
    $ativoSubHtml = if ($ativoLineParts.Count -gt 0) { "<br>" + ($ativoLineParts -join " | ") } else { "" }

    $headerKpiHtml = if (-not $SomenteAuditoria) {
@"
      <div style="text-align:center;">$svgGauge</div>
      <div class="score-box">
        <div class="score-num" style="color:#5EEAD4;">$ScoreCorporativo<span style="font-size:14px;color:#89AE9A;">/100</span></div>
        <div class="score-lbl">Nota Corporativa</div>
      </div>
      <div class="score-box">
        <div class="score-num" style="color:#E8C15A;">$($stressSum.AvgLoadPct)%</div>
        <div class="score-lbl">Teto Sustentavel</div>
      </div>
      <div class="score-box">
        <div class="score-num" style="color:#E9F7D9;">$(if ($officialFurRes.Executed -and $officialFurRes.Score -gt 0) { $officialFurRes.Score } elseif ($furRes.Success) { $furRes.FurScore } else { "-" })</div>
        <div class="score-lbl">$(if ($officialFurRes.Executed) { "FurMark 2 Pts" } else { "FurBench Pts" })</div>
      </div>
      <div class="score-box">
        <div class="score-num" style="color:$thermStatusHex;">$(if ($ThermalSummary.AnySensorAvailable) { "$(Fmt-Inv $ThermalSummary.PeakOverallC 1)&deg;C" } else { "N/D" })</div>
        <div class="score-lbl">$(if ($ThermalSummary.AnySensorAvailable) { "Pico ($($ThermalSummary.PeakComponent))" } else { "Pico Termico" })</div>
      </div>
"@
    } else {
@"
      <div class="score-box">
        <div class="score-num" style="color:$win7dStatusHex;font-size:20px;">$($WinHealth.Status)</div>
        <div class="score-lbl">Windows 7d + WHEA</div>
      </div>
      <div class="score-box">
        <div class="score-num" style="color:$ssdStatusHex;font-size:20px;">$($StorageBat.DiskHealthStatus)</div>
        <div class="score-lbl">$(if ($StorageBat.DiskRemainingLifePct -ge 0) { "SSD ($($StorageBat.DiskRemainingLifePct)% Vida)" } else { "SSD SMART" })</div>
      </div>
      <div class="score-box">
        <div class="score-num" style="color:$thermStatusHex;font-size:22px;">$(if ($ThermalSummary.AnySensorAvailable) { "$(Fmt-Inv $ThermalSummary.PeakOverallC 1)&deg;C" } else { "N/D" })</div>
        <div class="score-lbl">Temp Atual (&deg;C)</div>
      </div>
"@
    }

    $benchTopBannerAndUsoHtml = ""
    $benchMidAndBottomHtml = ""
    if (-not $SomenteAuditoria) {
        $benchTopBannerAndUsoHtml = @"
  <div class="$adaptBannerClass">
    <strong>Estresse Adaptativo Full-System ($Modo &mdash; $($stressSum.DurationSec) s):</strong> $adaptBannerTitle
    <ul style="margin:6px 0 0 18px;padding:0;">$bottlenecksHtml</ul>
  </div>

  <div class="card">
    <h2>Classificacao de Adequacao por Perfil Operacional (0 a 100)</h2>
    <p style="margin:0 0 6px 0;font-size:13.5px;color:#E9F7D9;line-height:1.55;background:rgba(7,22,16,0.74);padding:12px 14px;border:1px solid rgba(62,107,85,0.45);border-radius:10px;">
      $([System.Net.WebUtility]::HtmlEncode($ResumoUsoCorporativo))
    </p>
    <div class="uso-grid">
      $usosHtml
    </div>
  </div>
"@
        $benchMidAndBottomHtml = @"
  <div class="card">
    <h2>Simulacao Corporativa Multitarefa &amp; Navegador Multi-Abas</h2>
    <table>
      <thead><tr><th>Modulo de Validacao Corporativa</th><th>Carga Aplicada</th><th>Resultado Medido</th><th>Fluidez / RAM</th></tr></thead>
      <tbody>
        <tr>
          <td><strong>Simulador Concorrente (.NET)</strong></td>
          <td>$($corpMtRes.SimulatedTabs) abas SaaS + Excel FP64 + Reuniao 1080p + Docs I/O ($($corpMtRes.DurationSeconds)s)</td>
          <td>$($corpMtRes.OpsPerSec) ops/s | Jitter P95: $($corpMtRes.P95JitterMs) ms (Max $($corpMtRes.MaxJitterMs) ms)</td>
          <td><strong>$($corpMtRes.FluidityScore) / 100</strong> (RAM Pico $($corpMtRes.PeakRamPct)%)</td>
        </tr>
        <tr>
          <td><strong>Navegador Isolado Multi-Abas</strong></td>
          <td>$([System.Net.WebUtility]::HtmlEncode($realTabsRes.BrowserName)) ($(if ($realTabsRes.Executed) { "$($realTabsRes.TabCount) abas HTML5/Canvas (~$($realTabsRes.AllocatedMbTab) MB/aba)" } else { "-" }))</td>
          <td>$([System.Net.WebUtility]::HtmlEncode($realTabsRes.Summary))</td>
          <td>$(if ($realTabsRes.Executed) { "<strong>$($realTabsRes.BrowserRamMB) MB</strong> em $($realTabsRes.ProcessCount) procs (Pico Sist. $($realTabsRes.PeakSysRamPct)%)" } else { "Pulada/Indisponivel" })</td>
        </tr>
      </tbody>
    </table>
  </div>

  <div class="card">
    <h2>Parecer Tecnico por Vertical Operacional</h2>
    <table>
      <thead><tr><th>Vertical / Area</th><th>Parecer</th><th>Analise Tecnica e Gargalos</th></tr></thead>
      <tbody>$perfisHtml</tbody>
    </table>
  </div>

  $furHtml

  <div class="card">
    <h2>Graficos do Estresse Adaptativo (Tempo Real &mdash; Malha Fechada)</h2>
    <div class="legend">
      <span class="dot" style="background:#5EEAD4;"></span><strong>Carga Alvo Adaptativa (%)</strong> &nbsp;&nbsp;
      <span class="dot" style="background:#E8C15A;"></span><strong>Vazao / Throughput Normalizado (%)</strong> &nbsp;|&nbsp;
      Estabilidade Termica: <strong>$($stressSum.ThermalStabilityPct)%</strong> | Pico Ops/s: <strong>$($stressSum.PeakOpsPerSec)</strong>
    </div>
    $svgChart1
    <div class="legend" style="margin-top:14px;">
      <span class="dot" style="background:#E8C15A;"></span><strong>Uso Real de CPU (%)</strong> &nbsp;&nbsp;
      <span class="dot" style="background:#5EEAD4;"></span><strong>Uso Real de RAM (%)</strong> (Pico: $($stressSum.PeakRamMB) MB / $($stressSum.MaxRamPct)%) &nbsp;&nbsp;
      <span class="dot" style="background:#F87171;"></span><strong>Latencia / Jitter (&gt;140ms)</strong> (Pior: $($stressSum.WorstJitterMs) ms | Max Disco: $($stressSum.MaxDiskOpMs) ms)
    </div>
    $svgChart2
    <h3 style="font-size:12px;color:#89AE9A;margin:14px 0 4px 0;font-family:Consolas,monospace;text-transform:uppercase;">Registro de Decisoes do Controlador Adaptativo</h3>
    <ul class="log-list">$eventsHtml</ul>
  </div>

  <div class="card">
    <h2>Bateria Detalhada de Benchmarks por Subsistema</h2>
    <table>
      <thead><tr><th>Subsistema / Teste</th><th>Resultado Principal</th><th>Detalhes Medidos</th><th>Indice</th></tr></thead>
      <tbody>
        <tr><td><strong>CPU Single-Core</strong></td><td><strong>$($cpuSingle.Score) pts</strong></td><td>Crivo + Trig + SHA-256 + Matriz 96x96 em $($cpuSingle.ElapsedSeconds.ToString('0.00')) s</td><td style="width:170px;">$(Fmt-Inv $normCpuSingle 0) / 100<div class="bar-wrap"><div class="bar-fill" style="width:$(Fmt-Inv $normCpuSingle 0)%"></div></div></td></tr>
        <tr><td><strong>CPU Multi-Core</strong></td><td><strong>$($cpuMulti.Score) pts</strong></td><td>Pass1: $($cpuMulti.Pass1Seconds)s | Pass2: $($cpuMulti.Pass2Seconds)s | Escala: ${scaleRatio}x</td><td>$(Fmt-Inv $normCpuMulti 0) / 100<div class="bar-wrap"><div class="bar-fill" style="width:$(Fmt-Inv $normCpuMulti 0)%"></div></div></td></tr>
        <tr><td><strong>Raytracing 3D (CPU)</strong></td><td><strong>$($rayRes.MegaRaysPerSec) MRays/s</strong></td><td>Cena $($rayRes.Width)x$($rayRes.Height) (AA 2x2) em $($rayRes.ElapsedSeconds) s | Score: $($rayRes.Score)</td><td>-</td></tr>
        <tr><td><strong>Filtro Imagem 4K</strong></td><td><strong>$($imgRes.MegaPixelsPerSec) MP/s</strong></td><td>Gaussian Blur 5x5 + Sobel em $($imgRes.Width)x$($imgRes.Height) ($($imgRes.ElapsedSeconds) s)</td><td>-</td></tr>
        <tr><td><strong>Criptografia &amp; GZip ($($cryRes.DataMB) MB)</strong></td><td><strong>AES $($cryRes.AesMBs) MB/s</strong></td><td>SHA-256: $($cryRes.Sha256MBs) MB/s | GZip: $($cryRes.GzipMBs) MB/s</td><td>-</td></tr>
        <tr><td><strong>ERP Sort + Regex</strong></td><td><strong>$($erpRes.Score) pts</strong></td><td>$($erpRes.ItemCount) registros ordenados/filtrados em $($erpRes.ElapsedSeconds) s</td><td>-</td></tr>
        <tr><td><strong>GPU FurBench OpenGL</strong></td><td><strong>$(if ($furRes.Success) { "$($furRes.FurScore) pts ($($furRes.AvgFps) FPS)" } else { "Indisponivel" })</strong></td><td>$(if ($furRes.Success) { "$([System.Net.WebUtility]::HtmlEncode($furRes.Renderer)) | $($furRes.Width)x$($furRes.Height) | Nv Max $($furRes.MaxLevel)/10 | 1% Low $($furRes.P1LowFps) FPS" } else { [System.Net.WebUtility]::HtmlEncode($furRes.Notes) })</td><td>$(Fmt-Inv $normGpu 0) / 100<div class="bar-wrap"><div class="bar-fill" style="width:$(Fmt-Inv $normGpu 0)%;background:#FB923C;"></div></div></td></tr>
        <tr><td><strong>GPU FurMark 2 Oficial</strong></td><td><strong>$(if ($officialFurRes.Executed) { "$($officialFurRes.Score) pts ($($officialFurRes.AvgFps) FPS)" } else { "Pulada/Ausente" })</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($officialFurRes.Summary))</td><td>-</td></tr>
        <tr><td><strong>GPU 3D DirectX (WPF)</strong></td><td><strong>$($gpu3dRes.MaxFluidTriangles) tris fluidos</strong></td><td>$([System.Net.WebUtility]::HtmlEncode($gpu3dSummaryTxt))</td><td>-</td></tr>
        <tr><td><strong>Memoria RAM ($($ramRes.BufferMB) MB)</strong></td><td><strong>Copy $($ramRes.CopyGBs) GB/s | $($ramRes.LatencyNs) ns</strong></td><td>Leitura: $($ramRes.ReadGBs) GB/s | Gravacao: $($ramRes.WriteGBs) GB/s</td><td>$(Fmt-Inv $normRam 0) / 100<div class="bar-wrap"><div class="bar-fill" style="width:$(Fmt-Inv $normRam 0)%;background:#5EEAD4;"></div></div></td></tr>
        <tr><td><strong>Disco C: Sequencial ($($diskRes.SeqSizeMB) MB)</strong></td><td><strong>Read $($diskRes.SeqReadMBs) MB/s | Write $($diskRes.SeqWriteMBs) MB/s</strong></td><td>Modo: $cacheMode</td><td rowspan="3">$(Fmt-Inv $normDisk 0) / 100<div class="bar-wrap"><div class="bar-fill" style="width:$(Fmt-Inv $normDisk 0)%;background:#E8C15A;"></div></div></td></tr>
        <tr><td><strong>Disco C: Random 4K (QD1 / QD8 / DB)</strong></td><td><strong>QD8 R $($diskRes.RandReadQd8IOPS) / W $($diskRes.RandWriteQd8IOPS) IOPS</strong></td><td>QD1 R $($diskRes.RandReadIOPS) / W $($diskRes.RandWriteIOPS) IOPS | Misto 70/30 DB: $($diskRes.MixedDbIOPS) IOPS</td></tr>
        <tr><td><strong>Rajada Arquivos Pequenos</strong></td><td><strong>$($diskRes.SmallFilesPerSec) arqs/s</strong></td><td>$($diskRes.SmallFilesCount) arquivos em $($diskRes.SmallFilesSeconds) s</td></tr>
      </tbody>
    </table>
  </div>

  $kitHtml

  <div class="card">
    <h2>Otimizacao Aplicada Antes do Ensaio (Higienizacao Multi-Usuario + Energia)</h2>
    <p style="margin:0 0 10px 0;font-size:13.5px;color:#E9F7D9;">
      <strong>Energia:</strong> $([System.Net.WebUtility]::HtmlEncode($PowerPlanAntes)) &rarr; <strong>$([System.Net.WebUtility]::HtmlEncode($PowerPlanDepois))</strong> ($([System.Net.WebUtility]::HtmlEncode($PowerActionStatus)))<br>
      <strong>Higienizacao Segura:</strong> $($CleanupSummary.TotalFilesRemoved) arquivos removidos (<strong>$($CleanupSummary.TotalMBFreed) MB liberados</strong>) em <strong>$($CleanupSummary.ProfilesCleaned)/$($CleanupSummary.ProfilesScanned) perfis</strong> | $($CleanupSummary.TotalSkipped) em uso ignorados &mdash; <em>$([System.Net.WebUtility]::HtmlEncode($CleanupStatusNote))</em>
    </p>
    $cleanupDeniedBanner
    <table>
      <thead><tr><th>Categoria Limpa</th><th>Arquivos Removidos</th><th>Espaco Liberado</th><th>Em Uso (Pulados)</th></tr></thead>
      <tbody>$cleanupRowsHtml</tbody>
    </table>
    <h3 style="font-size:12px;color:#89AE9A;margin:16px 0 8px 0;font-family:Consolas,monospace;text-transform:uppercase;letter-spacing:.08em;">Perfis de Usuario Analisados (C:\Users\*)</h3>
    <table>
      <thead><tr><th>Usuario</th><th>Tipo / Acesso</th><th>Observacao</th><th>Removidos</th><th>Liberado</th><th>Em Uso</th></tr></thead>
      <tbody>$cleanupUsersHtml</tbody>
    </table>
  </div>
"@
    } else {
        $benchTopBannerAndUsoHtml = @"
  <div class="alert-ok">
    <strong>Auditoria Preventiva (Modo Raio-X):</strong> Coleta rapida de estabilidade Windows (7 dias + WHEA), saude SMART SSD, Bateria, Temperatura, Inventario Profundo (GLPI/EDID/RAM), Rede/Wi-Fi e Conformidade sem estresse termico nem higienizacao (Concluido em $TotalDurSec s).
  </div>
"@
        $benchMidAndBottomHtml = @"
  <div class="card">
    <h2>06 / Protocolo de Ensaios de Desempenho</h2>
    <p style="margin:0;color:#89AE9A;font-size:13.5px;">Esta auditoria foi executada no protocolo <strong>Diagnostico Rapido (Raio-X)</strong>. Ensaios de estresse em CPU, GPU, RAM, disco e higienizacao nao sao aplicados neste modo preventivo.</p>
  </div>
"@
    }

    $ssdHealthSub = if ($StorageBat.DiskRemainingLifePct -ge 0) { "Vida util restante: $($StorageBat.DiskRemainingLifePct)% | Erros SMART: $($StorageBat.DiskSmartErrors)" } else { "Vida util SMART: N/D (privilegio Admin requerido) | Erros SMART: $($StorageBat.DiskSmartErrors)" }
    $batCardTitle = if ($StorageBat.HasBattery) { "$($StorageBat.BatteryStatus)$(if ($StorageBat.BatteryHealthPct -ge 0) { " ($(Fmt-Inv $StorageBat.BatteryHealthPct 1)%)" })" } else { "ALIMENTACAO AC DIRETA" }
    $batCardSub   = if ($StorageBat.HasBattery) { "Capacidade: $($StorageBat.BatteryFullMwh) / $($StorageBat.BatteryDesignMwh) mWh | Ciclos: $(if($StorageBat.BatteryCycles -ge 0){$StorageBat.BatteryCycles}else{'N/D'}) | Plano: $([System.Net.WebUtility]::HtmlEncode($PowerPlan))" } else { "Estacao fixa sem modulo de bateria | Plano: $([System.Net.WebUtility]::HtmlEncode($PowerPlan))" }
    $cpuThermSub  = if ($ThermalSummary.PeakCpuC -ge 15) { "Pico termico registrado: $(Fmt-Inv $ThermalSummary.PeakCpuC 1) &deg;C | Media: $(Fmt-Inv $ThermalSummary.AvgCpuC 1) &deg;C" } else { "Leitura termica detalhada requer privilegio Admin + PawnIO" }

    $htmlContent = @"
<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="UTF-8">
<title>FURYBENCH PRO - $Hostname ($TipoEstacao / $ModoExecucao)</title>
<style>
  * { box-sizing: border-box; }
  ::-webkit-scrollbar { width: 8px; height: 8px; }
  ::-webkit-scrollbar-track { background: rgba(7,22,16,0.65); }
  ::-webkit-scrollbar-thumb { background: rgba(62,107,85,0.65); border-radius: 999px; }
  ::-webkit-scrollbar-thumb:hover { background: rgba(232,193,90,0.65); }
  html, body { min-height: 100%; }
  body { font-family: 'Segoe UI', system-ui, -apple-system, sans-serif; background: linear-gradient(155deg, #071610 0%, #0B1F17 48%, #102B20 100%) fixed; color: #CCE3BA; margin: 0; padding: 20px 24px 40px 24px; position: relative; }
  .sky-backdrop { position: fixed; inset: 0; z-index: 0; overflow: hidden; pointer-events: none; }
  .cloud-puff { position: absolute; border-radius: 50%; background: radial-gradient(circle, rgba(62,107,85,0.42) 0%, rgba(232,193,90,0.10) 55%, rgba(11,31,23,0) 76%); filter: blur(58px); }
  .puff-1 { width: 520px; height: 240px; top: -60px; left: -90px; }
  .puff-2 { width: 620px; height: 290px; top: 8%; right: -120px; background: radial-gradient(circle, rgba(232,193,90,0.16) 0%, rgba(62,107,85,0.22) 55%, rgba(11,31,23,0) 76%); }
  .puff-3 { width: 560px; height: 260px; bottom: -70px; left: 22%; }
  .puff-4 { width: 460px; height: 220px; top: 44%; left: 32%; opacity: .65; background: radial-gradient(circle, rgba(62,107,85,0.34) 0%, rgba(11,31,23,0) 74%); }
  .cursor-glow { position: fixed; top: 0; left: 0; width: 520px; height: 520px; margin-left: -260px; margin-top: -260px; border-radius: 50%; pointer-events: none; z-index: 0; opacity: 0; background: radial-gradient(circle, rgba(232,193,90,0.13) 0%, rgba(233,247,217,0.055) 28%, rgba(62,107,85,0.04) 52%, rgba(11,31,23,0) 74%); filter: blur(28px); transform: translate3d(-999px,-999px,0); transition: opacity .45s ease; will-change: transform, opacity; }
  .cursor-glow.is-active { opacity: 1; }
  @media (prefers-reduced-motion: reduce) { .cursor-glow { display: none !important; } }
  .wrap { max-width: 1220px; margin: 0 auto; position: relative; z-index: 1; }
  .mono { font-family: 'Consolas', 'Cascadia Mono', ui-monospace, monospace; text-transform: uppercase; letter-spacing: .09em; }
  .slide-nav-bar { position: sticky; top: 10px; z-index: 50; background: rgba(14,38,28,0.82); backdrop-filter: blur(14px) saturate(160%); border: 1px solid rgba(62,107,85,0.58); border-radius: 14px; box-shadow: 0 12px 32px rgba(4,12,9,0.50); padding: 10px 14px; margin-bottom: 16px; display: flex; flex-wrap: wrap; align-items: center; gap: 8px; justify-content: space-between; }
  .nav-tabs { display: flex; flex-wrap: wrap; gap: 5px; align-items: center; }
  .tab-btn { background: rgba(24,56,43,0.86); color: #CCE3BA; border: 1px solid rgba(240,246,238,0.30); border-radius: 9px; padding: 7px 11px; font-family: 'Consolas', monospace; font-size: 11px; font-weight: 700; text-transform: uppercase; letter-spacing: .06em; cursor: pointer; transition: transform .16s ease, background .16s ease, border-color .16s ease, color .16s ease; }
  .tab-btn:hover { background: rgba(33,72,56,0.95); color: #E9F7D9; border-color: #E8C15A; transform: translateY(-1px); }
  .tab-btn.active { background: #E8C15A; color: #0B1F17; border-color: #E8C15A; box-shadow: 0 4px 14px rgba(232,193,90,0.30); }
  .search-box { display: flex; align-items: center; gap: 6px; flex: 1; min-width: 260px; max-width: 440px; }
  .search-box input { flex: 1; background: rgba(7,22,16,0.86); color: #E9F7D9; border: 1px solid rgba(240,246,238,0.30); border-radius: 9px; padding: 7px 10px; font-size: 12px; outline: none; }
  .search-box input::placeholder { color: #89AE9A; }
  .search-box input:focus { border-color: #E8C15A; background: #0B1F17; }
  .search-status { font-family: 'Consolas', monospace; font-size: 10.5px; color: #E8C15A; margin: 0 0 12px 0; display: none; padding: 7px 12px; background: rgba(7,22,16,0.84); border: 1px solid rgba(232,193,90,0.42); border-radius: 10px; }
  .header { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px) saturate(160%); border: 1px solid rgba(62,107,85,0.48); border-radius: 16px; box-shadow: 0 12px 32px rgba(4,12,9,0.48); color: #E9F7D9; padding: 20px 24px; display: flex; justify-content: space-between; align-items: center; gap: 18px; flex-wrap: wrap; margin-bottom: 16px; }
  .header h1 { margin: 0 0 8px 0; font-size: 22px; font-weight: 700; letter-spacing: -0.02em; color: #E9F7D9; }
  .header .sub { color: #89AE9A; font-size: 12.5px; line-height: 1.55; }
  .pill { display: inline-block; padding: 3px 9px; border-radius: 999px; font-family: 'Consolas', monospace; font-size: 10.5px; font-weight: 700; letter-spacing: .07em; text-transform: uppercase; margin-right: 6px; border: 1px solid rgba(62,107,85,0.62); background: rgba(7,22,16,0.80); }
  .btn-top { display: inline-block; padding: 4px 11px; border-radius: 8px; font-family: 'Consolas', monospace; font-size: 10.5px; font-weight: 700; text-transform: uppercase; background: rgba(24,56,43,0.86); color: #E9F7D9; border: 1px solid rgba(240,246,238,0.30); text-decoration: none; vertical-align: middle; cursor: pointer; margin-right: 6px; transition: transform .16s ease, border-color .16s ease, background .16s ease; }
  .btn-top:hover { border-color: #E8C15A; background: rgba(33,72,56,0.95); transform: translateY(-1px); }
  .kpi-row { display: flex; gap: 10px; align-items: center; flex-wrap: wrap; }
  .score-box { text-align: center; background: rgba(7,22,16,0.74); border: 1px solid rgba(62,107,85,0.52); border-radius: 12px; padding: 12px 16px; min-width: 118px; }
  .score-num { font-size: 27px; font-weight: 800; line-height: 1.05; color: #E9F7D9; }
  .score-lbl { font-family: 'Consolas', monospace; font-size: 10px; color: #89AE9A; margin-top: 6px; letter-spacing: .07em; text-transform: uppercase; }
  .slide-panel { display: none; }
  .slide-panel.active { display: block; }
  .all-mode .slide-panel { display: block; margin-bottom: 24px; }
  .slide-hdr { display: flex; justify-content: space-between; align-items: center; border-bottom: 1px solid rgba(62,107,85,0.48); padding-bottom: 8px; margin-bottom: 16px; font-family: 'Consolas', monospace; font-size: 11.5px; color: #89AE9A; text-transform: uppercase; letter-spacing: .11em; }
  .slide-hdr strong { color: #E9F7D9; }
  .health-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(360px, 1fr)); gap: 12px; margin-bottom: 16px; }
  .health-card { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px) saturate(160%); border: 1px solid rgba(62,107,85,0.48); border-radius: 14px; box-shadow: 0 10px 26px rgba(4,12,9,0.44); padding: 18px 20px; }
  .idx-badge { display: inline-block; padding: 3px 8px; border-radius: 6px; font-family: 'Consolas', monospace; font-size: 11px; font-weight: 700; color: #0B1F17; margin-right: 8px; }
  .grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(245px, 1fr)); gap: 12px; margin-bottom: 16px; }
  .grid-2 { display: grid; grid-template-columns: repeat(auto-fit, minmax(340px, 1fr)); gap: 16px; margin-bottom: 16px; }
  .uso-grid { display: grid; grid-template-columns: repeat(auto-fit, minmax(310px, 1fr)); gap: 10px; margin-top: 12px; }
  .uso-item { background: rgba(7,22,16,0.74); border: 1px solid rgba(62,107,85,0.45); border-radius: 12px; padding: 12px 14px; }
  .card { background: rgba(14,38,28,0.72); backdrop-filter: blur(12px) saturate(160%); border: 1px solid rgba(62,107,85,0.48); border-radius: 14px; box-shadow: 0 12px 30px rgba(4,12,9,0.44); padding: 18px 20px; margin-bottom: 16px; }
  .card h2 { margin: 0 0 12px 0; font-family: 'Consolas', monospace; font-size: 13px; text-transform: uppercase; letter-spacing: .08em; color: #E9F7D9; border-bottom: 1px solid rgba(62,107,85,0.44); padding-bottom: 9px; }
  .card-good { background: rgba(16,48,34,0.72); border: 1px solid rgba(52,211,153,0.46); }
  .card-bad  { background: rgba(42,20,24,0.68); border: 1px solid rgba(248,113,113,0.44); }
  .verdict-list { margin: 6px 0 0 18px; padding: 0; font-size: 13.5px; color: #E9F7D9; line-height: 1.65; }
  .verdict-list li { margin-bottom: 6px; }
  .kv-title { font-family: 'Consolas', monospace; font-size: 10.5px; color: #89AE9A; text-transform: uppercase; letter-spacing: .08em; }
  .kv-val { font-size: 15.5px; font-weight: 700; margin: 5px 0 3px 0; color: #E9F7D9; }
  .kv-sub { font-size: 12px; color: #89AE9A; line-height: 1.45; }
  .bar-wrap { background: rgba(7,22,16,0.84); border: 1px solid rgba(62,107,85,0.45); border-radius: 999px; height: 8px; overflow: hidden; margin-top: 6px; }
  .bar-fill { height: 100%; background: #E8C15A; border-radius: 999px; }
  table { width: 100%; border-collapse: collapse; font-size: 13px; color: #E9F7D9; }
  th, td { text-align: left; padding: 10px 11px; border-bottom: 1px solid rgba(62,107,85,0.34); vertical-align: top; }
  th { background: rgba(7,22,16,0.88); color: #89AE9A; font-family: 'Consolas', monospace; font-weight: 700; font-size: 10.5px; text-transform: uppercase; letter-spacing: .08em; }
  .badge { padding: 3px 9px; border-radius: 999px; font-family: 'Consolas', monospace; font-weight: 700; font-size: 11px; display: inline-block; white-space: nowrap; border: 1px solid rgba(62,107,85,0.52); }
  .alert-warn { background: rgba(120,53,15,0.45); border: 1px solid rgba(251,146,60,0.42); border-left: 4px solid #FB923C; color: #FEF3C7; padding: 12px 16px; border-radius: 12px; margin-bottom: 16px; font-size: 13px; }
  .alert-crit { background: rgba(127,29,29,0.48); border: 1px solid rgba(248,113,113,0.45); border-left: 4px solid #F87171; color: #FEE2E2; padding: 12px 16px; border-radius: 12px; margin-bottom: 16px; font-size: 13px; }
  .alert-ok   { background: rgba(16,48,34,0.72); border: 1px solid rgba(52,211,153,0.46); border-left: 4px solid #34D399; color: #E9F7D9; padding: 12px 16px; border-radius: 12px; margin-bottom: 16px; font-size: 13px; }
  .legend { font-size: 12px; color: #89AE9A; margin: 6px 0 12px 0; }
  .dot { display: inline-block; width: 10px; height: 10px; border-radius: 3px; margin-right: 4px; vertical-align: middle; }
  ul.log-list { margin: 8px 0 0 18px; padding: 0; font-size: 12.5px; color: #CCE3BA; line-height: 1.65; max-height: 220px; overflow-y: auto; }
  .search-hit { outline: 2px solid #E8C15A; background: rgba(62,107,85,0.28) !important; }
  .footer { text-align: center; font-family: 'Consolas', monospace; font-size: 11px; color: #89AE9A; margin-top: 14px; padding-bottom: 8px; text-transform: uppercase; letter-spacing: .08em; }
  @media print {
    body { background: #FFFFFF !important; color: #0F172A !important; padding: 8px !important; }
    .no-print, .sky-backdrop, .cursor-glow { display: none !important; }
    .slide-panel { display: block !important; margin-bottom: 14px !important; }
    .header { background: #F8FAFC !important; color: #0F172A !important; border: 1px solid #CBD5E1 !important; box-shadow: none !important; }
    .card, .score-box, .uso-item, .health-card { background: #FFFFFF !important; color: #0F172A !important; border: 1px solid #CBD5E1 !important; box-shadow: none !important; backdrop-filter: none !important; break-inside: avoid; }
    .health-grid { border: none !important; }
    .card-good { background: #F0FDF4 !important; border-color: #86EFAC !important; }
    .card-bad  { background: #FEF2F2 !important; border-color: #FCA5A5 !important; }
    .alert-ok, .alert-warn, .alert-crit { background: #F8FAFC !important; color: #0F172A !important; border-color: #94A3B8 !important; break-inside: avoid; }
    .card h2, .kv-val, .score-num, .header h1, .slide-hdr, .slide-hdr strong { color: #0F172A !important; }
    .sub, .kv-title, .kv-sub, .score-lbl, .muted, th { color: #475569 !important; background: #F1F5F9 !important; }
    td, .verdict-list { color: #0F172A !important; }
    svg { background: #F8FAFC !important; border-color: #CBD5E1 !important; }
  }
</style>
</head>
<body>
<div class="sky-backdrop no-print" aria-hidden="true">
  <div class="cloud-puff puff-1"></div>
  <div class="cloud-puff puff-2"></div>
  <div class="cloud-puff puff-3"></div>
  <div class="cloud-puff puff-4"></div>
  <div id="cursorGlow" class="cursor-glow"></div>
</div>
<div class="wrap" id="reportRoot">
  <div class="slide-nav-bar no-print">
    <div class="nav-tabs">
      <button type="button" class="tab-btn active" data-tab="0" onclick="showSlide(0)">01 Visao Executiva</button>
      <button type="button" class="tab-btn" data-tab="1" onclick="showSlide(1)">02 Saude &amp; Termica</button>
      <button type="button" class="tab-btn" data-tab="2" onclick="showSlide(2)">03 Inventario &amp; Upgrade</button>
      <button type="button" class="tab-btn" data-tab="3" onclick="showSlide(3)">04 Rede, Wi-Fi &amp; Compliance</button>
      <button type="button" class="tab-btn" data-tab="4" onclick="showSlide(4)">05 Windows 7d &amp; WHEA</button>
      <button type="button" class="tab-btn" data-tab="5" onclick="showSlide(5)">06 Benchmarks</button>
      <button type="button" class="tab-btn" onclick="stepSlide(-1)" title="Slide anterior">&lt;</button>
      <button type="button" class="tab-btn" onclick="stepSlide(1)" title="Proximo slide">&gt;</button>
      <button type="button" class="tab-btn" id="btnShowAll" onclick="toggleAllSlides()">Ver Tudo</button>
    </div>
    <div class="search-box">
      <input type="text" id="reportSearch" placeholder="Pesquisar no laudo (ex: Service Tag, WHEA, Wi-Fi, EDID, BitLocker)..." oninput="filterReport()">
      <button type="button" class="tab-btn" onclick="clearReportSearch()">Limpar</button>
    </div>
  </div>

  <div id="searchStatus" class="search-status no-print"></div>

  <div class="header">
    <div>
      <div style="margin-bottom:8px;">
        <span class="pill" style="color:$stBadgeColor;border-color:$stBadgeColor;">ESTACAO: $([System.Net.WebUtility]::HtmlEncode($TipoEstacao.ToUpper()))</span>
        <span class="pill" style="color:$mdBadgeColor;border-color:$mdBadgeColor;">PROTOCOLO: $([System.Net.WebUtility]::HtmlEncode($ModoExecucao.ToUpper()))</span>
        <span class="pill" style="color:$win7dStatusHex;border-color:$win7dStatusHex;">WIN 7D: $($WinHealth.Status)</span>
        <span class="pill" style="color:#E9F7D9;">$([System.Net.WebUtility]::HtmlEncode($ClasseNota))</span>
        <a href="DASHBOARD_FURYBENCH.html" class="btn-top no-print">DASHBOARD DA FROTA &nearr;</a>
      </div>
      <h1>FURYBENCH PRO // $([System.Net.WebUtility]::HtmlEncode($Hostname))</h1>
      <div class="sub">
        Operador: $([System.Net.WebUtility]::HtmlEncode($Usuario)) | Data: $DataStr | Duracao: $TotalDurSec s$ativoSubHtml<br>
        Sistema: $([System.Net.WebUtility]::HtmlEncode($OsCaption)) | Service Tag: $([System.Net.WebUtility]::HtmlEncode($DeepInv.ServiceTag)) | Alimentacao: $([System.Net.WebUtility]::HtmlEncode($StatusBateria)) | Plano: $([System.Net.WebUtility]::HtmlEncode($PowerPlan))
      </div>
    </div>
    <div class="kpi-row">
      $headerKpiHtml
    </div>
  </div>

  <section class="slide-panel active" data-slide="0">
    <div class="slide-hdr"><span><strong>01 / VISAO EXECUTIVA E PARECER DE HOMOLOGACAO</strong></span><span>SLIDE 1 / 6</span></div>
    $pwrAlertHtml
    $win7dAlertHtml
    $thermalAlertHtml
    $benchTopBannerAndUsoHtml
    <div class="grid-2">
      <div class="card card-good" style="margin-bottom:0;">
        <h2 style="color:#34D399;border-bottom-color:rgba(52,211,153,0.34);">CAPACIDADES HOMOLOGADAS</h2>
        <ul class="verdict-list">$vaiHtml</ul>
      </div>
      <div class="card card-bad" style="margin-bottom:0;">
        <h2 style="color:#F87171;border-bottom-color:rgba(248,113,113,0.34);">LIMITACOES TECNICAS E RESTRICOES</h2>
        <ul class="verdict-list">$naoVaiHtml</ul>
        <h3 style="font-size:11.5px;color:#5EEAD4;margin:14px 0 6px 0;font-family:Consolas,monospace;text-transform:uppercase;letter-spacing:.08em;">Recomendacoes Tecnicas de Engenharia</h3>
        <ul class="verdict-list" style="color:#CCE3BA;">$recHtml</ul>
      </div>
    </div>
  </section>

  <section class="slide-panel" data-slide="1">
    <div class="slide-hdr"><span><strong>02 / SAUDE DE HARDWARE &amp; TERMICA (CPU · RAM · DISCO SMART · BATERIA · RPM)</strong></span><span>SLIDE 2 / 6</span></div>
    <div class="health-grid">
      <div class="health-card">
        <div style="margin-bottom:10px;"><span class="idx-badge" style="background:#E8C15A;color:#0B1F17;">01</span><span class="kv-title">PROCESSADOR (CPU)</span></div>
        <div class="kv-val">$([System.Net.WebUtility]::HtmlEncode($CpuName))</div>
        <div class="kv-sub">$CpuCores Nucleos / $CpuThreads Threads | Frequencia Max: $CpuMaxMhz MHz<br>$cpuThermSub</div>
      </div>
      <div class="health-card">
        <div style="margin-bottom:10px;"><span class="idx-badge" style="background:#5EEAD4;color:#0B1F17;">02</span><span class="kv-title">MEMORIA RAM ($([System.Net.WebUtility]::HtmlEncode($Compliance.RamChannelStatus)))</span></div>
        <div class="kv-val">$($DeepInv.RamInstalledGB) GB Instalada ($RamTotalGB GB utilizaveis | $RamAvailGB GB disponivel)</div>
        <div class="kv-sub">$([System.Net.WebUtility]::HtmlEncode($RamDetails))$(if(-not $SomenteAuditoria){" | Latencia: $($ramRes.LatencyNs) ns"})</div>
      </div>
      <div class="health-card">
        <div style="margin-bottom:10px;"><span class="idx-badge" style="background:#E9F7D9;color:#0B1F17;">03</span><span class="kv-title">ARMAZENAMENTO / SSD SMART ($($StorageBat.DiskHealthStatus))</span></div>
        <div class="kv-val">$DiskSummaryType &mdash; C: $CDriveFreeGB GB livres / $CDriveTotalGB GB</div>
        <div class="kv-sub">$([System.Net.WebUtility]::HtmlEncode(($DiskList -join " | ")))<br>$ssdHealthSub</div>
      </div>
      <div class="health-card">
        <div style="margin-bottom:10px;"><span class="idx-badge" style="background:#FB923C;color:#0B1F17;">04</span><span class="kv-title">BATERIA &amp; ALIMENTACAO ENERGETICA</span></div>
        <div class="kv-val" style="color:$batStatusHex;">$([System.Net.WebUtility]::HtmlEncode($batCardTitle))</div>
        <div class="kv-sub">$batCardSub</div>
      </div>
    </div>
    $storageBatHtml
    $thermalHtml
  </section>

  <section class="slide-panel" data-slide="2">
    <div class="slide-hdr"><span><strong>03 / INVENTARIO PROFUNDO (TI/GLPI), SLOTS RAM, MONITORES EDID &amp; PNP</strong></span><span>SLIDE 3 / 6</span></div>
    $deepInventoryHtml
  </section>

  <section class="slide-panel" data-slide="3">
    <div class="slide-hdr"><span><strong>04 / REDE, WI-FI, CONFORMIDADE CORPORATIVA &amp; INICIALIZACAO</strong></span><span>SLIDE 4 / 6</span></div>
    $deepNetworkBenchHtml
    $complianceHtml
    $startupHtml
  </section>

  <section class="slide-panel" data-slide="4">
    <div class="slide-hdr"><span><strong>05 / AUDITORIA DE ESTABILIDADE DO WINDOWS (7 DIAS) &amp; WHEA</strong></span><span>SLIDE 5 / 6</span></div>
    $win7dHtml
  </section>

  <section class="slide-panel" data-slide="5">
    <div class="slide-hdr"><span><strong>06 / ENSAIOS DE DESEMPENHO, ESTRESSE E HIGIENIZACAO</strong></span><span>SLIDE 6 / 6</span></div>
    $benchMidAndBottomHtml
  </section>

  <div class="footer">Gerado pelo FURYBENCH PRO ($TipoEstacao / $ModoExecucao) | Execucao Offline | <a href="DASHBOARD_FURYBENCH.html" style="color:#E8C15A;font-weight:700;text-decoration:none;" class="no-print">Abrir Painel Consolidado da Frota</a></div>
</div>

<script>
var currentSlide = 0;
var totalSlides = 6;
var allMode = false;

function showSlide(idx) {
  if (idx < 0) idx = 0;
  if (idx >= totalSlides) idx = totalSlides - 1;
  currentSlide = idx;
  allMode = false;
  var root = document.getElementById('reportRoot');
  if (root) root.classList.remove('all-mode');
  var btnAll = document.getElementById('btnShowAll');
  if (btnAll) btnAll.classList.remove('active');

  var panels = document.querySelectorAll('.slide-panel');
  for (var i = 0; i < panels.length; i++) {
    var p = panels[i];
    if (parseInt(p.getAttribute('data-slide'), 10) === idx) p.classList.add('active');
    else p.classList.remove('active');
  }
  var tabs = document.querySelectorAll('.tab-btn[data-tab]');
  for (var j = 0; j < tabs.length; j++) {
    var t = tabs[j];
    if (parseInt(t.getAttribute('data-tab'), 10) === idx) t.classList.add('active');
    else t.classList.remove('active');
  }
}

function stepSlide(delta) {
  showSlide(currentSlide + delta);
}

function toggleAllSlides() {
  allMode = !allMode;
  var root = document.getElementById('reportRoot');
  var btnAll = document.getElementById('btnShowAll');
  if (allMode) {
    if (root) root.classList.add('all-mode');
    if (btnAll) btnAll.classList.add('active');
    var tabs = document.querySelectorAll('.tab-btn[data-tab]');
    for (var j = 0; j < tabs.length; j++) tabs[j].classList.remove('active');
  } else {
    showSlide(currentSlide);
  }
}

function clearReportSearch() {
  var inp = document.getElementById('reportSearch');
  if (inp) inp.value = '';
  filterReport();
}

function filterReport() {
  var inp = document.getElementById('reportSearch');
  var stEl = document.getElementById('searchStatus');
  var q = inp ? inp.value.trim().toLowerCase() : '';

  var cards = document.querySelectorAll('.card, .health-card');
  for (var c = 0; c < cards.length; c++) cards[c].classList.remove('search-hit');
  var rows = document.querySelectorAll('tbody tr');
  for (var r = 0; r < rows.length; r++) rows[r].style.display = '';

  if (!q) {
    if (stEl) stEl.style.display = 'none';
    if (allMode) {
      var root = document.getElementById('reportRoot');
      if (root) root.classList.add('all-mode');
    } else {
      showSlide(currentSlide);
    }
    return;
  }

  var rootEl = document.getElementById('reportRoot');
  if (rootEl) rootEl.classList.remove('all-mode');
  var panels = document.querySelectorAll('.slide-panel');
  var matchedSlides = 0;
  for (var i = 0; i < panels.length; i++) {
    var p = panels[i];
    var txt = (p.textContent || '').toLowerCase();
    if (txt.indexOf(q) >= 0) {
      p.classList.add('active');
      matchedSlides++;
      var localCards = p.querySelectorAll('.card, .health-card');
      for (var k = 0; k < localCards.length; k++) {
        if ((localCards[k].textContent || '').toLowerCase().indexOf(q) >= 0) {
          localCards[k].classList.add('search-hit');
        }
      }
      var localRows = p.querySelectorAll('tbody tr');
      for (var lr = 0; lr < localRows.length; lr++) {
        if ((localRows[lr].textContent || '').toLowerCase().indexOf(q) < 0) {
          localRows[lr].style.display = 'none';
        }
      }
    } else {
      p.classList.remove('active');
    }
  }
  if (stEl) {
    stEl.style.display = 'block';
    stEl.textContent = matchedSlides > 0
      ? ('FILTRO ATIVO: ' + matchedSlides + ' SECAO(OES) ENCONTRADA(S) PARA "' + q.toUpperCase() + '"')
      : ('NENHUMA OCORRENCIA ENCONTRADA PARA "' + q.toUpperCase() + '"');
  }
}

document.addEventListener('keydown', function(e) {
  var activeTag = document.activeElement ? document.activeElement.tagName : '';
  if (activeTag === 'INPUT' || activeTag === 'TEXTAREA') return;
  if (e.key === 'ArrowRight') stepSlide(1);
  else if (e.key === 'ArrowLeft') stepSlide(-1);
});

(function initCursorGlow() {
  var glow = document.getElementById('cursorGlow');
  if (!glow) return;
  if (window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  var tx = -999, ty = -999, cx = -999, cy = -999, rafId = 0, active = false;
  function tick() {
    var dx = tx - cx, dy = ty - cy;
    if (Math.abs(dx) < 0.25 && Math.abs(dy) < 0.25) {
      cx = tx; cy = ty;
      glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
      rafId = 0; return;
    }
    cx += dx * 0.14; cy += dy * 0.14;
    glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
    rafId = window.requestAnimationFrame(tick);
  }
  document.addEventListener('pointermove', function (e) {
    tx = e.clientX; ty = e.clientY;
    if (!active) {
      active = true; cx = tx; cy = ty;
      glow.style.transform = 'translate3d(' + cx.toFixed(1) + 'px,' + cy.toFixed(1) + 'px,0)';
      glow.classList.add('is-active');
    }
    if (!rafId) rafId = window.requestAnimationFrame(tick);
  }, { passive: true });
  function hideGlow() { active = false; glow.classList.remove('is-active'); }
  document.addEventListener('mouseleave', hideGlow);
  window.addEventListener('blur', hideGlow);
})();
</script>
</body>
</html>
"@

    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($HtmlPath, $htmlContent, $utf8Bom)
    Write-Ok "Relatorio HTML salvo: $HtmlPath"

    $csvHeader = "Data_Hora;Maquina;Usuario;Tipo_Estacao;Modo_Teste;Windows;Plano_Energia;CPU;Cores_Threads;RAM_GB;Disco_C_Tipo;GPU;VRAM_GB;Duracao_Seg;Score_Geral;Nota_Corporativo;Teto_Sustentavel_Pct;Reducoes_Carga;Estabilidade_Termica_Pct;CPU_Single_Score;CPU_Multi_Score;Raytrace_MRays;ImgFilter_MPs;AES_MBs;Erp_Score;GPU_3D_MaxTri;GPU_3D_FPS;RAM_Copy_GBs;RAM_Latencia_ns;Disco_Seq_Read_MBs;Disco_Seq_Write_MBs;Disco_4K_Read_IOPS;Disco_4K_Write_IOPS;Disco_4K_QD8_Read_IOPS;Disco_Misto_DB_IOPS;Pequenos_Arq_s;CSV_2M_Seg;JSONL_Seg;ZIP_15k_Extracao_Seg;Veredito_Planilhas;Veredito_Design_Video;Veredito_3D_CAD;Veredito_Dev_Banco;Limpeza_MB_Liberados;Otimizacao_Energia;GPU_OpenGL;FurBench_Score;FurBench_AvgFPS;FurBench_MaxNivel;FurBench_Reducoes;MultiAbas_Fluidez;MultiAbas_Browser_MB;FurMark2_Score;FurMark2_FPS;FurMark2_TempC;Recomendacao_Corporativa;Pico_CPU_C;Pico_GPU_C;Pico_SSD_C;Pico_Geral_C;Status_Termico;Fonte_Termica;Win7d_Status;Win7d_Desligamentos_Inesperados;Win7d_BSOD;Win7d_Termico;Win7d_Erros_Disco;Win7d_Erros_Video;Win7d_Crashes_App;Relatorio_HTML;Patrimonio;Setor;Tecnico;Win7d_WHEA;SSD_Saude;SSD_Vida_Util_Pct;SSD_Erros_SMART;Bateria_Saude_Pct;Bateria_Ciclos;RAM_Canal;TPM_Status;SecureBoot_Status;BitLocker_Status;Antivirus_Resumo;Rede_Link;Startup_Qtd;Service_Tag;BIOS_Versao_Data;RAM_Instalada_GB;RAM_Slots_Livres;Monitores_Qtd;Erros_PnP;MAC_Principal;VPN_Detectada;WiFi_Resumo;Rede_Jitter_ms;Rede_Perda_Pct;Bancada_Resumo"

    $csvLine = @(
        (Clean-CsvField $DataStr),
        (Clean-CsvField $Hostname),
        (Clean-CsvField $Usuario),
        (Clean-CsvField $TipoEstacao),
        (Clean-CsvField $ModoExecucao),
        (Clean-CsvField $OsCaption),
        (Clean-CsvField $PowerPlan),
        (Clean-CsvField $CpuName),
        "$CpuCores/$CpuThreads",
        (Fmt-Inv $RamTotalGB 1),
        (Clean-CsvField $DiskSummaryType),
        (Clean-CsvField $PrimaryGpuName),
        (Fmt-Inv $BestVramGB 1),
        (Fmt-Inv $TotalDurSec 1),
        $ScoreGeral,
        $ScoreCorporativo,
        (Fmt-Inv $stressSum.AvgLoadPct 1),
        $stressSum.ReductionsCount,
        (Fmt-Inv $stressSum.ThermalStabilityPct 1),
        $cpuSingle.Score,
        $cpuMulti.Score,
        (Fmt-Inv $rayRes.MegaRaysPerSec 2),
        (Fmt-Inv $imgRes.MegaPixelsPerSec 1),
        (Fmt-Inv $cryRes.AesMBs 1),
        $erpRes.Score,
        $gpu3dRes.MaxFluidTriangles,
        (Fmt-Inv $gpu3dRes.AvgFpsAtPeak 1),
        (Fmt-Inv $ramRes.CopyGBs 1),
        (Fmt-Inv $ramRes.LatencyNs 1),
        (Fmt-Inv $diskRes.SeqReadMBs 1),
        (Fmt-Inv $diskRes.SeqWriteMBs 1),
        $diskRes.RandReadIOPS,
        $diskRes.RandWriteIOPS,
        $diskRes.RandReadQd8IOPS,
        $diskRes.MixedDbIOPS,
        (Fmt-Inv $diskRes.SmallFilesPerSec 1),
        (Fmt-Inv $kitBench.CsvSeconds 2),
        (Fmt-Inv $kitBench.JsonlSeconds 2),
        (Fmt-Inv $kitBench.ZipExtractSeconds 2),
        $p1.Status,
        $p2.Status,
        $p3.Status,
        $p4.Status,
        (Fmt-Inv $CleanupSummary.TotalMBFreed 2),
        (Clean-CsvField $PowerActionStatus),
        (Clean-CsvField $(if ($furRes.Success) { $furRes.Renderer } else { $glProbe.Renderer })),
        $furRes.FurScore,
        (Fmt-Inv $furRes.AvgFps 1),
        $furRes.MaxLevel,
        $furRes.Reductions,
        $fluidezEff,
        (Fmt-Inv $realTabsRes.BrowserRamMB 1),
        $officialFurRes.Score,
        $officialFurRes.AvgFps,
        $officialFurRes.MaxTempC,
        (Clean-CsvField $ResumoUsoCorporativo),
        $(if ($ThermalSummary.PeakCpuC -ge 15.0) { Fmt-Inv $ThermalSummary.PeakCpuC 1 } else { "-1" }),
        $(if ($ThermalSummary.PeakGpuC -ge 15.0) { Fmt-Inv $ThermalSummary.PeakGpuC 1 } else { "-1" }),
        $(if ($ThermalSummary.PeakSsdC -ge 15.0) { Fmt-Inv $ThermalSummary.PeakSsdC 1 } else { "-1" }),
        $(if ($ThermalSummary.PeakOverallC -ge 15.0) { Fmt-Inv $ThermalSummary.PeakOverallC 1 } else { "-1" }),
        (Clean-CsvField $ThermalSummary.Status),
        (Clean-CsvField $ThermalSummary.SourcesLabel),
        (Clean-CsvField $WinHealth.Status),
        $WinHealth.UnexpectedShutdowns,
        $WinHealth.BsodCount,
        $WinHealth.ThermalShutdowns,
        $WinHealth.DiskErrors,
        $WinHealth.GpuTdrCount,
        $WinHealth.AppCrashes,
        (Clean-CsvField (Split-Path -Leaf $HtmlPath)),
        (Clean-CsvField $Patrimonio),
        (Clean-CsvField $Setor),
        (Clean-CsvField $Tecnico),
        $WinHealth.WheaErrors,
        (Clean-CsvField $StorageBat.DiskHealthStatus),
        $StorageBat.DiskRemainingLifePct,
        $StorageBat.DiskSmartErrors,
        $(if ($StorageBat.HasBattery -and $StorageBat.BatteryHealthPct -ge 0) { Fmt-Inv $StorageBat.BatteryHealthPct 1 } else { "-1" }),
        $StorageBat.BatteryCycles,
        (Clean-CsvField $Compliance.RamChannelStatus),
        (Clean-CsvField $Compliance.TpmStatus),
        (Clean-CsvField $Compliance.SecureBootStatus),
        (Clean-CsvField $Compliance.BitLockerStatus),
        (Clean-CsvField $Compliance.AvSummary),
        (Clean-CsvField $Compliance.NetLinkSummary),
        $Compliance.StartupCount,
        (Clean-CsvField $DeepInv.ServiceTag),
        (Clean-CsvField "$($DeepInv.BiosVersion) ($($DeepInv.BiosDate))"),
        (Fmt-Inv $DeepInv.RamInstalledGB 1),
        $DeepInv.RamFreeSlots,
        $DeepInv.Monitors.Count,
        $DeepInv.PnpErrors.Count,
        (Clean-CsvField $DeepInv.MacPrincipal),
        (Clean-CsvField $DeepInv.VpnResumo),
        (Clean-CsvField $DeepInv.WifiResumo),
        (Fmt-Inv $DeepInv.ExtJitterMs 1),
        (Fmt-Inv $DeepInv.ExtLossPct 1),
        (Clean-CsvField $DeepInv.BenchSummary)
    ) -join ";"

    $null = Append-FuryCsvRow -CsvPath $CsvOutPath -CsvHeader $csvHeader -CsvLine $csvLine -Stamp $Stamp
    Write-Ok "Linha adicionada ao comparativo CSV (98 KPIs): $CsvOutPath"

    $DashboardPath = Join-Path $OutDir "DASHBOARD_FURYBENCH.html"
    try {
        Update-FuryBenchDashboard -CsvPath $CsvOutPath -DashboardPath $DashboardPath
        Write-Ok "Dashboard Geral Offline atualizado: $DashboardPath"
    } catch {
        Write-Warn "Nao foi possivel atualizar Dashboard Geral: $($_.Exception.Message)"
    }

    Sync-CentralShareAndNotify -PastaCentral $PastaCentral -LocalHtmlPath $HtmlPath -CsvHeader $csvHeader `
        -CsvLine $csvLine -Stamp $Stamp -WebhookUrl $WebhookUrl -Hostname $Hostname -Patrimonio $Patrimonio `
        -Setor $Setor -Tecnico $Tecnico -TipoEstacao $TipoEstacao -ModoExecucao $ModoExecucao `
        -ScoreGeral $ScoreGeral -WinHealth $WinHealth -ThermalSummary $ThermalSummary `
        -StorageBat $StorageBat -Compliance $Compliance -AlertarSempre ([bool]$AlertarSempre)

    if (-not $NoBrowser) {
        try {
            Write-Info "Abrindo relatorio HTML no navegador padrao..."
            Start-Process $HtmlPath
        } catch {
            Write-Warn "Nao foi possivel abrir o navegador automaticamente. Abra manualmente: $HtmlPath"
        }
    }

} finally {
    Close-ThermalMonitor -State $ThermalState
    if ($stressEngine -ne $null) {
        try { $stressEngine.Stop() } catch { }
        try { $stressEngine.Dispose() } catch { }
    }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    for ($attempt = 1; $attempt -le 4; $attempt++) {
        if (Test-Path $TempBench) {
            try {
                Remove-Item -Path $TempBench -Recurse -Force -ErrorAction Stop
                break
            } catch {
                Start-Sleep -Milliseconds 350
            }
        }
    }
}
