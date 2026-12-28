$ErrorActionPreference = "Stop"

$ScriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($ScriptDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$KitRoot   = Split-Path -Parent $ScriptDir
$CscExe    = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$RefRoot   = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319"

if (-not (Test-Path -LiteralPath $CscExe)) {
    throw "Compilador C# nao localizado em $CscExe"
}

$BinDir    = Join-Path $ScriptDir "bin"
$RelDir    = Join-Path $KitRoot "release_assets"
$DlDir     = Join-Path $env:USERPROFILE "Downloads"
$IcoPath   = Join-Path $ScriptDir "furybench.ico"
$AppExe    = Join-Path $KitRoot "FURYBENCH.exe"
$UninstExe = Join-Path $BinDir "Uninstall.exe"
$PortZip   = Join-Path $RelDir "FURYBENCH_PRO_Portatil_Completo_Tools.zip"
$PayloadZip = Join-Path $BinDir "payload.zip"
$SetupExe  = Join-Path $RelDir "FURYBENCH_PRO_Setup.exe"

New-Item -ItemType Directory -Path $BinDir -Force | Out-Null
New-Item -ItemType Directory -Path $RelDir -Force | Out-Null

# 1. Regenera icone multi-resolucao app/furybench.ico
$iconCs = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

public static class FuryBuildIconGen {
    public static void Generate(string outPath) {
        int[] sizes = new int[] { 16, 32, 48, 256 };
        List<byte[]> pngList = new List<byte[]>();
        foreach (int sz in sizes) {
            using (Bitmap bmp = new Bitmap(sz, sz, PixelFormat.Format32bppArgb))
            using (Graphics g = Graphics.FromImage(bmp)) {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                using (LinearGradientBrush bgBrush = new LinearGradientBrush(
                    new Rectangle(0, 0, sz, sz),
                    Color.FromArgb(0x0B, 0x1F, 0x17),
                    Color.FromArgb(0x1A, 0x3E, 0x2F),
                    135.0f)) {
                    g.FillRectangle(bgBrush, 0, 0, sz, sz);
                }

                float bw = Math.Max(1.0f, sz / 32.0f);
                using (Pen borderPen = new Pen(Color.FromArgb(0x3E, 0x6B, 0x55), bw)) {
                    float inset = bw / 2.0f;
                    g.DrawRectangle(borderPen, inset, inset, sz - bw, sz - bw);
                }

                float barH = Math.Max(2.0f, sz * 0.125f);
                float pad = Math.Max(2.0f, sz * 0.14f);
                float barY = sz - pad - barH;
                using (SolidBrush goldBrush = new SolidBrush(Color.FromArgb(0xE8, 0xC1, 0x5A))) {
                    g.FillRectangle(goldBrush, pad, barY, sz - (pad * 2.0f), barH);
                }

                using (SolidBrush textBrush = new SolidBrush(Color.FromArgb(0xE9, 0xF7, 0xD9))) {
                    float topY = pad + (sz >= 32 ? sz * 0.04f : 0.0f);
                    float letH = Math.Max(6.0f, barY - topY - Math.Max(1.5f, sz * 0.09f));
                    float st = Math.Max(1.5f, sz * 0.115f);
                    float leftX = pad;
                    float midGap = Math.Max(1.5f, sz * 0.08f);
                    float letW = ((sz - (pad * 2.0f)) - midGap) * 0.48f;

                    g.FillRectangle(textBrush, leftX, topY, st, letH);
                    g.FillRectangle(textBrush, leftX, topY, letW, st);
                    g.FillRectangle(textBrush, leftX, topY + (letH * 0.44f) - (st * 0.45f), letW * 0.78f, st * 0.9f);

                    float bX = leftX + letW + midGap;
                    float bW = (sz - pad) - bX;
                    g.FillRectangle(textBrush, bX, topY, st, letH);
                    g.FillRectangle(textBrush, bX, topY, bW - st * 0.35f, st);
                    g.FillRectangle(textBrush, bX, topY + (letH * 0.48f) - (st * 0.45f), bW - st * 0.35f, st * 0.9f);
                    g.FillRectangle(textBrush, bX, topY + letH - st, bW - st * 0.35f, st);
                    g.FillRectangle(textBrush, bX + bW - st, topY + st * 0.35f, st, (letH * 0.48f) - st * 0.45f);
                    g.FillRectangle(textBrush, bX + bW - st, topY + (letH * 0.48f) + st * 0.1f, st, letH - (letH * 0.48f) - st * 0.45f);
                }

                using (MemoryStream ms = new MemoryStream()) {
                    bmp.Save(ms, ImageFormat.Png);
                    pngList.Add(ms.ToArray());
                }
            }
        }

        using (FileStream fs = new FileStream(outPath, FileMode.Create, FileAccess.Write))
        using (BinaryWriter bw = new BinaryWriter(fs)) {
            bw.Write((ushort)0);
            bw.Write((ushort)1);
            bw.Write((ushort)sizes.Length);
            int offset = 6 + (16 * sizes.Length);
            for (int i = 0; i < sizes.Length; i++) {
                int s = sizes[i];
                byte[] data = pngList[i];
                bw.Write((byte)(s >= 256 ? 0 : s));
                bw.Write((byte)(s >= 256 ? 0 : s));
                bw.Write((byte)0);
                bw.Write((byte)0);
                bw.Write((ushort)1);
                bw.Write((ushort)32);
                bw.Write((uint)data.Length);
                bw.Write((uint)offset);
                offset += data.Length;
            }
            for (int i = 0; i < pngList.Count; i++) bw.Write(pngList[i]);
        }
    }
}
"@

if (-not ("FuryBuildIconGen" -as [type])) {
    Add-Type -TypeDefinition $iconCs -ReferencedAssemblies System.Drawing
}
[FuryBuildIconGen]::Generate($IcoPath)
Write-Host "[1/6] Icone gerado: $IcoPath ($((Get-Item $IcoPath).Length) bytes)" -ForegroundColor Cyan

# 2. Compila FURYBENCH.exe na raiz do repositorio
& $CscExe /nologo /target:winexe /platform:anycpu /optimize+ /utf8output `
    "/out:$AppExe" `
    "/win32icon:$IcoPath" `
    "/reference:$RefRoot\System.dll" `
    "/reference:$RefRoot\System.Core.dll" `
    "/reference:$RefRoot\System.Drawing.dll" `
    "/reference:$RefRoot\System.Management.dll" `
    "/reference:$RefRoot\System.Web.Extensions.dll" `
    "/reference:$RefRoot\System.Windows.Forms.dll" `
    "/reference:$RefRoot\System.Xml.dll" `
    "/resource:$ScriptDir\ui\index.html,ui.index.html" `
    "/resource:$ScriptDir\ui\styles.css,ui.styles.css" `
    "/resource:$ScriptDir\ui\app.js,ui.app.js" `
    "/resource:$IcoPath,ui.favicon.ico" `
    "$ScriptDir\src\TelemetryService.cs" `
    "$ScriptDir\src\NetworkService.cs" `
    "$ScriptDir\src\KitService.cs" `
    "$ScriptDir\src\JobRunner.cs" `
    "$ScriptDir\src\Program.cs"
if ($LASTEXITCODE -ne 0) { throw "Falha ao compilar FURYBENCH.exe (exit $LASTEXITCODE)" }
Write-Host "[2/6] Aplicativo compilado: $AppExe ($(([Math]::Round((Get-Item $AppExe).Length / 1KB, 1))) KB)" -ForegroundColor Green

# 3. Compila Uninstall.exe em app/bin/
& $CscExe /nologo /target:winexe /platform:anycpu /optimize+ /utf8output `
    "/out:$UninstExe" `
    "/win32icon:$IcoPath" `
    "/reference:$RefRoot\System.dll" `
    "/reference:$RefRoot\System.Core.dll" `
    "/reference:$RefRoot\System.Drawing.dll" `
    "/reference:$RefRoot\System.Web.Extensions.dll" `
    "/reference:$RefRoot\System.Windows.Forms.dll" `
    "$ScriptDir\installer\UninstallProgram.cs"
if ($LASTEXITCODE -ne 0) { throw "Falha ao compilar Uninstall.exe (exit $LASTEXITCODE)" }
Write-Host "[3/6] Desinstalador compilado: $UninstExe ($(([Math]::Round((Get-Item $UninstExe).Length / 1KB, 1))) KB)" -ForegroundColor Green

# Helper para montar ZIP com controle de compressao e higiene rigorosa
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$storedExts = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
foreach ($ext in @(".dz", ".zip", ".png", ".jpg")) { $null = $storedExts.Add($ext) }
$excludedNames = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
foreach ($fn in @("_furmark_log.txt", "LibreHardwareMonitor.config", "furybench_config.json", "PawnIO_setup.exe", "Thumbs.db", "Desktop.ini", "Uninstall.exe", "install_meta.json")) {
    $null = $excludedNames.Add($fn)
}

$entries = New-Object 'System.Collections.Generic.List[object]'
$singleFiles = @(
    "FURYBENCH.exe",
    "FURYBENCH.bat",
    "LEIA-ME.txt",
    "README.md",
    "scripts\benchmark.ps1",
    "scripts\launcher.ps1",
    "scripts\preparar_kit.ps1",
    "scripts\gerar_arquivos.py",
    "scripts\furybench_config.exemplo.json",
    "resultados\.gitkeep",
    "arquivos_pesados\04_dev_banco_e_compactacao\consultas_teste.sql"
)

foreach ($rel in $singleFiles) {
    $full = Join-Path $KitRoot $rel
    if (-not (Test-Path -LiteralPath $full)) { throw "Arquivo obrigatorio ausente: $full" }
    $entries.Add([pscustomobject]@{ Full = $full; Rel = ($rel -replace '\\', '/') })
}

foreach ($toolSub in @("FurMark", "LibreHardwareMonitor")) {
    $tDir = Join-Path (Join-Path $KitRoot "ferramentas") $toolSub
    if (-not (Test-Path -LiteralPath $tDir)) { throw "Pasta de ferramenta ausente: $tDir" }
    $tFiles = Get-ChildItem -LiteralPath $tDir -Recurse -File | Sort-Object FullName
    foreach ($tf in $tFiles) {
        if ($excludedNames.Contains($tf.Name) -or $tf.Name.ToLowerInvariant().StartsWith("pawnio")) { continue }
        $rel = $tf.FullName.Substring($KitRoot.Length + 1) -replace '\\', '/'
        $entries.Add([pscustomobject]@{ Full = $tf.FullName; Rel = $rel })
    }
}

function Write-FuryZipPackage {
    param(
        [string]$OutZipPath,
        [string]$Prefix,
        [System.Collections.IList]$FileList,
        [string]$ExtraUninstallExe = ""
    )
    if (Test-Path -LiteralPath $OutZipPath) { Remove-Item -LiteralPath $OutZipPath -Force }
    $fs = [System.IO.File]::Open($OutZipPath, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite)
    try {
        $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            foreach ($item in $FileList) {
                $arc = if ($Prefix) { "$Prefix/$($item.Rel)" } else { $item.Rel }
                $ext = [System.IO.Path]::GetExtension($item.Full)
                $lvl = if ($storedExts.Contains($ext)) { [System.IO.Compression.CompressionLevel]::NoCompression } else { [System.IO.Compression.CompressionLevel]::Optimal }
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $item.Full, $arc, $lvl)
            }
            if ($ExtraUninstallExe) {
                $arcUn = if ($Prefix) { "$Prefix/Uninstall.exe" } else { "Uninstall.exe" }
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $ExtraUninstallExe, $arcUn, [System.IO.Compression.CompressionLevel]::Optimal)
            }
        } finally {
            $za.Dispose()
        }
    } finally {
        $fs.Dispose()
    }
}

# 4. Gera ZIP Portatil
Write-FuryZipPackage -OutZipPath $PortZip -Prefix "FURYBENCH_PRO" -FileList $entries
$portBytes = (Get-Item $PortZip).Length
$portMiB = [Math]::Round($portBytes / 1MB, 2)
Write-Host "[4/6] Pacote Portatil gerado: $PortZip ($portMiB MiB | $($entries.Count) entradas)" -ForegroundColor Green

# 5. Gera payload.zip (raiz direta + Uninstall.exe) e compila Setup.exe
Write-FuryZipPackage -OutZipPath $PayloadZip -Prefix "" -FileList $entries -ExtraUninstallExe $UninstExe
$payBytes = (Get-Item $PayloadZip).Length
Write-Host "[5/6] Payload empacotado: $PayloadZip ($([Math]::Round($payBytes / 1MB, 2)) MiB). Compilando Setup.exe..." -ForegroundColor Cyan

if (Test-Path -LiteralPath $SetupExe) { Remove-Item -LiteralPath $SetupExe -Force }
& $CscExe /nologo /target:winexe /platform:anycpu /optimize+ /utf8output `
    "/out:$SetupExe" `
    "/win32icon:$IcoPath" `
    "/reference:$RefRoot\System.dll" `
    "/reference:$RefRoot\System.Core.dll" `
    "/reference:$RefRoot\System.Drawing.dll" `
    "/reference:$RefRoot\System.IO.Compression.dll" `
    "/reference:$RefRoot\System.IO.Compression.FileSystem.dll" `
    "/reference:$RefRoot\System.Web.Extensions.dll" `
    "/reference:$RefRoot\System.Windows.Forms.dll" `
    "/resource:$PayloadZip,FuryBench.payload.zip" `
    "$ScriptDir\installer\SetupProgram.cs"
if ($LASTEXITCODE -ne 0) { throw "Falha ao compilar Setup.exe (exit $LASTEXITCODE)" }

$setupBytes = (Get-Item $SetupExe).Length
$setupMiB = [Math]::Round($setupBytes / 1MB, 2)
Write-Host "[5/6] Instalador compilado: $SetupExe ($setupMiB MiB)" -ForegroundColor Green

# 6. Valida integridade, raiz, limites (< 48 MiB) e copia para Downloads
$limitBytes = 48L * 1024L * 1024L
if ($portBytes -ge $limitBytes) { throw "Portatil ZIP excedeu 48 MiB: $portMiB MiB" }
if ($setupBytes -ge $limitBytes) { throw "Setup.exe excedeu 48 MiB: $setupMiB MiB" }

foreach ($zp in @($PortZip, $PayloadZip)) {
    $rza = [System.IO.Compression.ZipFile]::OpenRead($zp)
    try {
        if ($rza.Entries.Count -lt 50) { throw "ZIP incompleto: $zp" }
        foreach ($ent in $rza.Entries) {
            if ($ent.FullName -match 'furybench_config\.json$|PawnIO_setup\.exe$|_furmark_log\.txt$|LibreHardwareMonitor\.config$|\.html$') {
                throw "Item proibido encontrado no pacote ${zp}: $($ent.FullName)"
            }
        }
    } finally {
        $rza.Dispose()
    }
}

$portArch = [System.IO.Compression.ZipFile]::OpenRead($PortZip)
try {
    $rootItems = @($portArch.Entries | ForEach-Object {
        $segs = $_.FullName.Split('/')
        if ($segs.Length -eq 2) { $segs[1] }
    } | Sort-Object -Unique)
    $expectedRoot = @("FURYBENCH.bat", "FURYBENCH.exe", "LEIA-ME.txt", "README.md")
    if (($rootItems -join ',') -ne ($expectedRoot -join ',')) {
        throw "Raiz inesperada no ZIP portatil: $($rootItems -join ', ')"
    }
} finally {
    $portArch.Dispose()
}

if (-not (Test-Path -LiteralPath $DlDir)) { New-Item -ItemType Directory -Path $DlDir -Force | Out-Null }
$dlPort  = Join-Path $DlDir ([System.IO.Path]::GetFileName($PortZip))
$dlSetup = Join-Path $DlDir ([System.IO.Path]::GetFileName($SetupExe))
Copy-Item -LiteralPath $PortZip  -Destination $dlPort  -Force
Copy-Item -LiteralPath $SetupExe -Destination $dlSetup -Force

if ((Get-Item $dlPort).Length -ne $portBytes)   { throw "Divergencia de bytes na copia Downloads do ZIP portatil" }
if ((Get-Item $dlSetup).Length -ne $setupBytes) { throw "Divergencia de bytes na copia Downloads do Setup.exe" }

Write-Host "[6/6] Build e empacotamento concluidos com exito!" -ForegroundColor Green
Write-Host ("  PORTATIL : {0} ({1} MiB) -> {2}" -f $PortZip, $portMiB, $dlPort) -ForegroundColor Gray
Write-Host ("  SETUP    : {0} ({1} MiB) -> {2}" -f $SetupExe, $setupMiB, $dlSetup) -ForegroundColor Gray
