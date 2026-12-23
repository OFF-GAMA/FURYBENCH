param(
    [switch]$TestLoadOnly
)

$ErrorActionPreference = "Stop"

$ScriptDir     = $PSScriptRoot
if ([string]::IsNullOrEmpty($ScriptDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$KitRoot       = Split-Path -Parent $ScriptDir
$BenchScript   = Join-Path $ScriptDir "benchmark.ps1"
$PrepScript    = Join-Path $ScriptDir "preparar_kit.ps1"
$ResDir        = Join-Path $KitRoot "resultados"
$DashboardHtml = Join-Path $ResDir "DASHBOARD_FURYBENCH.html"
$FurGuiExe     = Join-Path $KitRoot "ferramentas\FurMark\FurMark_GUI.exe"
$FurCliExe     = Join-Path $KitRoot "ferramentas\FurMark\furmark.exe"
$LhmExe        = Join-Path $KitRoot "ferramentas\LibreHardwareMonitor\LibreHardwareMonitor.exe"
$LhmDll        = Join-Path $KitRoot "ferramentas\LibreHardwareMonitor\LibreHardwareMonitorLib.dll"
$SelfScript    = $MyInvocation.MyCommand.Path
$ConfigFile    = Join-Path $ScriptDir "furybench_config.json"
$LegacyConfig  = Join-Path $KitRoot "furybench_config.json"
$AppDataConfig = Join-Path (Join-Path $env:APPDATA "FURYBENCH PRO") "furybench_config.json"

function Test-PawnIoInstalled {
    if (Test-Path "$env:ProgramFiles\PawnIO\PawnIO.sys") { return $true }
    if (Test-Path "$env:SystemRoot\System32\drivers\PawnIO.sys") { return $true }
    if (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\PawnIO") { return $true }
    try {
        if (Get-Service -Name "PawnIO*" -ErrorAction SilentlyContinue) { return $true }
    } catch { }
    return $false
}

function Load-FuryLauncherConfig {
    $def = [pscustomobject]@{
        TecnicoPadrao = ""
        PastaCentral  = ""
        WebhookUrl    = ""
        UrlPesados    = ""
        AlertarSempre = $false
    }
    $pathToRead = if (Test-Path -LiteralPath $ConfigFile) { $ConfigFile } elseif (Test-Path -LiteralPath $LegacyConfig) { $LegacyConfig } elseif (Test-Path -LiteralPath $AppDataConfig) { $AppDataConfig } else { "" }
    if ($pathToRead) {
        try {
            $raw = Get-Content -LiteralPath $pathToRead -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($raw) {
                if ($null -ne $raw.TecnicoPadrao) { $def.TecnicoPadrao = [string]$raw.TecnicoPadrao }
                if ($null -ne $raw.PastaCentral)  { $def.PastaCentral  = [string]$raw.PastaCentral }
                if ($null -ne $raw.WebhookUrl)    { $def.WebhookUrl    = [string]$raw.WebhookUrl }
                if ($null -ne $raw.UrlPesados)    { $def.UrlPesados    = [string]$raw.UrlPesados }
                if ($null -ne $raw.AlertarSempre) { $def.AlertarSempre = [bool]$raw.AlertarSempre }
            }
        } catch { }
    }
    return $def
}

function Get-KitStatusSnapshot {
    $furOk  = Test-Path -LiteralPath $FurCliExe
    $lhmOk  = Test-Path -LiteralPath $LhmDll
    $pawnOk = Test-PawnIoInstalled

    $arqDir = Join-Path $KitRoot "arquivos_pesados"
    $csvP   = Join-Path $arqDir "01_planilhas_e_dados\dados_vendas_2M_linhas.csv"
    $jsonlP = Join-Path $arqDir "04_dev_banco_e_compactacao\dataset_logs_json_250MB.jsonl"
    $zipP   = Join-Path $arqDir "04_dev_banco_e_compactacao\projeto_dev_15000_arquivos.zip"
    $tifP   = Join-Path $arqDir "02_design_imagem_e_video\imagem_ultra_alta_res_12000x8000.tif"
    $mp4P   = Join-Path $arqDir "02_design_imagem_e_video\video_4k_60fps_alto_bitrate.mp4"
    $binP   = Join-Path $arqDir "02_design_imagem_e_video\video_4k_streaming_pesado_270MB.bin"

    $coreOk = (Test-Path $csvP) -and (Test-Path $jsonlP) -and (Test-Path $zipP) -and (Test-Path $tifP) -and ((Test-Path $mp4P) -or (Test-Path $binP))
    $cnt = 0
    $candidates = @(
        $csvP,
        (Join-Path $arqDir "01_planilhas_e_dados\planilha_financeira_pesada.xlsx"),
        $tifP,
        (Join-Path $arqDir "02_design_imagem_e_video\arte_vetorial_complexa_100k_objetos.svg"),
        (Join-Path $arqDir "02_design_imagem_e_video\catalogo_pesado_50_paginas_alta_res.pdf"),
        (Join-Path $arqDir "03_3d_arquitetura_e_cad\modelo_3d_alta_densidade_1_5M_triangulos.stl"),
        (Join-Path $arqDir "03_3d_arquitetura_e_cad\cena_arquitetura_complexa.obj"),
        (Join-Path $arqDir "03_3d_arquitetura_e_cad\planta_industrial_pesada_200k_entidades.dxf"),
        $jsonlP,
        $zipP,
        (Join-Path $arqDir "04_dev_banco_e_compactacao\banco_erp_empresa.sqlite")
    )
    foreach ($f in $candidates) { if ((Test-Path $f) -and ((Get-Item $f).Length -gt 1024)) { $cnt++ } }
    if (((Test-Path $mp4P) -and ((Get-Item $mp4P).Length -gt 1024)) -or ((Test-Path $binP) -and ((Get-Item $binP).Length -gt 1024))) { $cnt++ }

    $gb = 0.0
    if (Test-Path $arqDir) {
        try {
            $m = Get-ChildItem -LiteralPath $arqDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum
            if ($m -and $m.Sum) { $gb = [Math]::Round($m.Sum / 1GB, 2) }
        } catch { }
    }

    return [pscustomobject]@{
        FurInstalled    = $furOk
        LhmInstalled    = $lhmOk
        ToolsReady      = ($furOk -and $lhmOk)
        PawnIoInstalled = $pawnOk
        CoreHeavyOk     = $coreOk
        HeavyCount      = $cnt
        HeavyGB         = $gb
    }
}

function Get-HubHardwareHealthSnapshot {
    param([bool]$IsAdmin)

    # 1. CPU
    $cpuName = "Processador Windows"
    $cpuCores = 0; $cpuThreads = 0; $cpuCurMhz = 0; $cpuMaxMhz = 0; $cpuLoad = 0
    $cpuTempTxt = "Monitorada no ensaio"
    $cpuStatus = "OPERACIONAL"
    $cpuStatusColor = "#22C55E"
    try {
        $cpus = @(Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop)
        if ($cpus.Count -gt 0) {
            $c0 = $cpus[0]
            $cpuName = ($c0.Name -replace '\s+', ' ').Trim()
            foreach ($c in $cpus) {
                if ($c.NumberOfCores) { $cpuCores += [int]$c.NumberOfCores }
                if ($c.NumberOfLogicalProcessors) { $cpuThreads += [int]$c.NumberOfLogicalProcessors }
                if ($c.CurrentClockSpeed -gt $cpuCurMhz) { $cpuCurMhz = [int]$c.CurrentClockSpeed }
                if ($c.MaxClockSpeed -gt $cpuMaxMhz) { $cpuMaxMhz = [int]$c.MaxClockSpeed }
            }
            $loads = @($cpus | Where-Object { $_.LoadPercentage -ne $null } | ForEach-Object { [double]$_.LoadPercentage })
            if ($loads.Count -gt 0) { $cpuLoad = [int][Math]::Round(($loads | Measure-Object -Average).Average, 0) }
        }
    } catch { }
    if ($cpuLoad -ge 85) {
        $cpuStatus = "CARGA ELEVADA ($cpuLoad%)"
        $cpuStatusColor = "#EAB308"
    }
    try {
        $tz = @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop)
        $bestC = -1.0
        foreach ($z in $tz) {
            if ($z.CurrentTemperature -gt 0) {
                $tc = ([double]$z.CurrentTemperature / 10.0) - 273.15
                if ($tc -ge 15.0 -and $tc -le 120.0 -and $tc -gt $bestC) { $bestC = [Math]::Round($tc, 1) }
            }
        }
        if ($bestC -ge 15.0) { $cpuTempTxt = "$bestC C (ACPI)" }
    } catch { }

    # 2. Memoria RAM
    $ramTotalGb = 0.0; $ramFreeGb = 0.0; $ramUsedPct = 0
    $sticks = 0; $totalSlots = 0; $ramSpd = 0
    $ramTopology = "Topologia nao identificada"
    $ramStatus = "SAUDAVEL"
    $ramStatusColor = "#22C55E"
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop | Select-Object -First 1
        if ($os -and $os.TotalVisibleMemorySize -gt 0) {
            $totKb = [double]$os.TotalVisibleMemorySize
            $freeKb = [double]$os.FreePhysicalMemory
            $ramTotalGb = [Math]::Round($totKb / 1MB, 1)
            $ramFreeGb  = [Math]::Round($freeKb / 1MB, 1)
            $ramUsedPct = [int][Math]::Round((($totKb - $freeKb) / $totKb) * 100.0, 0)
        }
    } catch { }
    try {
        $mems = @(Get-CimInstance -ClassName Win32_PhysicalMemory -ErrorAction Stop)
        $sticks = $mems.Count
        foreach ($m in $mems) {
            if ($m.ConfiguredClockSpeed -gt $ramSpd) { $ramSpd = [int]$m.ConfiguredClockSpeed }
            elseif ($m.Speed -gt $ramSpd) { $ramSpd = [int]$m.Speed }
        }
        $arr = Get-CimInstance -ClassName Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($arr -and $arr.MemoryDevices) { $totalSlots = [int]$arr.MemoryDevices }
        if ($sticks -eq 1 -and $totalSlots -ge 2) {
            $ramTopology = "SINGLE-CHANNEL (1/$totalSlots slots)"
            $ramStatus = "ATENCAO (SINGLE-CHANNEL)"
            $ramStatusColor = "#EAB308"
        } elseif ($sticks -ge 2) {
            $slotsStr = if ($totalSlots -gt 0) { "$sticks/$totalSlots" } else { "$sticks" }
            $ramTopology = "DUAL/MULTI-CHANNEL ($slotsStr slots)"
        } elseif ($sticks -eq 1) {
            $ramTopology = "1 modulo ($totalSlots slot)"
        }
    } catch { }
    if ($ramTotalGb -gt 0 -and $ramTotalGb -lt 7.5) {
        $ramStatus = "CAPACIDADE LIMITADA (<8 GB)"
        $ramStatusColor = "#EF4444"
    } elseif ($ramUsedPct -ge 85 -and $ramStatus -eq "SAUDAVEL") {
        $ramStatus = "USO ELEVADO ($ramUsedPct%)"
        $ramStatusColor = "#EAB308"
    }

    # 3. Disco / SSD SMART
    $diskName = "Unidade Principal"
    $diskBus = "N/D"
    $diskSmartHealth = "SAUDAVEL"
    $diskLifePct = -1
    $diskSmartErrs = 0
    $diskUsedPct = 0
    $diskFreeGb = 0.0
    $diskTotalGb = 0.0
    $diskStatus = "SAUDAVEL"
    $diskStatusColor = "#22C55E"
    try {
        $cdrv = [System.IO.DriveInfo]::new("C:\")
        if ($cdrv.IsReady -and $cdrv.TotalSize -gt 0) {
            $diskTotalGb = [Math]::Round($cdrv.TotalSize / 1GB, 0)
            $diskFreeGb  = [Math]::Round($cdrv.AvailableFreeSpace / 1GB, 1)
            $diskUsedPct = [int][Math]::Round((($cdrv.TotalSize - $cdrv.AvailableFreeSpace) / $cdrv.TotalSize) * 100.0, 0)
        }
    } catch { }
    try {
        $pds = @(Get-PhysicalDisk -ErrorAction Stop)
        if ($pds.Count -gt 0) {
            $pd0 = $pds[0]
            $diskName = ([string]$pd0.FriendlyName).Trim()
            $diskBus  = if ($pd0.BusType) { [string]$pd0.BusType } else { [string]$pd0.MediaType }
            foreach ($pd in $pds) {
                $h = [string]$pd.HealthStatus
                if ($h -and $h -notin @('Healthy', 'Unknown', '')) {
                    $diskSmartHealth = "CRITICO ($h)"
                    $diskStatus = "CRITICO"
                    $diskStatusColor = "#EF4444"
                }
                try {
                    $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop
                    if ($rc) {
                        if ($rc.Wear -ne $null -and [double]$rc.Wear -ge 0 -and [double]$rc.Wear -le 100) {
                            $lp = [int][Math]::Round([Math]::Max(0.0, 100.0 - [double]$rc.Wear), 0)
                            if ($diskLifePct -lt 0 -or $lp -lt $diskLifePct) { $diskLifePct = $lp }
                        }
                        if ($rc.ReadErrorsTotal -ne $null) { $diskSmartErrs += [int]$rc.ReadErrorsTotal }
                        if ($rc.WriteErrorsTotal -ne $null) { $diskSmartErrs += [int]$rc.WriteErrorsTotal }
                    }
                } catch { }
            }
        }
    } catch { }
    if ($diskSmartErrs -gt 0 -or ($diskLifePct -ge 0 -and $diskLifePct -lt 20)) {
        $diskStatus = "CRITICO"
        $diskStatusColor = "#EF4444"
    } elseif ($diskLifePct -ge 0 -and $diskLifePct -lt 45 -and $diskStatus -ne "CRITICO") {
        $diskStatus = "ATENCAO ($diskLifePct% VIDA)"
        $diskStatusColor = "#EAB308"
    } elseif ($diskUsedPct -ge 90 -and $diskStatus -eq "SAUDAVEL") {
        $diskStatus = "ESPACO CRITICO ($diskUsedPct%)"
        $diskStatusColor = "#EAB308"
    }

    # 4. Bateria & Energia + Chassi
    $detectedType = "Desktop"
    $powerPlan = "Padrao Windows"
    try {
        $scheme = (& powercfg /getactivescheme 2>$null) -join " "
        if ($scheme -match '\(([^)]+)\)\s*$') { $powerPlan = $Matches[1].Trim() }
    } catch { }

    $batHealthPct = -1.0
    $batCycles = -1
    $batDesignMwh = 0
    $batFullMwh = 0
    $batChargePct = -1
    $batOnAc = $true
    $batHeadline = "ALIMENTACAO AC DIRETA"
    $batDetail = "Estacao fixa | Plano: $powerPlan"
    $batStatus = "OPERACIONAL (AC)"
    $batStatusColor = "#22C55E"
    $batBarPct = 100

    $bats = @()
    $isLap = $false
    try {
        $bats = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
        $enc  = @(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue)
        $codes = @()
        foreach ($e in $enc) { if ($e.ChassisTypes) { $codes += $e.ChassisTypes } }
        $laptopCodes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
        $isLap = ($codes | Where-Object { $_ -in $laptopCodes }).Count -gt 0
    } catch { }

    if ($bats.Count -gt 0 -or $isLap) {
        $detectedType = "Notebook"
        if ($bats.Count -gt 0) {
            $b0 = $bats[0]
            if ($b0.EstimatedChargeRemaining -ne $null) { $batChargePct = [int]$b0.EstimatedChargeRemaining }
            $batOnAc = ($b0.BatteryStatus -in @(2, 6, 7, 8, 9))
            $acStr = if ($batOnAc) { "Conectado (AC)" } else { "Em Bateria (DC)" }

            $tmpXml = Join-Path $env:TEMP ("fb_hub_bat_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".xml")
            try {
                $null = & powercfg /batteryreport /xml /output "$tmpXml" 2>$null
                if (Test-Path -LiteralPath $tmpXml) {
                    [xml]$bXml = Get-Content -LiteralPath $tmpXml -Raw -Encoding UTF8
                    $batsXml = @($bXml.BatteryReport.Batteries.Battery)
                    $sumDes = 0.0; $sumFul = 0.0; $maxCyc = -1
                    foreach ($bx in $batsXml) {
                        $dc = 0.0; $fc = 0.0; $cy = -1
                        $null = [double]::TryParse([string]$bx.DesignCapacity, [ref]$dc)
                        $null = [double]::TryParse([string]$bx.FullChargeCapacity, [ref]$fc)
                        $null = [int]::TryParse([string]$bx.CycleCount, [ref]$cy)
                        if ($dc -gt 0 -and $fc -gt 0) { $sumDes += $dc; $sumFul += $fc }
                        if ($cy -gt $maxCyc) { $maxCyc = $cy }
                    }
                    if ($sumDes -gt 0 -and $sumFul -gt 0) {
                        $batDesignMwh = [int]$sumDes
                        $batFullMwh   = [int]$sumFul
                        $batHealthPct = [Math]::Round([Math]::Min(100.0, ($sumFul / $sumDes) * 100.0), 1)
                    }
                    if ($maxCyc -ge 0) { $batCycles = $maxCyc }
                }
            } catch {
            } finally {
                if (Test-Path -LiteralPath $tmpXml) { Remove-Item -LiteralPath $tmpXml -Force -ErrorAction SilentlyContinue }
            }

            if ($batHealthPct -lt 0) {
                try {
                    $bStat = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop)
                    $bFull = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop)
                    $bCyc  = @(Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount -ErrorAction SilentlyContinue)
                    if ($bStat.Count -gt 0 -and $bFull.Count -gt 0 -and $bStat[0].DesignedCapacity -gt 0) {
                        $batDesignMwh = [int]$bStat[0].DesignedCapacity
                        $batFullMwh   = [int]$bFull[0].FullChargedCapacity
                        $batHealthPct = [Math]::Round([Math]::Min(100.0, ([double]$batFullMwh / [double]$batDesignMwh) * 100.0), 1)
                    }
                    if ($bCyc.Count -gt 0 -and $bCyc[0].CycleCount -ne $null) { $batCycles = [int]$bCyc[0].CycleCount }
                } catch { }
            }

            if ($batHealthPct -ge 80.0) { $batStatus = "SAUDAVEL ($batHealthPct%)"; $batStatusColor = "#22C55E" }
            elseif ($batHealthPct -ge 60.0) { $batStatus = "DESGASTE MODERADO"; $batStatusColor = "#EAB308" }
            elseif ($batHealthPct -ge 0.0) { $batStatus = "SUBSTITUICAO RECOMENDADA"; $batStatusColor = "#EF4444" }
            else { $batStatus = if ($batOnAc) { "CARGA $batChargePct% (AC)" } else { "EM BATERIA ($batChargePct%)" }; $batStatusColor = "#3B82F6" }

            $batHeadline = if ($batHealthPct -ge 0) { "$batHealthPct% DE SAUDE | CARGA $batChargePct%" } else { "CARGA ATUAL: $batChargePct% ($acStr)" }
            $capStr = if ($batDesignMwh -gt 0) { "$batFullMwh / $batDesignMwh mWh" } else { "Capacidade N/D" }
            $cycStr = if ($batCycles -ge 0) { "$batCycles ciclos" } else { "Ciclos N/D" }
            $batDetail = "$acStr | $capStr | $cycStr | Plano: $powerPlan"
            $batBarPct = if ($batHealthPct -ge 0) { [int][Math]::Round($batHealthPct, 0) } elseif ($batChargePct -ge 0) { $batChargePct } else { 50 }
        } else {
            $batHeadline = "CHASSI PORTATIL (BATERIA AUSENTE)"
            $batDetail = "Sem bateria detectada | Plano: $powerPlan"
            $batStatus = "BATERIA NAO DETECTADA"
            $batStatusColor = "#EAB308"
            $batBarPct = 0
        }
    }

    return [pscustomobject]@{
        DetectedType    = $detectedType
        PowerPlan       = $powerPlan
        CpuName         = $cpuName
        CpuCores        = $cpuCores
        CpuThreads      = $cpuThreads
        CpuCurMhz       = $cpuCurMhz
        CpuMaxMhz       = $cpuMaxMhz
        CpuLoad         = $cpuLoad
        CpuTempTxt      = $cpuTempTxt
        CpuStatus       = $cpuStatus
        CpuStatusColor  = $cpuStatusColor
        RamTotalGB      = $ramTotalGb
        RamFreeGB       = $ramFreeGb
        RamUsedPct      = $ramUsedPct
        RamSpeedMhz     = $ramSpd
        RamTopology     = $ramTopology
        RamStatus       = $ramStatus
        RamStatusColor  = $ramStatusColor
        DiskName        = $diskName
        DiskBus         = $diskBus
        DiskSmartHealth = $diskSmartHealth
        DiskLifePct     = $diskLifePct
        DiskSmartErrs   = $diskSmartErrs
        DiskFreeGB      = $diskFreeGb
        DiskTotalGB     = $diskTotalGb
        DiskUsedPct     = $diskUsedPct
        DiskStatus      = $diskStatus
        DiskStatusColor = $diskStatusColor
        BatHeadline     = $batHeadline
        BatDetail       = $batDetail
        BatStatus       = $batStatus
        BatStatusColor  = $batStatusColor
        BatBarPct       = $batBarPct
        BatOnAc         = $batOnAc
    }
}

$script:IsAdmin = $false
try {
    $script:IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

$script:Cfg = Load-FuryLauncherConfig
$script:Kit = Get-KitStatusSnapshot
$script:Hw  = Get-HubHardwareHealthSnapshot -IsAdmin $script:IsAdmin

$Hostname = $env:COMPUTERNAME
$GpuName  = "Controlador Grafico"
try {
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name })
    if ($gpus.Count -gt 0) {
        $ded = $gpus | Where-Object { $_.Name -match "NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|Intel Arc" } | Select-Object -First 1
        $GpuName = if ($ded) { $ded.Name.Trim() } else { $gpus[0].Name.Trim() }
    }
} catch { }

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase, System.Xaml

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="FURYBENCH PRO v5.0 — Central de Diagnostico e Homologacao Corporativa"
        Width="1160" Height="790" MinWidth="1020" MinHeight="700"
        WindowStartupLocation="CenterScreen"
        Background="#121316" Foreground="#F2F1EE" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#F2F1EE"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Margin" Value="0,5,18,5"/>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Background" Value="#101014"/>
      <Setter Property="Foreground" Value="#F2F1EE"/>
      <Setter Property="Padding" Value="8,6"/>
    </Style>
    <Style x:Key="HudTabActive" TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#0B0B0C"/>
      <Setter Property="BorderBrush" Value="#FFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Padding" Value="12,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="HudTabIdle" TargetType="Button">
      <Setter Property="Background" Value="#121316"/>
      <Setter Property="Foreground" Value="#9B9A9A"/>
      <Setter Property="BorderBrush" Value="#2A2B30"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Padding" Value="12,8"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ArtBtnSecondary" TargetType="Button">
      <Setter Property="Background" Value="#121316"/>
      <Setter Property="Foreground" Value="#F2F1EE"/>
      <Setter Property="BorderBrush" Value="#626266"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Padding" Value="13,9"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
    <Style x:Key="ArtBtnPrimary" TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="Foreground" Value="#0B0B0C"/>
      <Setter Property="BorderBrush" Value="#FFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="FontFamily" Value="Consolas"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontSize" Value="11.5"/>
      <Setter Property="Padding" Value="18,10"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- BARRA SUPERIOR DE NAVEGACAO E PESQUISA (ESTILO ARTCRAFT) -->
    <Border Grid.Row="0" Background="#0A0B0D" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="18,10">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="330"/>
        </Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,18,0">
          <Border Background="#FFFFFF" Width="28" Height="28" Margin="0,0,10,0">
            <TextBlock Text="FB" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="13" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <StackPanel VerticalAlignment="Center">
            <TextBlock Text="FURYBENCH PRO // v5.0" FontFamily="Consolas" FontWeight="Bold" FontSize="12" Foreground="#FFFFFF"/>
            <TextBlock Name="TxtDetectedBadge" Text="ESTACAO // ..." FontFamily="Consolas" FontSize="10" Foreground="#74AAFF"/>
          </StackPanel>
        </StackPanel>

        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
          <Button Name="BtnNav0" Content="01 SAUDE" Style="{StaticResource HudTabActive}" Margin="0,0,4,0"/>
          <Button Name="BtnNav1" Content="02 ENSAIO" Style="{StaticResource HudTabIdle}" Margin="0,0,4,0"/>
          <Button Name="BtnNav2" Content="03 PARAMETROS" Style="{StaticResource HudTabIdle}" Margin="0,0,4,0"/>
          <Button Name="BtnNav3" Content="04 ATIVO &amp; REDE" Style="{StaticResource HudTabIdle}"/>
        </StackPanel>

        <TextBlock Name="TxtHwSummary" Grid.Column="2" Text="" FontFamily="Consolas" FontSize="10.5" Foreground="#9B9A9A" VerticalAlignment="Center" Margin="14,0" TextTrimming="CharacterEllipsis"/>

        <Grid Grid.Column="3" VerticalAlignment="Center">
          <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Height="34">
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <TextBlock Grid.Column="0" Text="BUSCA" FontFamily="Consolas" FontSize="10" Foreground="#74AAFF" FontWeight="Bold" VerticalAlignment="Center" Margin="9,0,6,0"/>
              <Grid Grid.Column="1">
                <TextBlock Name="TxtSearchPlaceholder" Text="Modulo, sensor, parametro... (Ctrl+F)" FontFamily="Segoe UI" FontSize="11.5" Foreground="#6F7075" VerticalAlignment="Center" IsHitTestVisible="False"/>
                <TextBox Name="TxtSearch" Background="Transparent" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderThickness="0" VerticalContentAlignment="Center" FontSize="12" Padding="0,2"/>
              </Grid>
              <Button Name="BtnClearSearch" Grid.Column="2" Content="X" Width="26" Background="Transparent" Foreground="#9B9A9A" BorderThickness="0" FontFamily="Consolas" FontWeight="Bold" Cursor="Hand" Visibility="Collapsed"/>
            </Grid>
          </Border>
        </Grid>
      </Grid>
    </Border>

    <!-- VIEWPORT DE SLIDES + PAINEL DE RESULTADOS DA BUSCA -->
    <Grid Grid.Row="1" Margin="18,14,18,14">

      <!-- SLIDE 0: 01 / TELEMETRIA E SAUDE DE HARDWARE -->
      <Grid Name="Slide0" Visibility="Visible">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="0,0,0,10" Margin="0,0,0,12">
          <Grid>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="01 / TELEMETRIA E SAUDE DE HARDWARE" FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#F2F1EE"/>
              <TextBlock Text="  —  INSPECAO EM TEMPO REAL" FontFamily="Consolas" FontSize="11" Foreground="#6F7075"/>
            </StackPanel>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
              <Button Name="BtnRefreshHealth" Content="ATUALIZAR TELEMETRIA" Style="{StaticResource ArtBtnSecondary}" Padding="10,5" FontSize="10.5" Margin="0,0,12,0"/>
              <TextBlock Text="SLIDE 1 / 4" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" VerticalAlignment="Center"/>
            </StackPanel>
          </Grid>
        </Border>

        <!-- GRID 2x2 ARTCRAFT CARDS: CPU, RAM, DISCO SMART, BATERIA & ENERGIA -->
        <Grid Grid.Row="1">
          <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>

          <!-- CARD 01: CPU -->
          <Border Name="CardCpu" Grid.Row="0" Grid.Column="0" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="18" Margin="0,0,8,8">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <Border Background="#3B82F6" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="01" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="PROCESSADOR (CPU)" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="7,2" HorizontalAlignment="Right">
                  <TextBlock Name="TxtCpuHealthBadge" Text="OPERACIONAL" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#22C55E"/>
                </Border>
              </Grid>
              <StackPanel Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,8">
                <TextBlock Name="TxtCpuHealthModel" Text="Carregando CPU..." FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" TextTrimming="CharacterEllipsis"/>
                <TextBlock Name="TxtCpuHealthVal" Text="Nucleos / Threads | Clock" FontFamily="Consolas" FontSize="12" Foreground="#74AAFF" Margin="0,5,0,4"/>
                <TextBlock Name="TxtCpuHealthSub" Text="Temperatura / Utilizacao" FontSize="12" Foreground="#9B9A9A" TextWrapping="Wrap"/>
              </StackPanel>
              <StackPanel Grid.Row="2">
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="UTILIZACAO ATUAL" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
                  <TextBlock Name="TxtCpuBarLabel" Text="0%" FontFamily="Consolas" FontSize="9.5" Foreground="#F2F1EE" HorizontalAlignment="Right"/>
                </Grid>
                <ProgressBar Name="PbCpuLoad" Height="6" Minimum="0" Maximum="100" Value="0" Background="#060607" Foreground="#3B82F6" BorderBrush="#2A2B30" BorderThickness="1"/>
              </StackPanel>
            </Grid>
          </Border>

          <!-- CARD 02: MEMORIA RAM -->
          <Border Name="CardRam" Grid.Row="0" Grid.Column="1" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="18" Margin="8,0,0,8">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <Border Background="#F96E46" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="02" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="MEMORIA RAM" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="7,2" HorizontalAlignment="Right">
                  <TextBlock Name="TxtRamHealthBadge" Text="SAUDAVEL" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#22C55E"/>
                </Border>
              </Grid>
              <StackPanel Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,8">
                <TextBlock Name="TxtRamHealthVal" Text="0 GB Total" FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" TextTrimming="CharacterEllipsis"/>
                <TextBlock Name="TxtRamHealthTopo" Text="Topologia de canal" FontFamily="Consolas" FontSize="12" Foreground="#F96E46" Margin="0,5,0,4"/>
                <TextBlock Name="TxtRamHealthSub" Text="Disponibilidade e frequencia" FontSize="12" Foreground="#9B9A9A" TextWrapping="Wrap"/>
              </StackPanel>
              <StackPanel Grid.Row="2">
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="OCUPACAO ATUAL" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
                  <TextBlock Name="TxtRamBarLabel" Text="0%" FontFamily="Consolas" FontSize="9.5" Foreground="#F2F1EE" HorizontalAlignment="Right"/>
                </Grid>
                <ProgressBar Name="PbRamLoad" Height="6" Minimum="0" Maximum="100" Value="0" Background="#060607" Foreground="#F96E46" BorderBrush="#2A2B30" BorderThickness="1"/>
              </StackPanel>
            </Grid>
          </Border>

          <!-- CARD 03: DISCO / SMART -->
          <Border Name="CardDisk" Grid.Row="1" Grid.Column="0" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="18" Margin="0,8,8,0">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <Border Background="#9B7BFF" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="03" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="DISCO / SSD SMART" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="7,2" HorizontalAlignment="Right">
                  <TextBlock Name="TxtDiskHealthBadge" Text="SAUDAVEL" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#22C55E"/>
                </Border>
              </Grid>
              <StackPanel Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,8">
                <TextBlock Name="TxtDiskHealthVal" Text="Unidade C:" FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" TextTrimming="CharacterEllipsis"/>
                <TextBlock Name="TxtDiskSmartLine" Text="SMART &amp; Desgaste" FontFamily="Consolas" FontSize="12" Foreground="#C4B5FD" Margin="0,5,0,4"/>
                <TextBlock Name="TxtDiskHealthSub" Text="Capacidade e disponibilidade" FontSize="12" Foreground="#9B9A9A" TextWrapping="Wrap"/>
              </StackPanel>
              <StackPanel Grid.Row="2">
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="OCUPACAO UNIDADE C:" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
                  <TextBlock Name="TxtDiskBarLabel" Text="0%" FontFamily="Consolas" FontSize="9.5" Foreground="#F2F1EE" HorizontalAlignment="Right"/>
                </Grid>
                <ProgressBar Name="PbDiskLoad" Height="6" Minimum="0" Maximum="100" Value="0" Background="#060607" Foreground="#9B7BFF" BorderBrush="#2A2B30" BorderThickness="1"/>
              </StackPanel>
            </Grid>
          </Border>

          <!-- CARD 04: BATERIA & ENERGIA -->
          <Border Name="CardBat" Grid.Row="1" Grid.Column="1" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="18" Margin="8,8,0,0">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <Grid Grid.Row="0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <Border Background="#EAB308" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="04" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="BATERIA &amp; ENERGIA" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="7,2" HorizontalAlignment="Right">
                  <TextBlock Name="TxtBatHealthBadge" Text="OPERACIONAL" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#22C55E"/>
                </Border>
              </Grid>
              <StackPanel Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,8">
                <TextBlock Name="TxtBatHealthVal" Text="Verificando alimentacao..." FontSize="17" FontWeight="SemiBold" Foreground="#FFFFFF" TextTrimming="CharacterEllipsis"/>
                <TextBlock Name="TxtBatHealthSub" Text="Capacidade / Plano de energia" FontFamily="Consolas" FontSize="11.5" Foreground="#FDE047" Margin="0,5,0,4" TextWrapping="Wrap"/>
                <TextBlock Name="TxtBatHealthNote" Text="Status de carga e ciclos" FontSize="12" Foreground="#9B9A9A" TextWrapping="Wrap"/>
              </StackPanel>
              <StackPanel Grid.Row="2">
                <Grid Margin="0,0,0,4">
                  <TextBlock Text="SAUDE / DISPONIBILIDADE ENERGETICA" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
                  <TextBlock Name="TxtBatBarLabel" Text="100%" FontFamily="Consolas" FontSize="9.5" Foreground="#F2F1EE" HorizontalAlignment="Right"/>
                </Grid>
                <ProgressBar Name="PbBatHealth" Height="6" Minimum="0" Maximum="100" Value="100" Background="#060607" Foreground="#EAB308" BorderBrush="#2A2B30" BorderThickness="1"/>
              </StackPanel>
            </Grid>
          </Border>
        </Grid>

        <!-- FAIXA INFERIOR DE PRONTIDAO DO AMBIENTE -->
        <Border Grid.Row="2" Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="14,10" Margin="0,12,0,0">
          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0">
              <TextBlock Text="PRIVILEGIO DE SESSAO" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
              <TextBlock Name="TxtPrivStatus" Text="CONTA PADRAO" FontFamily="Consolas" FontSize="11.5" FontWeight="Bold" Foreground="#EAB308" Margin="0,3,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Name="BadgeTools" Cursor="Hand">
              <TextBlock Text="MOTORES FURMARK + LHM" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
              <TextBlock Name="TxtToolsStatus" Text="PRONTOS" FontFamily="Consolas" FontSize="11.5" FontWeight="Bold" Foreground="#22C55E" Margin="0,3,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="2">
              <TextBlock Text="DRIVER SENSORES CPU (PAWNIO)" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
              <TextBlock Name="TxtLhmStatus" Text="SEM PAWNIO" FontFamily="Consolas" FontSize="11.5" FontWeight="Bold" Foreground="#EAB308" Margin="0,3,0,0"/>
            </StackPanel>
            <StackPanel Grid.Column="3" Name="BadgeHeavy" Cursor="Hand">
              <TextBlock Text="MASSA DE DADOS PESADA" FontFamily="Consolas" FontSize="9.5" Foreground="#6F7075"/>
              <TextBlock Name="TxtHeavyStatus" Text="NAO PROVISIONADA" FontFamily="Consolas" FontSize="11.5" FontWeight="Bold" Foreground="#EAB308" Margin="0,3,0,0"/>
            </StackPanel>
          </Grid>
        </Border>
      </Grid>

      <!-- SLIDE 1: 02 / PERFIL DE ESTACAO E PROTOCOLO DE ENSAIO -->
      <Grid Name="Slide1" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="0,0,0,10" Margin="0,0,0,14">
          <Grid>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="02 / PERFIL DE ESTACAO E PROTOCOLO DE ENSAIO" FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#F2F1EE"/>
              <TextBlock Text="  —  SELECAO DE CARGA E TOPOLOGIA" FontFamily="Consolas" FontSize="11" Foreground="#6F7075"/>
            </StackPanel>
            <TextBlock Text="SLIDE 2 / 4" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </Grid>
        </Border>

        <!-- SELETOR DE ESTACAO -->
        <Grid Grid.Row="1" Margin="0,0,0,16">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <TextBlock Grid.Column="0" Text="TOPOLOGIA DA ESTACAO:" FontFamily="Consolas" FontSize="11.5" FontWeight="Bold" Foreground="#9B9A9A" VerticalAlignment="Center" Margin="0,0,16,0"/>
          <StackPanel Grid.Column="1" Orientation="Horizontal">
            <RadioButton Name="RbEstacaoNotebook" GroupName="StationType" Content="NOTEBOOK / ESTACAO MOVEL" Foreground="#F2F1EE" FontFamily="Consolas" FontWeight="Bold" FontSize="12" Margin="0,0,28,0" VerticalContentAlignment="Center"/>
            <RadioButton Name="RbEstacaoDesktop" GroupName="StationType" Content="DESKTOP / WORKSTATION" Foreground="#F2F1EE" FontFamily="Consolas" FontWeight="Bold" FontSize="12" VerticalContentAlignment="Center"/>
          </StackPanel>
        </Grid>

        <!-- 3 CARDS DE PROTOCOLO -->
        <Grid Grid.Row="2">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="14"/>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="14"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>

          <!-- PROTOCOLO 01: DIAGNOSTICO RAPIDO / RAIO-X -->
          <Border Name="CardProtoRaioX" Grid.Column="0" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1.5" Padding="20" Cursor="Hand">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <StackPanel Grid.Row="0">
                <StackPanel Orientation="Horizontal" Margin="0,0,0,12">
                  <Border Background="#22C55E" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="01" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="AUDITORIA PREVENTIVA" FontFamily="Consolas" FontSize="10.5" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <RadioButton Name="RbProtoRaioX" GroupName="ExecProto" Content="DIAGNOSTICO RAPIDO (RAIO-X)" Foreground="#FFFFFF" FontWeight="Bold" FontSize="14"/>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="8,4" HorizontalAlignment="Left" Margin="0,10,0,14">
                  <TextBlock Text="~5 A 7 SEGUNDOS | ZERO CARGA TERMICA" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#22C55E"/>
                </Border>
              </StackPanel>
              <TextBlock Grid.Row="1" TextWrapping="Wrap" FontSize="12.5" Foreground="#D4D4D8" LineHeight="21">
                • Inspeciona saude SMART de SSD/NVMe e desgaste de bateria.<LineBreak/><LineBreak/>
                • Audita logs do Windows dos ultimos 7 dias e eventos de hardware WHEA.<LineBreak/><LineBreak/>
                • Valida TPM 2.0, Secure Boot, BitLocker, Antivirus/EDR, canal de RAM, link de rede e Startup sem alterar energia nem executar limpeza.
              </TextBlock>
              <TextBlock Grid.Row="2" Text="INDICADO PARA TRIAGEM EM LOTE E RECEBIMENTO DE ATIVOS" FontFamily="Consolas" FontSize="10" Foreground="#6F7075" TextWrapping="Wrap"/>
            </Grid>
          </Border>

          <!-- PROTOCOLO 02: HOMOLOGACAO CORPORATIVA -->
          <Border Name="CardProtoCorp" Grid.Column="2" Background="#101014" BorderBrush="#FFFFFF" BorderThickness="1.5" Padding="20" Cursor="Hand">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <StackPanel Grid.Row="0">
                <StackPanel Orientation="Horizontal" Margin="0,0,0,12">
                  <Border Background="#3B82F6" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="02" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="HOMOLOGACAO PADRAO" FontFamily="Consolas" FontSize="10.5" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <RadioButton Name="RbProtoCorp" GroupName="ExecProto" IsChecked="True" Content="HOMOLOGACAO CORPORATIVA" Foreground="#FFFFFF" FontWeight="Bold" FontSize="14"/>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="8,4" HorizontalAlignment="Left" Margin="0,10,0,14">
                  <TextBlock Text="~6 MINUTOS | MULTITAREFA E OFFICE" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#74AAFF"/>
                </Border>
              </StackPanel>
              <TextBlock Grid.Row="1" TextWrapping="Wrap" FontSize="12.5" Foreground="#D4D4D8" LineHeight="21">
                • Simula carga corporativa com navegador isolado multi-abas (18 ou 25 abas) e multitarefa concorrente.<LineBreak/><LineBreak/>
                • Executa bateria completa de CPU, RAM, SSD sem cache, DirectX WPF, FurBench OpenGL e FurMark 2 720p.<LineBreak/><LineBreak/>
                • Classifica a estacao com nota 0–100 por vertical operacional.
              </TextBlock>
              <TextBlock Grid.Row="2" Text="INDICADO PARA ESTACOES ADMINISTRATIVAS, BI E DEV" FontFamily="Consolas" FontSize="10" Foreground="#6F7075" TextWrapping="Wrap"/>
            </Grid>
          </Border>

          <!-- PROTOCOLO 03: ENSAIO DE CARGA SUSTENTADA / BURN-IN -->
          <Border Name="CardProtoPesado" Grid.Column="4" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1.5" Padding="20" Cursor="Hand">
            <Grid>
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>
              <StackPanel Grid.Row="0">
                <StackPanel Orientation="Horizontal" Margin="0,0,0,12">
                  <Border Background="#F96E46" Width="26" Height="22" Margin="0,0,10,0">
                    <TextBlock Text="03" Foreground="#0B0B0C" FontFamily="Consolas" FontWeight="Bold" FontSize="11" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="CARGA SUSTENTADA MAXIMA" FontFamily="Consolas" FontSize="10.5" Foreground="#9B9A9A" VerticalAlignment="Center"/>
                </StackPanel>
                <RadioButton Name="RbProtoPesado" GroupName="ExecProto" Content="ENSAIO INTENSIVO (BURN-IN)" Foreground="#FFFFFF" FontWeight="Bold" FontSize="14"/>
                <Border Background="#060607" BorderBrush="#2A2B30" BorderThickness="1" Padding="8,4" HorizontalAlignment="Left" Margin="0,10,0,14">
                  <TextBlock Text="12 A 15 MIN | PROVISIONA KIT AUTO" FontFamily="Consolas" FontSize="10" FontWeight="Bold" Foreground="#F96E46"/>
                </Border>
              </StackPanel>
              <TextBlock Grid.Row="1" TextWrapping="Wrap" FontSize="12.5" Foreground="#D4D4D8" LineHeight="21">
                • Habilita automaticamente o provisionamento de ferramentas e massa de dados pesada caso ausente.<LineBreak/><LineBreak/>
                • Aplica estresse continuo de CPU 100%, RAM ate 74%, Disco QD8, massa 1,5 GB e FurMark 2 Full HD 1080p.<LineBreak/><LineBreak/>
                • Mede teto sustentavel real e estabilidade termica sob saturacao.
              </TextBlock>
              <TextBlock Grid.Row="2" Text="INDICADO PARA WORKSTATIONS, CAD, VIDEO 4K E QUEIMA DE HARDWARE" FontFamily="Consolas" FontSize="10" Foreground="#6F7075" TextWrapping="Wrap"/>
            </Grid>
          </Border>
        </Grid>
      </Grid>

      <!-- SLIDE 2: 03 / PARAMETROS DE EXECUCAO E PROVISIONAMENTO -->
      <Grid Name="Slide2" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="0,0,0,10" Margin="0,0,0,14">
          <Grid>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="03 / PARAMETROS DE EXECUCAO E PROVISIONAMENTO" FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#F2F1EE"/>
              <TextBlock Text="  —  CONTROLE DE MODULOS E UTILITARIOS" FontFamily="Consolas" FontSize="11" Foreground="#6F7075"/>
            </StackPanel>
            <TextBlock Text="SLIDE 3 / 4" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </Grid>
        </Border>

        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="1.35*"/>
            <ColumnDefinition Width="16"/>
            <ColumnDefinition Width="1*"/>
          </Grid.ColumnDefinitions>

          <!-- COLUNA ESQUERDA: PARAMETROS -->
          <Border Name="PanelParametros" Grid.Column="0" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="20">
            <StackPanel>
              <TextBlock Text="PARAMETROS DO ENSAIO AUTOMATIZADO" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#74AAFF" Margin="0,0,0,12"/>

              <Border Background="#060607" BorderBrush="#2D81FF" BorderThickness="1" Padding="12,9" Margin="0,0,0,14">
                <CheckBox Name="ChkPrepararTudo" IsChecked="False" Foreground="#F2F1EE" FontWeight="SemiBold" Margin="0"
                          Content="Provisionar ferramentas e massa de dados automaticamente antes do ensaio"/>
              </Border>

              <CheckBox Name="ChkLimpeza" IsChecked="True" Content="Executar higienizacao segura de temporarios e caches de navegadores"/>
              <CheckBox Name="ChkOutrosUsuarios" IsChecked="True" Content="Incluir perfis de outros usuarios na higienizacao (C:\Users\*)"/>
              <CheckBox Name="ChkEnergia" IsChecked="True" Content="Configurar plano de energia em Alto Desempenho automaticamente"/>
              <CheckBox Name="ChkAbasReais" IsChecked="True" Content="Executar simulacao isolada de navegador multi-abas (Edge / Chrome)"/>
              <CheckBox Name="ChkFurOficial" IsChecked="True" Content="Executar benchmark Geeks3D FurMark 2 Oficial"/>
              <CheckBox Name="ChkQuick" IsChecked="False" Content="Modo acelerado (-Quick, ciclo reduzido ~1 min para validacao)"/>

              <Border BorderBrush="#2A2B30" BorderThickness="0,1,0,0" Padding="0,14,0,0" Margin="0,12,0,0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <TextBlock Text="DURACAO ALVO DO ENSAIO:" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" FontWeight="Bold" VerticalAlignment="Center" Margin="0,0,14,0"/>
                  <ComboBox Name="CmbDuracao" Width="180" SelectedIndex="0" Background="#060607" Foreground="#F2F1EE" BorderBrush="#626266" FontFamily="Consolas" FontWeight="Bold">
                    <ComboBoxItem Content="Padrao do Protocolo" Tag="0"/>
                    <ComboBoxItem Content="5 minutos" Tag="5"/>
                    <ComboBoxItem Content="6 minutos" Tag="6"/>
                    <ComboBoxItem Content="10 minutos" Tag="10"/>
                    <ComboBoxItem Content="12 minutos" Tag="12"/>
                    <ComboBoxItem Content="15 minutos" Tag="15"/>
                    <ComboBoxItem Content="20 minutos" Tag="20"/>
                    <ComboBoxItem Content="30 minutos" Tag="30"/>
                  </ComboBox>
                </StackPanel>
              </Border>
            </StackPanel>
          </Border>

          <!-- COLUNA DIREITA: PROVISIONAMENTO & FERRAMENTAS -->
          <Border Name="PanelProvisionamento" Grid.Column="2" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="20">
            <StackPanel>
              <TextBlock Text="PROVISIONAMENTO &amp; FERRAMENTAS EXTERNAS" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#F96E46" Margin="0,0,0,12"/>
              <TextBlock Text="Gerenciamento de binarios portateis, massa de dados pesada (~1,3–1,5 GB) e drivers de telemetria termica." FontSize="12" Foreground="#9B9A9A" TextWrapping="Wrap" Margin="0,0,0,16"/>

              <Button Name="BtnPrepararTudo" Content="PROVISIONAR KIT COMPLETO (FERRAMENTAS + PESADOS)" Style="{StaticResource ArtBtnPrimary}" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
              <Button Name="BtnCopiarLocal" Content="COPIAR MASSA P/ C:\TESTEMAQUINAS_LOCAL" Style="{StaticResource ArtBtnSecondary}" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
              <Button Name="BtnFurMark" Content="ABRIR GEEKS3D FURMARK 2 GUI" Style="{StaticResource ArtBtnSecondary}" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
              <Button Name="BtnLhm" Content="ABRIR LIBREHARDWAREMONITOR" Style="{StaticResource ArtBtnSecondary}" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
              <Button Name="BtnPawnIo" Content="INSTALAR DRIVER TERMICO PAWNIO (CPU C)" Style="{StaticResource ArtBtnSecondary}" BorderBrush="#EAB308" Foreground="#FDE047" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
            </StackPanel>
          </Border>
        </Grid>
      </Grid>

      <!-- SLIDE 3: 04 / IDENTIFICACAO DE ATIVO, REDE E CONSOLIDACAO -->
      <Grid Name="Slide3" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
        </Grid.RowDefinitions>

        <Border Grid.Row="0" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="0,0,0,10" Margin="0,0,0,14">
          <Grid>
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <TextBlock Text="04 / IDENTIFICACAO DE ATIVO, REDE E CONSOLIDACAO" FontFamily="Consolas" FontSize="12" FontWeight="Bold" Foreground="#F2F1EE"/>
              <TextBlock Text="  —  INVENTARIO CORPORATIVO E WEBHOOKS" FontFamily="Consolas" FontSize="11" Foreground="#6F7075"/>
            </StackPanel>
            <TextBlock Text="SLIDE 4 / 4" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </Grid>
        </Border>

        <Grid Grid.Row="1">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="16"/>
            <ColumnDefinition Width="1.25*"/>
          </Grid.ColumnDefinitions>

          <!-- IDENTIFICACAO + LAUDOS -->
          <Border Name="PanelAtivo" Grid.Column="0" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="20">
            <StackPanel>
              <TextBlock Text="IDENTIFICACAO DO ATIVO NA AUDITORIA" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#9B7BFF" Margin="0,0,0,14"/>

              <TextBlock Text="CODIGO DE PATRIMONIO / TAG" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="TxtPatrimonio" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,12"/>

              <TextBlock Text="SETOR / DEPARTAMENTO" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="TxtSetor" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,12"/>

              <TextBlock Text="RESPONSAVEL TECNICO" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="TxtTecnico" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,18"/>

              <Border BorderBrush="#2A2B30" BorderThickness="0,1,0,0" Padding="0,14,0,0">
                <StackPanel>
                  <TextBlock Text="CONSOLIDACAO &amp; LAUDOS OFFLINE" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#74AAFF" Margin="0,0,0,10"/>
                  <Button Name="BtnDashboard" Content="ABRIR DASHBOARD CONSOLIDADO DA FROTA" Style="{StaticResource ArtBtnPrimary}" Margin="0,0,0,10" HorizontalContentAlignment="Left"/>
                  <Button Name="BtnRelatorios" Content="ABRIR REPOSITORIO DE LAUDOS (RESULTADOS)" Style="{StaticResource ArtBtnSecondary}" HorizontalContentAlignment="Left"/>
                </StackPanel>
              </Border>
            </StackPanel>
          </Border>

          <!-- REDE CENTRAL E WEBHOOKS INLINE -->
          <Border Name="PanelRedeConfig" Grid.Column="2" Background="#101014" BorderBrush="#2A2B30" BorderThickness="1" Padding="20">
            <StackPanel>
              <Grid Margin="0,0,0,14">
                <TextBlock Text="INTEGRACAO DE REDE E NOTIFICACOES (scripts\furybench_config.json)" FontFamily="Consolas" FontSize="11" FontWeight="Bold" Foreground="#EAB308"/>
                <TextBlock Name="TxtRedeBadge" Text="MODO LOCAL" FontFamily="Consolas" FontSize="10.5" FontWeight="Bold" Foreground="#9B9A9A" HorizontalAlignment="Right"/>
              </Grid>

              <TextBlock Text="DIRETORIO CENTRAL NA REDE (UNC EX: \\SERVIDOR\FURYBENCH)" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="CfgPasta" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,12"/>

              <TextBlock Text="WEBHOOK URL (DISCORD / MICROSOFT TEAMS / HTTP JSON)" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="CfgWebhook" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,12"/>

              <TextBlock Text="URL ALTERNATIVA PARA ARQUIVOS_PESADOS_V1.ZIP (OPCIONAL)" FontFamily="Consolas" FontSize="10" Foreground="#9B9A9A" Margin="0,0,0,5"/>
              <TextBox Name="CfgUrlPesados" Height="32" Background="#060607" Foreground="#FFFFFF" CaretBrush="#74AAFF" BorderBrush="#2A2B30" BorderThickness="1" VerticalContentAlignment="Center" Padding="8,2" Margin="0,0,0,10"/>

              <CheckBox Name="CfgSempre" Content="Notificar via Webhook em todas as auditorias (inclusive status estavel)" Margin="0,4,0,16"/>

              <StackPanel Orientation="Horizontal">
                <Button Name="BtnSalvarConfig" Content="SALVAR CONFIGURACAO" Style="{StaticResource ArtBtnPrimary}" Margin="0,0,10,0"/>
                <Button Name="BtnTestarHook" Content="TESTAR WEBHOOK" Style="{StaticResource ArtBtnSecondary}"/>
              </StackPanel>
            </StackPanel>
          </Border>
        </Grid>
      </Grid>

      <!-- PAINEL FLUTUANTE DE RESULTADOS DA PESQUISA -->
      <Border Name="SearchResultsPanel" Panel.ZIndex="99" Visibility="Collapsed" HorizontalAlignment="Right" VerticalAlignment="Top"
              Width="480" MaxHeight="360" Background="#0A0B0D" BorderBrush="#74AAFF" BorderThickness="1" Margin="0,-6,0,0">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Border Grid.Row="0" Background="#060607" BorderBrush="#2A2B30" BorderThickness="0,0,0,1" Padding="10,7">
            <TextBlock Name="TxtSearchCount" Text="RESULTADOS DA PESQUISA" FontFamily="Consolas" FontSize="10.5" Foreground="#74AAFF" FontWeight="Bold"/>
          </Border>
          <ListBox Name="LstSearchResults" Grid.Row="1" Background="#0A0B0D" Foreground="#F2F1EE" BorderThickness="0" Padding="4" MaxHeight="310" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemContainerStyle>
              <Style TargetType="ListBoxItem">
                <Setter Property="Padding" Value="10,8"/>
                <Setter Property="BorderBrush" Value="#1E2028"/>
                <Setter Property="BorderThickness" Value="0,0,0,1"/>
                <Setter Property="Cursor" Value="Hand"/>
                <Style.Triggers>
                  <Trigger Property="IsSelected" Value="True">
                    <Setter Property="Background" Value="#1A2639"/>
                    <Setter Property="Foreground" Value="#FFFFFF"/>
                  </Trigger>
                  <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#141923"/>
                  </Trigger>
                </Style.Triggers>
              </Style>
            </ListBox.ItemContainerStyle>
          </ListBox>
        </Grid>
      </Border>
    </Grid>

    <!-- BARRA INFERIOR DE NAVEGACAO DE SLIDES E EXECUCAO -->
    <Border Grid.Row="2" Background="#0A0B0D" BorderBrush="#2A2B30" BorderThickness="0,1,0,0" Padding="18,12">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>

        <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
          <Button Name="BtnPrevSlide" Content="&lt; ANTERIOR" Style="{StaticResource ArtBtnSecondary}" Margin="0,0,6,0"/>
          <Button Name="BtnNextSlide" Content="PROXIMO &gt;" Style="{StaticResource ArtBtnSecondary}" Margin="0,0,10,0"/>
          <Button Name="BtnElevarAdmin" Content="ELEVAR P/ ADMIN" Style="{StaticResource ArtBtnSecondary}" BorderBrush="#74AAFF" Foreground="#74AAFF"/>
        </StackPanel>

        <TextBlock Name="TxtReadySummary" Grid.Column="1" Text="" FontFamily="Consolas" FontSize="11" Foreground="#9B9A9A" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="14,0" TextTrimming="CharacterEllipsis"/>

        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
          <Button Name="BtnRaioX" Content="DIAGNOSTICO 5S (RAIO-X)" Style="{StaticResource ArtBtnSecondary}" BorderBrush="#22C55E" Foreground="#4ADE80" Margin="0,0,10,0"/>
          <Button Name="BtnIniciar" Content="EXECUTAR ENSAIO /" Style="{StaticResource ArtBtnPrimary}"/>
        </StackPanel>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win = [Windows.Markup.XamlReader]::Load($reader)

# Controle de Slides e Busca
$Slide0 = $win.FindName("Slide0"); $Slide1 = $win.FindName("Slide1")
$Slide2 = $win.FindName("Slide2"); $Slide3 = $win.FindName("Slide3")
$Slides = @($Slide0, $Slide1, $Slide2, $Slide3)

$BtnNav0 = $win.FindName("BtnNav0"); $BtnNav1 = $win.FindName("BtnNav1")
$BtnNav2 = $win.FindName("BtnNav2"); $BtnNav3 = $win.FindName("BtnNav3")
$NavBtns = @($BtnNav0, $BtnNav1, $BtnNav2, $BtnNav3)

$TxtSearch            = $win.FindName("TxtSearch")
$TxtSearchPlaceholder = $win.FindName("TxtSearchPlaceholder")
$BtnClearSearch       = $win.FindName("BtnClearSearch")
$SearchResultsPanel   = $win.FindName("SearchResultsPanel")
$TxtSearchCount       = $win.FindName("TxtSearchCount")
$LstSearchResults     = $win.FindName("LstSearchResults")

$BtnPrevSlide      = $win.FindName("BtnPrevSlide")
$BtnNextSlide      = $win.FindName("BtnNextSlide")
$BtnElevarAdmin    = $win.FindName("BtnElevarAdmin")
$BtnRefreshHealth  = $win.FindName("BtnRefreshHealth")

$TxtDetectedBadge  = $win.FindName("TxtDetectedBadge")
$TxtHwSummary      = $win.FindName("TxtHwSummary")
$TxtReadySummary   = $win.FindName("TxtReadySummary")

# Slide 0 - Saude de Hardware
$TxtCpuHealthBadge  = $win.FindName("TxtCpuHealthBadge")
$TxtCpuHealthModel  = $win.FindName("TxtCpuHealthModel")
$TxtCpuHealthVal    = $win.FindName("TxtCpuHealthVal")
$TxtCpuHealthSub    = $win.FindName("TxtCpuHealthSub")
$TxtCpuBarLabel     = $win.FindName("TxtCpuBarLabel")
$PbCpuLoad          = $win.FindName("PbCpuLoad")

$TxtRamHealthBadge  = $win.FindName("TxtRamHealthBadge")
$TxtRamHealthVal    = $win.FindName("TxtRamHealthVal")
$TxtRamHealthTopo   = $win.FindName("TxtRamHealthTopo")
$TxtRamHealthSub    = $win.FindName("TxtRamHealthSub")
$TxtRamBarLabel     = $win.FindName("TxtRamBarLabel")
$PbRamLoad          = $win.FindName("PbRamLoad")

$TxtDiskHealthBadge = $win.FindName("TxtDiskHealthBadge")
$TxtDiskHealthVal   = $win.FindName("TxtDiskHealthVal")
$TxtDiskSmartLine   = $win.FindName("TxtDiskSmartLine")
$TxtDiskHealthSub   = $win.FindName("TxtDiskHealthSub")
$TxtDiskBarLabel    = $win.FindName("TxtDiskBarLabel")
$PbDiskLoad         = $win.FindName("PbDiskLoad")

$TxtBatHealthBadge  = $win.FindName("TxtBatHealthBadge")
$TxtBatHealthVal    = $win.FindName("TxtBatHealthVal")
$TxtBatHealthSub    = $win.FindName("TxtBatHealthSub")
$TxtBatHealthNote   = $win.FindName("TxtBatHealthNote")
$TxtBatBarLabel     = $win.FindName("TxtBatBarLabel")
$PbBatHealth        = $win.FindName("PbBatHealth")

$TxtPrivStatus  = $win.FindName("TxtPrivStatus")
$BadgeTools     = $win.FindName("BadgeTools")
$TxtToolsStatus = $win.FindName("TxtToolsStatus")
$TxtLhmStatus   = $win.FindName("TxtLhmStatus")
$BadgeHeavy     = $win.FindName("BadgeHeavy")
$TxtHeavyStatus = $win.FindName("TxtHeavyStatus")

# Slide 1 - Perfil e Protocolos
$RbEstacaoNotebook = $win.FindName("RbEstacaoNotebook")
$RbEstacaoDesktop  = $win.FindName("RbEstacaoDesktop")
$CardProtoRaioX    = $win.FindName("CardProtoRaioX")
$CardProtoCorp     = $win.FindName("CardProtoCorp")
$CardProtoPesado   = $win.FindName("CardProtoPesado")
$RbProtoRaioX      = $win.FindName("RbProtoRaioX")
$RbProtoCorp       = $win.FindName("RbProtoCorp")
$RbProtoPesado     = $win.FindName("RbProtoPesado")

# Slide 2 - Parametros & Utilitarios
$ChkPrepararTudo   = $win.FindName("ChkPrepararTudo")
$ChkLimpeza        = $win.FindName("ChkLimpeza")
$ChkOutrosUsuarios = $win.FindName("ChkOutrosUsuarios")
$ChkEnergia        = $win.FindName("ChkEnergia")
$ChkAbasReais      = $win.FindName("ChkAbasReais")
$ChkFurOficial     = $win.FindName("ChkFurOficial")
$ChkQuick          = $win.FindName("ChkQuick")
$CmbDuracao        = $win.FindName("CmbDuracao")
$BtnPrepararTudo   = $win.FindName("BtnPrepararTudo")
$BtnCopiarLocal    = $win.FindName("BtnCopiarLocal")
$BtnFurMark        = $win.FindName("BtnFurMark")
$BtnLhm            = $win.FindName("BtnLhm")
$BtnPawnIo         = $win.FindName("BtnPawnIo")

# Slide 3 - Ativo, Rede e Laudos
$TxtPatrimonio  = $win.FindName("TxtPatrimonio")
$TxtSetor       = $win.FindName("TxtSetor")
$TxtTecnico     = $win.FindName("TxtTecnico")
$TxtRedeBadge   = $win.FindName("TxtRedeBadge")
$CfgPasta       = $win.FindName("CfgPasta")
$CfgWebhook     = $win.FindName("CfgWebhook")
$CfgUrlPesados  = $win.FindName("CfgUrlPesados")
$CfgSempre      = $win.FindName("CfgSempre")
$BtnSalvarConfig = $win.FindName("BtnSalvarConfig")
$BtnTestarHook  = $win.FindName("BtnTestarHook")
$BtnDashboard   = $win.FindName("BtnDashboard")
$BtnRelatorios  = $win.FindName("BtnRelatorios")

# Acoes Principais
$BtnRaioX   = $win.FindName("BtnRaioX")
$BtnIniciar = $win.FindName("BtnIniciar")

$bc        = New-Object System.Windows.Media.BrushConverter
$brWhite   = $bc.ConvertFromString("#FFFFFF")
$brBorder  = $bc.ConvertFromString("#2A2B30")
$brAccent  = $bc.ConvertFromString("#74AAFF")
$brOrange  = $bc.ConvertFromString("#F96E46")
$brGreen   = $bc.ConvertFromString("#22C55E")
$brAmber   = $bc.ConvertFromString("#EAB308")
$brRed     = $bc.ConvertFromString("#EF4444")
$brMuted   = $bc.ConvertFromString("#9B9A9A")
$styleActive = $win.Resources["HudTabActive"]
$styleIdle   = $win.Resources["HudTabIdle"]

$script:CurrentSlide = 0
function Show-FurySlide {
    param([int]$Index)
    if ($Index -lt 0) { $Index = 0 }
    if ($Index -gt 3) { $Index = 3 }
    $script:CurrentSlide = $Index
    for ($i = 0; $i -lt 4; $i++) {
        $Slides[$i].Visibility = if ($i -eq $Index) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        $NavBtns[$i].Style     = if ($i -eq $Index) { $styleActive } else { $styleIdle }
    }
    $BtnPrevSlide.IsEnabled = ($Index -gt 0)
    $BtnNextSlide.IsEnabled = ($Index -lt 3)
}

function Apply-HubHardwareTelemetryUi {
    $h = $script:Hw
    $TxtDetectedBadge.Text = ("{0} // {1}" -f $h.DetectedType.ToUpper(), $Hostname)
    $TxtHwSummary.Text     = ("CPU: {0} | RAM: {1} GB | GPU: {2}" -f $h.CpuName, $h.RamTotalGB, $GpuName)

    # 01 CPU
    $TxtCpuHealthModel.Text = $h.CpuName
    $TxtCpuHealthVal.Text   = ("{0} nucleos / {1} threads | Clock {2} / {3} MHz" -f $h.CpuCores, $h.CpuThreads, $h.CpuCurMhz, $h.CpuMaxMhz)
    $TxtCpuHealthSub.Text   = ("Temperatura: {0} | Carga instantanea: {1}%" -f $h.CpuTempTxt, $h.CpuLoad)
    $TxtCpuHealthBadge.Text = $h.CpuStatus
    $TxtCpuHealthBadge.Foreground = $bc.ConvertFromString($h.CpuStatusColor)
    $PbCpuLoad.Value        = [Math]::Min(100, [Math]::Max(0, $h.CpuLoad))
    $TxtCpuBarLabel.Text    = "$($h.CpuLoad)%"

    # 02 RAM
    $TxtRamHealthVal.Text   = ("{0} GB Total ({1} GB disponivel)" -f $h.RamTotalGB, $h.RamFreeGB)
    $spdTxt = if ($h.RamSpeedMhz -gt 0) { " @ $($h.RamSpeedMhz) MHz" } else { "" }
    $TxtRamHealthTopo.Text  = "$($h.RamTopology)$spdTxt"
    $TxtRamHealthSub.Text   = ("Consumo atual em memoria fisica: {0}% ({1} GB livre)" -f $h.RamUsedPct, $h.RamFreeGB)
    $TxtRamHealthBadge.Text = $h.RamStatus
    $TxtRamHealthBadge.Foreground = $bc.ConvertFromString($h.RamStatusColor)
    $PbRamLoad.Value        = [Math]::Min(100, [Math]::Max(0, $h.RamUsedPct))
    $TxtRamBarLabel.Text    = "$($h.RamUsedPct)%"

    # 03 Disco / SMART
    $TxtDiskHealthVal.Text   = "$($h.DiskName) ($($h.DiskBus))"
    $lifeTxt = if ($h.DiskLifePct -ge 0) { "Vida util: $($h.DiskLifePct)%" } elseif ($script:IsAdmin) { "Vida util: N/D" } else { "Vida util: N/D (requer Admin)" }
    $TxtDiskSmartLine.Text   = "SMART: $($h.DiskSmartHealth) | $lifeTxt | Erros: $($h.DiskSmartErrs)"
    $TxtDiskHealthSub.Text   = ("Unidade C: {0} GB livres de {1} GB ({2}% em uso)" -f $h.DiskFreeGB, $h.DiskTotalGB, $h.DiskUsedPct)
    $TxtDiskHealthBadge.Text = $h.DiskStatus
    $TxtDiskHealthBadge.Foreground = $bc.ConvertFromString($h.DiskStatusColor)
    $PbDiskLoad.Value        = [Math]::Min(100, [Math]::Max(0, $h.DiskUsedPct))
    $TxtDiskBarLabel.Text    = "$($h.DiskUsedPct)%"

    # 04 Bateria & Energia
    $TxtBatHealthVal.Text   = $h.BatHeadline
    $TxtBatHealthSub.Text   = $h.BatDetail
    $TxtBatHealthNote.Text  = if ($h.DetectedType -eq "Notebook") { "Monitoramento de desgaste, ciclos e fonte AC/DC." } else { "Estacao alimentada por fonte AC direta (sem modulo de bateria)." }
    $TxtBatHealthBadge.Text = $h.BatStatus
    $TxtBatHealthBadge.Foreground = $bc.ConvertFromString($h.BatStatusColor)
    $PbBatHealth.Value      = [Math]::Min(100, [Math]::Max(0, $h.BatBarPct))
    $TxtBatBarLabel.Text    = "$($h.BatBarPct)%"
}

function Refresh-FuryHubBadges {
    $script:Kit = Get-KitStatusSnapshot
    $script:FurInstalled    = $script:Kit.FurInstalled
    $script:LhmInstalled    = $script:Kit.LhmInstalled
    $script:PawnIoInstalled = $script:Kit.PawnIoInstalled

    if ($script:IsAdmin) {
        $TxtPrivStatus.Text = "ADMINISTRADOR"
        $TxtPrivStatus.Foreground = $brGreen
        $BtnElevarAdmin.Visibility = [System.Windows.Visibility]::Collapsed
    } else {
        $TxtPrivStatus.Text = "CONTA PADRAO (SEM ADMIN)"
        $TxtPrivStatus.Foreground = $brAmber
        $BtnElevarAdmin.Visibility = [System.Windows.Visibility]::Visible
    }

    if ($script:Kit.ToolsReady) {
        $TxtToolsStatus.Text = "FURMARK + LHM PRONTOS"
        $TxtToolsStatus.Foreground = $brGreen
        $BtnFurMark.Content = "ABRIR GEEKS3D FURMARK 2 GUI"
        $BtnLhm.Content = "ABRIR LIBREHARDWAREMONITOR"
    } else {
        $TxtToolsStatus.Text = "PENDENTE (PROVISIONAR)"
        $TxtToolsStatus.Foreground = $brAmber
        $BtnFurMark.Content = if ($script:Kit.FurInstalled) { "ABRIR GEEKS3D FURMARK 2 GUI" } else { "PROVISIONAR FURMARK 2 + LHM" }
        $BtnLhm.Content = if ($script:Kit.LhmInstalled) { "ABRIR LIBREHARDWAREMONITOR" } else { "PROVISIONAR FURMARK 2 + LHM" }
    }

    if ($script:Kit.LhmInstalled) {
        if ($script:Kit.PawnIoInstalled) {
            $TxtLhmStatus.Text = "PAWNIO INSTALADO"
            $TxtLhmStatus.Foreground = $brGreen
            $BtnPawnIo.Visibility = [System.Windows.Visibility]::Collapsed
        } else {
            $TxtLhmStatus.Text = "LHM ATIVO / SEM PAWNIO"
            $TxtLhmStatus.Foreground = $brAmber
            $BtnPawnIo.Visibility = [System.Windows.Visibility]::Visible
        }
    } else {
        $TxtLhmStatus.Text = "LHM NAO INSTALADO"
        $TxtLhmStatus.Foreground = $brAmber
        $BtnPawnIo.Visibility = [System.Windows.Visibility]::Collapsed
    }

    if ($script:Kit.CoreHeavyOk) {
        $TxtHeavyStatus.Text = ("PRONTO ({0}/12 · {1} GB)" -f $script:Kit.HeavyCount, $script:Kit.HeavyGB)
        $TxtHeavyStatus.Foreground = $brGreen
        $ChkPrepararTudo.Content = ("Massa de dados e ferramentas prontas ({0}/12 · {1} GB) — verificacao automatica habilitada" -f $script:Kit.HeavyCount, $script:Kit.HeavyGB)
    } else {
        $TxtHeavyStatus.Text = "NAO PROVISIONADA"
        $TxtHeavyStatus.Foreground = $brAmber
        $ChkPrepararTudo.Content = "Provisionar ferramentas e massa de dados automaticamente antes do ensaio"
    }

    $hasShare = -not [string]::IsNullOrWhiteSpace($script:Cfg.PastaCentral)
    $hasHook  = -not [string]::IsNullOrWhiteSpace($script:Cfg.WebhookUrl)
    if ($hasShare -and $hasHook) {
        $TxtRedeBadge.Text = "PASTA CENTRAL + WEBHOOK ATIVOS"
        $TxtRedeBadge.Foreground = $brAccent
    } elseif ($hasShare) {
        $TxtRedeBadge.Text = "PASTA CENTRAL CONFIGURADA"
        $TxtRedeBadge.Foreground = $brGreen
    } elseif ($hasHook) {
        $TxtRedeBadge.Text = "WEBHOOK ATIVO"
        $TxtRedeBadge.Foreground = $bc.ConvertFromString("#C4B5FD")
    } else {
        $TxtRedeBadge.Text = "MODO LOCAL OFFLINE"
        $TxtRedeBadge.Foreground = $brMuted
    }
}

# Inicializa campos de Config e Hardware
if ($script:Cfg.TecnicoPadrao -and [string]::IsNullOrWhiteSpace($TxtTecnico.Text)) {
    $TxtTecnico.Text = $script:Cfg.TecnicoPadrao
}
$CfgPasta.Text      = $script:Cfg.PastaCentral
$CfgWebhook.Text    = $script:Cfg.WebhookUrl
$CfgUrlPesados.Text = $script:Cfg.UrlPesados
$CfgSempre.IsChecked = [bool]$script:Cfg.AlertarSempre

if ($script:Hw.DetectedType -eq "Desktop") {
    $RbEstacaoDesktop.IsChecked = $true
} else {
    $RbEstacaoNotebook.IsChecked = $true
}

function Get-SelectionState {
    $est = if ($RbEstacaoDesktop.IsChecked) { "Desktop" } else { "Notebook" }
    $proto = if ($RbProtoRaioX.IsChecked) { "Raio-X" } elseif ($RbProtoPesado.IsChecked) { "Pesado" } else { "Corporativo" }
    return @{ Estacao = $est; Modo = $proto }
}

$script:UserToggledPrep = $false
$ChkPrepararTudo.Add_Click({ $script:UserToggledPrep = $true })

$syncUi = {
    $st = Get-SelectionState
    $CardProtoRaioX.BorderBrush  = if ($RbProtoRaioX.IsChecked)  { $brGreen } else { $brBorder }
    $CardProtoCorp.BorderBrush   = if ($RbProtoCorp.IsChecked)   { $brWhite } else { $brBorder }
    $CardProtoPesado.BorderBrush = if ($RbProtoPesado.IsChecked) { $brOrange } else { $brBorder }

    if (-not $script:UserToggledPrep) {
        $missingAny = (-not $script:Kit.ToolsReady) -or (-not $script:Kit.CoreHeavyOk)
        if ($st.Modo -eq "Pesado" -and $missingAny) {
            $ChkPrepararTudo.IsChecked = $true
        } elseif ($st.Modo -eq "Corporativo" -and $script:Kit.ToolsReady -and -not $script:Kit.CoreHeavyOk) {
            $ChkPrepararTudo.IsChecked = $false
        }
    }

    if ($st.Modo -eq "Raio-X") {
        $BtnIniciar.Content = "EXECUTAR DIAGNOSTICO 5S /"
        $TxtReadySummary.Text = ("SELECAO: {0} // RAIO-X (~5–7s · SOMENTE AUDITORIA)" -f $st.Estacao.ToUpper())
    } else {
        $BtnIniciar.Content = "EXECUTAR ENSAIO /"
        $defMin = if ($st.Modo -eq "Pesado") { $(if ($st.Estacao -eq "Desktop") { 15 } else { 12 }) } else { 6 }
        $durTxt = if ($ChkQuick.IsChecked) { "~1 MIN (-QUICK)" }
            elseif ($CmbDuracao.SelectedIndex -gt 0) { ([string]$CmbDuracao.SelectedItem.Content).ToUpper() }
            else { "~$defMin MIN" }
        $prepNote = if ($ChkPrepararTudo.IsChecked) { " + AUTO-PROVISIONAMENTO" } else { "" }
        $TxtReadySummary.Text = ("SELECAO: {0} // {1} ({2}{3})" -f $st.Estacao.ToUpper(), $st.Modo.ToUpper(), $durTxt, $prepNote)
    }
}

Apply-HubHardwareTelemetryUi
Refresh-FuryHubBadges
& $syncUi
Show-FurySlide -Index 0

# Navegacao de slides
$BtnNav0.Add_Click({ Show-FurySlide -Index 0 })
$BtnNav1.Add_Click({ Show-FurySlide -Index 1 })
$BtnNav2.Add_Click({ Show-FurySlide -Index 2 })
$BtnNav3.Add_Click({ Show-FurySlide -Index 3 })
$BtnPrevSlide.Add_Click({ Show-FurySlide -Index ($script:CurrentSlide - 1) })
$BtnNextSlide.Add_Click({ Show-FurySlide -Index ($script:CurrentSlide + 1) })

$BtnRefreshHealth.Add_Click({
    $script:Hw = Get-HubHardwareHealthSnapshot -IsAdmin $script:IsAdmin
    Apply-HubHardwareTelemetryUi
    Refresh-FuryHubBadges
})

# Eventos Protocolo e Parametros
$CardProtoRaioX.Add_MouseLeftButtonDown({ $RbProtoRaioX.IsChecked = $true })
$CardProtoCorp.Add_MouseLeftButtonDown({ $RbProtoCorp.IsChecked = $true })
$CardProtoPesado.Add_MouseLeftButtonDown({ $RbProtoPesado.IsChecked = $true })
$RbEstacaoNotebook.Add_Checked($syncUi)
$RbEstacaoDesktop.Add_Checked($syncUi)
$RbProtoRaioX.Add_Checked($syncUi)
$RbProtoCorp.Add_Checked($syncUi)
$RbProtoPesado.Add_Checked($syncUi)
$ChkQuick.Add_Checked($syncUi)
$ChkQuick.Add_Unchecked($syncUi)
$ChkPrepararTudo.Add_Checked($syncUi)
$ChkPrepararTudo.Add_Unchecked($syncUi)
$ChkLimpeza.Add_Checked({ $ChkOutrosUsuarios.IsEnabled = $true })
$ChkLimpeza.Add_Unchecked({ $ChkOutrosUsuarios.IsEnabled = $false })
$CmbDuracao.Add_SelectionChanged($syncUi)

# Busca Instantanea em Todos os Slides
$script:SearchIndex = @(
    [pscustomobject]@{ Slide = 0; Target = "CardCpu";           Tag = "01 SAUDE";     Title = "Saude do Processador (CPU)";                 Desc = "Modelo, nucleos, threads, frequencia MHz e carga atual.";                     Keys = "cpu processador nucleo thread mhz temperatura carga" }
    [pscustomobject]@{ Slide = 0; Target = "CardRam";           Tag = "01 SAUDE";     Title = "Saude e Topologia da Memoria RAM";           Desc = "Capacidade total/livre, Single-Channel vs Dual-Channel e MHz.";                Keys = "ram memoria slot dual single channel ddr" }
    [pscustomobject]@{ Slide = 0; Target = "CardDisk";          Tag = "01 SAUDE";     Title = "Saude de Armazenamento / SSD SMART";         Desc = "Vida util restante %, erros de leitura/escrita SMART e Drive C:.";             Keys = "disco ssd nvme smart desgaste vida util wear armazenamento" }
    [pscustomobject]@{ Slide = 0; Target = "CardBat";           Tag = "01 SAUDE";     Title = "Saude da Bateria & Alimentacao";             Desc = "Capacidade mWh, desgaste %, ciclos, fonte AC/DC e plano de energia.";          Keys = "bateria ciclos mwh desgaste notebook energia ac fonte" }
    [pscustomobject]@{ Slide = 0; Target = "BtnRefreshHealth";  Tag = "01 SAUDE";     Title = "Atualizar Telemetria em Tempo Real";         Desc = "Reconsulta sensores e metricas de CPU, RAM, SSD e Bateria.";                   Keys = "atualizar refresh telemetria sensor" }
    [pscustomobject]@{ Slide = 1; Target = "RbEstacaoNotebook"; Tag = "02 ENSAIO";    Title = "Perfil de Estacao: Notebook";                Desc = "Parametrizacao e regua de pontuacao para equipamentos moveis.";                Keys = "notebook portatil laptop estacao" }
    [pscustomobject]@{ Slide = 1; Target = "RbEstacaoDesktop";  Tag = "02 ENSAIO";    Title = "Perfil de Estacao: Desktop / Workstation";   Desc = "Regua corporativa e carga 3D estendida para estacoes fixas.";                  Keys = "desktop workstation torre estacao" }
    [pscustomobject]@{ Slide = 1; Target = "CardProtoRaioX";    Tag = "02 ENSAIO";    Title = "Protocolo 01: Diagnostico Rapido (Raio-X)";  Desc = "Auditoria (~5-7s) zero carga: SMART, bateria, WHEA, Win7d e compliance.";      Keys = "raiox raio-x auditoria rapida 5s whea win7d" }
    [pscustomobject]@{ Slide = 1; Target = "CardProtoCorp";     Tag = "02 ENSAIO";    Title = "Protocolo 02: Homologacao Corporativa";      Desc = "Ciclo padrao (~6 min) com navegador multi-abas isolado e FurMark 720p.";       Keys = "corporativo office homologacao multi-abas" }
    [pscustomobject]@{ Slide = 1; Target = "CardProtoPesado";   Tag = "02 ENSAIO";    Title = "Protocolo 03: Ensaio Intensivo (Burn-in)";   Desc = "Carga maxima sustentada 12-15 min + auto-provisionamento completo.";           Keys = "pesado burnin burn-in estresse maximo cad 4k" }
    [pscustomobject]@{ Slide = 2; Target = "ChkPrepararTudo";   Tag = "03 PARAMETROS";Title = "Auto-Provisionar Kit antes do Ensaio";       Desc = "Prepara FurMark, LHM e massa pesada automaticamente ao iniciar.";              Keys = "provisionar baixar preparar automatico tudo" }
    [pscustomobject]@{ Slide = 2; Target = "ChkLimpeza";        Tag = "03 PARAMETROS";Title = "Higienizacao Segura de Temporarios";         Desc = "Remove arquivos temporarios e caches multi-usuario sem tocar em dados pessoais."; Keys = "limpeza temp cache usuarios higienizacao" }
    [pscustomobject]@{ Slide = 2; Target = "ChkEnergia";        Tag = "03 PARAMETROS";Title = "Alto Desempenho Automatico (Powercfg)";      Desc = "Ativa plano de energia Alto Desempenho antes da bateria de testes.";            Keys = "energia alto desempenho powercfg plano" }
    [pscustomobject]@{ Slide = 2; Target = "ChkAbasReais";      Tag = "03 PARAMETROS";Title = "Navegador Multi-Abas Isolado (Edge/Chrome)"; Desc = "Abre perfil temporario isolado com 18 a 25 abas HTML5 para medir fluidez.";     Keys = "navegador abas edge chrome multitarefa" }
    [pscustomobject]@{ Slide = 2; Target = "ChkFurOficial";     Tag = "03 PARAMETROS";Title = "Benchmark Geeks3D FurMark 2 Oficial";        Desc = "Executa stress OpenGL/GPU oficial com leitura de FPS e temperatura.";          Keys = "furmark gpu opengl placa video" }
    [pscustomobject]@{ Slide = 2; Target = "CmbDuracao";        Tag = "03 PARAMETROS";Title = "Duracao Alvo do Ensaio (5 a 30 min)";        Desc = "Define tempo personalizado de estresse sustentado.";                           Keys = "duracao tempo minutos quick rapido" }
    [pscustomobject]@{ Slide = 2; Target = "BtnPrepararTudo";   Tag = "03 PARAMETROS";Title = "Provisionar Kit Completo (1 Clique)";        Desc = "Baixa ferramentas portateis e gera massa de dados pesada offline em C#.";      Keys = "kit arquivos pesados gerar baixar preparar" }
    [pscustomobject]@{ Slide = 2; Target = "BtnCopiarLocal";    Tag = "03 PARAMETROS";Title = "Copiar Massa para C:\TesteMaquinas_Local";   Desc = "Copia arquivos pesados para teste manual no Excel, AutoCAD, Blender, etc.";    Keys = "copiar local teste manual excel autocad photoshop" }
    [pscustomobject]@{ Slide = 2; Target = "BtnLhm";            Tag = "03 PARAMETROS";Title = "LibreHardwareMonitor & PawnIO (Sensores C)"; Desc = "Abre interface de sensores ou instala driver oficial PawnIO no Windows 11.";   Keys = "lhm sensors temperatura pawnio driver" }
    [pscustomobject]@{ Slide = 3; Target = "TxtPatrimonio";     Tag = "04 ATIVO";     Title = "Patrimonio, Setor e Responsavel Tecnico";    Desc = "Identificacao de inventario gravada no laudo HTML/PDF, CSV e Dashboard.";      Keys = "patrimonio setor tecnico inventario ativo tag" }
    [pscustomobject]@{ Slide = 3; Target = "CfgPasta";          Tag = "04 ATIVO";     Title = "Diretorio Central em Rede (UNC)";            Desc = "Consolida automaticamente laudos HTML, CSV (86 KPIs) e Dashboard da frota.";   Keys = "pasta central rede unc servidor compartilhamento" }
    [pscustomobject]@{ Slide = 3; Target = "CfgWebhook";        Tag = "04 ATIVO";     Title = "Notificacoes Webhook (Discord / Teams)";     Desc = "Dispara alertas JSON automaticos para ocorrencias criticas ou em toda coleta."; Keys = "webhook discord teams alerta notificacao" }
    [pscustomobject]@{ Slide = 3; Target = "BtnDashboard";      Tag = "04 ATIVO";     Title = "Dashboard Consolidado Offline (86 KPIs)";    Desc = "Abre DASHBOARD_FURYBENCH.html com comparativo completo da frota.";             Keys = "dashboard frota csv comparativo historico" }
    [pscustomobject]@{ Slide = 3; Target = "BtnRelatorios";     Tag = "04 ATIVO";     Title = "Repositorio de Laudos HTML / PDF";           Desc = "Abre a pasta resultados\ contendo todos os relatorios individuais gerados.";    Keys = "relatorios laudos pasta pdf resultados html" }
)

function Update-SearchDropdown {
    $q = if ($TxtSearch.Text) { $TxtSearch.Text.Trim().ToLowerInvariant() } else { "" }
    $TxtSearchPlaceholder.Visibility = if ([string]::IsNullOrEmpty($TxtSearch.Text)) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
    $BtnClearSearch.Visibility       = if ([string]::IsNullOrEmpty($TxtSearch.Text)) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }

    if ([string]::IsNullOrWhiteSpace($q)) {
        $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Collapsed
        $LstSearchResults.Items.Clear()
        return
    }

    $matches = @($script:SearchIndex | Where-Object {
        ($_.Title.ToLowerInvariant() -like "*$q*") -or
        ($_.Desc.ToLowerInvariant()  -like "*$q*") -or
        ($_.Keys.ToLowerInvariant()  -like "*$q*") -or
        ($_.Tag.ToLowerInvariant()   -like "*$q*")
    })

    $LstSearchResults.Items.Clear()
    if ($matches.Count -eq 0) {
        $TxtSearchCount.Text = "NENHUM MODULO ENCONTRADO PARA '$($q.ToUpper())'"
        $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Visible
        return
    }

    $TxtSearchCount.Text = "$($matches.Count) RESULTADO(S) — CLIQUE OU PRESSIONE ENTER"
    foreach ($m in $matches) {
        $sp = New-Object System.Windows.Controls.StackPanel
        $hdr = New-Object System.Windows.Controls.StackPanel
        $hdr.Orientation = [System.Windows.Controls.Orientation]::Horizontal
        $tagTb = New-Object System.Windows.Controls.TextBlock
        $tagTb.Text = "[$($m.Tag)]  "
        $tagTb.FontFamily = New-Object System.Windows.Media.FontFamily("Consolas")
        $tagTb.FontSize = 10
        $tagTb.FontWeight = [System.Windows.FontWeights]::Bold
        $tagTb.Foreground = $brAccent
        $titTb = New-Object System.Windows.Controls.TextBlock
        $titTb.Text = $m.Title
        $titTb.FontWeight = [System.Windows.FontWeights]::Bold
        $titTb.FontSize = 12
        $titTb.Foreground = $brWhite
        $null = $hdr.Children.Add($tagTb)
        $null = $hdr.Children.Add($titTb)

        $descTb = New-Object System.Windows.Controls.TextBlock
        $descTb.Text = $m.Desc
        $descTb.FontSize = 11
        $descTb.Foreground = $brMuted
        $descTb.TextWrapping = [System.Windows.TextWrapping]::Wrap
        $descTb.Margin = New-Object System.Windows.Thickness(0, 2, 0, 0)

        $null = $sp.Children.Add($hdr)
        $null = $sp.Children.Add($descTb)

        $lbi = New-Object System.Windows.Controls.ListBoxItem
        $lbi.Content = $sp
        $lbi.Tag = $m
        $null = $LstSearchResults.Items.Add($lbi)
    }
    $LstSearchResults.SelectedIndex = 0
    $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Visible
}

function Invoke-SearchSelection {
    $sel = $LstSearchResults.SelectedItem
    if ($sel -and $sel.Tag) {
        $item = $sel.Tag
        Show-FurySlide -Index $item.Slide
        $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Collapsed
        $targetCtrl = $win.FindName($item.Target)
        if ($targetCtrl) {
            try { $targetCtrl.Focus() | Out-Null } catch { }
        }
    }
}

$TxtSearch.Add_TextChanged({ Update-SearchDropdown })
$BtnClearSearch.Add_Click({
    $TxtSearch.Text = ""
    $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Collapsed
    $TxtSearch.Focus() | Out-Null
})
$LstSearchResults.Add_MouseLeftButtonUp({ Invoke-SearchSelection })
$TxtSearch.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::Enter) {
        Invoke-SearchSelection
        $e.Handled = $true
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Escape) {
        $SearchResultsPanel.Visibility = [System.Windows.Visibility]::Collapsed
        $e.Handled = $true
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Down -and $LstSearchResults.Items.Count -gt 0) {
        if ($LstSearchResults.SelectedIndex -lt ($LstSearchResults.Items.Count - 1)) { $LstSearchResults.SelectedIndex++ }
        $e.Handled = $true
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Up -and $LstSearchResults.Items.Count -gt 0) {
        if ($LstSearchResults.SelectedIndex -gt 0) { $LstSearchResults.SelectedIndex-- }
        $e.Handled = $true
    }
})

$win.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq [System.Windows.Input.Key]::F -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control)) {
        $TxtSearch.Focus() | Out-Null
        $TxtSearch.SelectAll()
        $e.Handled = $true
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Right -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Alt)) {
        Show-FurySlide -Index ($script:CurrentSlide + 1)
        $e.Handled = $true
    } elseif ($e.Key -eq [System.Windows.Input.Key]::Left -and ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Alt)) {
        Show-FurySlide -Index ($script:CurrentSlide - 1)
        $e.Handled = $true
    }
})

function Run-FuryPrepAction([string]$Acao) {
    if (-not (Test-Path -LiteralPath $PrepScript)) {
        [System.Windows.MessageBox]::Show($win, "Modulo scripts\preparar_kit.ps1 nao localizado.", "FURYBENCH PRO v5.0") | Out-Null
        return
    }
    $prepArgs = New-Object System.Collections.Generic.List[string]
    @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PrepScript`"", "-Acao", $Acao) | ForEach-Object { $prepArgs.Add($_) }
    if ($script:Cfg.PastaCentral) { $prepArgs.Add("-PastaCentral"); $prepArgs.Add("`"$($script:Cfg.PastaCentral.Trim().Replace('"',''))`"") }
    if ($script:Cfg.UrlPesados)   { $prepArgs.Add("-UrlPesados");   $prepArgs.Add("`"$($script:Cfg.UrlPesados.Trim().Replace('"',''))`"") }

    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $prepArgs.ToArray() -WorkingDirectory $KitRoot -PassThru
    $proc.WaitForExit()
    Refresh-FuryHubBadges
}

$BadgeTools.Add_MouseLeftButtonDown({ Run-FuryPrepAction -Acao "Ferramentas"; & $syncUi })
$BadgeHeavy.Add_MouseLeftButtonDown({ Run-FuryPrepAction -Acao "Pesados"; & $syncUi })

$BtnPrepararTudo.Add_Click({
    Run-FuryPrepAction -Acao "Tudo"
    & $syncUi
    if ($script:Kit.ToolsReady -and $script:Kit.CoreHeavyOk) {
        [System.Windows.MessageBox]::Show($win, "Provisionamento concluido com sucesso.`nFerramentas e massa de dados ($($script:Kit.HeavyCount)/12 · $($script:Kit.HeavyGB) GB) verificadas.", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
    }
})

$BtnCopiarLocal.Add_Click({
    try {
        Run-FuryPrepAction -Acao "CopiarLocal"
        & $syncUi
    } catch {
        [System.Windows.MessageBox]::Show($win, "Falha ao copiar arquivos para C:\TesteMaquinas_Local:`n$($_.Exception.Message)", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    }
})

$BtnElevarAdmin.Add_Click({
    try {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList "-STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$SelfScript`""
        $win.Close()
    } catch {
        [System.Windows.MessageBox]::Show("Elevacao para Administrador cancelada pelo operador.", "FURYBENCH PRO v5.0") | Out-Null
    }
})

$BtnDashboard.Add_Click({
    if (Test-Path -LiteralPath $DashboardHtml) {
        Start-Process $DashboardHtml
    } else {
        $ans = [System.Windows.MessageBox]::Show("Nenhum dashboard foi gerado nesta pasta ate o momento.`n`nDeseja abrir o diretorio de relatorios?", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Information)
        if ($ans -eq [System.Windows.MessageBoxResult]::Yes) {
            if (-not (Test-Path $ResDir)) { New-Item -ItemType Directory -Path $ResDir -Force | Out-Null }
            Start-Process explorer.exe -ArgumentList "`"$ResDir`""
        }
    }
})

$BtnRelatorios.Add_Click({
    if (-not (Test-Path $ResDir)) { New-Item -ItemType Directory -Path $ResDir -Force | Out-Null }
    Start-Process explorer.exe -ArgumentList "`"$ResDir`""
})

$BtnFurMark.Add_Click({
    if (Test-Path $FurGuiExe) {
        Start-Process -FilePath $FurGuiExe -WorkingDirectory (Split-Path -Parent $FurGuiExe)
    } elseif (Test-Path $FurCliExe) {
        Start-Process -FilePath $FurCliExe -WorkingDirectory (Split-Path -Parent $FurCliExe)
    } else {
        Run-FuryPrepAction -Acao "Ferramentas"
        & $syncUi
    }
})

$BtnLhm.Add_Click({
    if (Test-Path $LhmExe) {
        Start-Process -FilePath $LhmExe -WorkingDirectory (Split-Path -Parent $LhmExe)
    } else {
        Run-FuryPrepAction -Acao "Ferramentas"
        & $syncUi
    }
})

$BtnPawnIo.Add_Click({
    $msg = "O driver oficial PawnIO (~3.3 MB, github.com/namazso/PawnIO.Setup) habilita leitura direta dos registradores termicos de CPU no Windows 11.`n`nDeseja baixar e executar o instalador agora (requer elevacao Administrador)?"
    $resp = [System.Windows.MessageBox]::Show($win, $msg, "Instalar Driver PawnIO", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($resp -ne [System.Windows.MessageBoxResult]::Yes) { return }
    try {
        Run-FuryPrepAction -Acao "PawnIO"
    } catch {
        [System.Windows.MessageBox]::Show($win, "Falha ao executar PawnIO_setup.exe:`n$($_.Exception.Message)", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    }
    & $syncUi
})

$BtnTestarHook.Add_Click({
    $url = $CfgWebhook.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($url)) {
        [System.Windows.MessageBox]::Show($win, "Informe uma URL de Webhook antes de executar o teste.", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
        return
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $body = @{
            content = "[FURYBENCH PRO v5.0] Validacao de integracao Webhook confirmada na estacao $env:COMPUTERNAME."
            text    = "[FURYBENCH PRO v5.0] Validacao de integracao Webhook confirmada na estacao $env:COMPUTERNAME."
            evento  = "teste_webhook"
            maquina = $env:COMPUTERNAME
        } | ConvertTo-Json -Depth 3
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
        $null = Invoke-RestMethod -Uri $url -Method Post -Body $bytes -ContentType "application/json; charset=utf-8" -TimeoutSec 10
        [System.Windows.MessageBox]::Show($win, "Integracao Webhook testada com sucesso.", "Teste de Webhook", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
    } catch {
        [System.Windows.MessageBox]::Show($win, "Falha na comunicacao com o Webhook:`n$($_.Exception.Message)", "Teste de Webhook", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    }
})

$BtnSalvarConfig.Add_Click({
    $newCfg = [ordered]@{
        TecnicoPadrao = if ($TxtTecnico.Text) { $TxtTecnico.Text.Trim() } else { "" }
        PastaCentral  = if ($CfgPasta.Text)   { $CfgPasta.Text.Trim() }   else { "" }
        WebhookUrl    = if ($CfgWebhook.Text) { $CfgWebhook.Text.Trim() } else { "" }
        UrlPesados    = if ($CfgUrlPesados.Text) { $CfgUrlPesados.Text.Trim() } else { "" }
        AlertarSempre = [bool]$CfgSempre.IsChecked
    }
    $json = $newCfg | ConvertTo-Json -Depth 3
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($ConfigFile, $json, $utf8Bom)
    $script:Cfg = [pscustomobject]$newCfg
    Refresh-FuryHubBadges
    [System.Windows.MessageBox]::Show($win, "Configuracoes salvas em scripts\furybench_config.json.", "FURYBENCH PRO v5.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
})

function Add-FuryCommonArgs {
    param([System.Collections.IList]$ArgList)
    $pat = if ($TxtPatrimonio.Text) { $TxtPatrimonio.Text.Trim().Replace('"', '') } else { "" }
    $set = if ($TxtSetor.Text)      { $TxtSetor.Text.Trim().Replace('"', '') } else { "" }
    $tec = if ($TxtTecnico.Text)    { $TxtTecnico.Text.Trim().Replace('"', '') } else { "" }
    $shr = if ($CfgPasta.Text)      { $CfgPasta.Text.Trim().Replace('"', '') } else { "" }
    $whk = if ($CfgWebhook.Text)    { $CfgWebhook.Text.Trim().Replace('"', '') } else { "" }
    $uPs = if ($CfgUrlPesados.Text) { $CfgUrlPesados.Text.Trim().Replace('"', '') } else { "" }
    if ($pat) { $ArgList.Add("-Patrimonio");   $ArgList.Add("`"$pat`"") }
    if ($set) { $ArgList.Add("-Setor");        $ArgList.Add("`"$set`"") }
    if ($tec) { $ArgList.Add("-Tecnico");      $ArgList.Add("`"$tec`"") }
    if ($shr) { $ArgList.Add("-PastaCentral"); $ArgList.Add("`"$shr`"") }
    if ($whk) { $ArgList.Add("-WebhookUrl");   $ArgList.Add("`"$whk`"") }
    if ($uPs) { $ArgList.Add("-UrlPesados");   $ArgList.Add("`"$uPs`"") }
    if ($CfgSempre.IsChecked) { $ArgList.Add("-AlertarSempre") }
}

$BtnRaioX.Add_Click({
    $st = Get-SelectionState
    $psArgs = New-Object System.Collections.Generic.List[string]
    @("-NoExit", "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$BenchScript`"", "-TipoEstacao", $st.Estacao, "-SomenteAuditoria") | ForEach-Object { $psArgs.Add($_) }
    Add-FuryCommonArgs -ArgList $psArgs
    Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs.ToArray() -WorkingDirectory $KitRoot
    $win.Close()
})

$BtnIniciar.Add_Click({
    $st = Get-SelectionState
    $psArgs = New-Object System.Collections.Generic.List[string]
    if ($st.Modo -eq "Raio-X") {
        @("-NoExit", "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$BenchScript`"", "-TipoEstacao", $st.Estacao, "-SomenteAuditoria") | ForEach-Object { $psArgs.Add($_) }
    } else {
        @("-NoExit", "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$BenchScript`"", "-TipoEstacao", $st.Estacao, "-Modo", $st.Modo) | ForEach-Object { $psArgs.Add($_) }
        $durTag = [int]$CmbDuracao.SelectedItem.Tag
        if ($durTag -gt 0) { $psArgs.Add("-DuracaoMinutos"); $psArgs.Add("$durTag") }
        if ($ChkQuick.IsChecked) { $psArgs.Add("-Quick") }
        if ($ChkPrepararTudo.IsChecked) { $psArgs.Add("-PrepararTudo") }
        if (-not $ChkLimpeza.IsChecked) {
            $psArgs.Add("-SemLimpeza")
        } elseif (-not $ChkOutrosUsuarios.IsChecked) {
            $psArgs.Add("-SomenteUsuarioAtual")
        }
        if (-not $ChkEnergia.IsChecked) { $psArgs.Add("-SemAltoDesempenho") }
        if (-not $ChkAbasReais.IsChecked) { $psArgs.Add("-SemNavegadorAbas") }
        if (-not $ChkFurOficial.IsChecked) { $psArgs.Add("-SemFurMarkOficial") }
    }
    Add-FuryCommonArgs -ArgList $psArgs

    Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs.ToArray() -WorkingDirectory $KitRoot
    $win.Close()
})

if ($TestLoadOnly) {
    foreach ($n in @("Slide0","Slide1","Slide2","Slide3","BtnNav0","BtnNav1","BtnNav2","BtnNav3","TxtSearch","BtnClearSearch","LstSearchResults","BtnPrevSlide","BtnNextSlide","BtnRefreshHealth","TxtCpuHealthVal","TxtRamHealthVal","TxtDiskHealthVal","TxtBatHealthVal","BtnIniciar","BtnRaioX","BtnPrepararTudo","BtnCopiarLocal","BtnDashboard","BtnRelatorios")) {
        $obj = $win.FindName($n)
        if ($null -eq $obj) { throw "Missing control in XAML: $n" }
    }
    # Testa pesquisa programaticamente no -TestLoadOnly
    $TxtSearch.Text = "bateria"
    Update-SearchDropdown
    $searchHits = $LstSearchResults.Items.Count
    $TxtSearch.Text = ""
    Write-Host ("LAUNCHER_LOAD_OK Estacao={0} Slides=4 SearchHits={1} Cpu=""{2}"" Ram=""{3}"" Disk=""{4}"" Bat=""{5}"" HeavyCount={6} IsAdmin={7}" -f $script:Hw.DetectedType, $searchHits, $TxtCpuHealthVal.Text, $TxtRamHealthVal.Text, $TxtDiskHealthVal.Text, $TxtBatHealthVal.Text, $script:Kit.HeavyCount, $script:IsAdmin)
    exit 0
}

$null = $win.ShowDialog()
