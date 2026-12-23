param(
    [ValidateSet("Tudo", "Ferramentas", "Pesados", "PawnIO", "CopiarLocal", "SomenteVerificar")]
    [string]$Acao = "Tudo",
    [string]$PastaCentral = "",
    [string]$UrlPesados = "",
    [switch]$IncluirPawnIo,
    [switch]$ForcarRegerar
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($ScriptDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$KitRoot = Split-Path -Parent $ScriptDir
$ToolsDir = Join-Path $KitRoot "ferramentas"
$FurDest  = Join-Path $ToolsDir "FurMark"
$LhmDest  = Join-Path $ToolsDir "LibreHardwareMonitor"
$ArqDir   = Join-Path $KitRoot "arquivos_pesados"

# Carrega defaults de config se nao informados via argumento
$AppDataCfg = Join-Path (Join-Path $env:APPDATA "FURYBENCH PRO") "furybench_config.json"
foreach ($cfgCand in @((Join-Path $ScriptDir "furybench_config.json"), (Join-Path $KitRoot "furybench_config.json"), $AppDataCfg)) {
    if (Test-Path -LiteralPath $cfgCand) {
        try {
            $cfgObj = Get-Content -LiteralPath $cfgCand -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($cfgObj) {
                if ([string]::IsNullOrWhiteSpace($PastaCentral) -and $cfgObj.PastaCentral) { $PastaCentral = [string]$cfgObj.PastaCentral }
                if ([string]::IsNullOrWhiteSpace($UrlPesados)   -and $cfgObj.UrlPesados)   { $UrlPesados   = [string]$cfgObj.UrlPesados }
            }
            break
        } catch { }
    }
}

function Write-PrepSec([string]$m)  { Write-Host "`n[$m]" -ForegroundColor Cyan }
function Write-PrepOk([string]$m)   { Write-Host "  [OK] $m" -ForegroundColor Green }
function Write-PrepInfo([string]$m) { Write-Host "  $m" -ForegroundColor Gray }
function Write-PrepWarn([string]$m) { Write-Host "  [AVISO] $m" -ForegroundColor Yellow }

function Test-PawnIoDriver {
    if (Test-Path "$env:ProgramFiles\PawnIO\PawnIO.sys") { return $true }
    if (Test-Path "$env:SystemRoot\System32\drivers\PawnIO.sys") { return $true }
    if (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\PawnIO") { return $true }
    try { if (Get-Service -Name "PawnIO*" -ErrorAction SilentlyContinue) { return $true } } catch { }
    return $false
}

function Get-FuryKitInventory {
    $furOk = Test-Path (Join-Path $FurDest "furmark.exe")
    $lhmOk = Test-Path (Join-Path $LhmDest "LibreHardwareMonitorLib.dll")
    $pawnOk = Test-PawnIoDriver

    $csvPath   = Join-Path $ArqDir "01_planilhas_e_dados\dados_vendas_2M_linhas.csv"
    $xlsxPath  = Join-Path $ArqDir "01_planilhas_e_dados\planilha_financeira_pesada.xlsx"
    $tifPath   = Join-Path $ArqDir "02_design_imagem_e_video\imagem_ultra_alta_res_12000x8000.tif"
    $svgPath   = Join-Path $ArqDir "02_design_imagem_e_video\arte_vetorial_complexa_100k_objetos.svg"
    $pdfPath   = Join-Path $ArqDir "02_design_imagem_e_video\catalogo_pesado_50_paginas_alta_res.pdf"
    $mp4Path   = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_60fps_alto_bitrate.mp4"
    $bin4kPath = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_streaming_pesado_270MB.bin"
    $stlPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\modelo_3d_alta_densidade_1_5M_triangulos.stl"
    $objPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\cena_arquitetura_complexa.obj"
    $dxfPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\planta_industrial_pesada_200k_entidades.dxf"
    $jsonlPath = Join-Path $ArqDir "04_dev_banco_e_compactacao\dataset_logs_json_250MB.jsonl"
    $zipPath   = Join-Path $ArqDir "04_dev_banco_e_compactacao\projeto_dev_15000_arquivos.zip"
    $sqlPath   = Join-Path $ArqDir "04_dev_banco_e_compactacao\banco_erp_empresa.sqlite"

    $coreReady = (Test-Path $csvPath) -and (Test-Path $jsonlPath) -and (Test-Path $zipPath) -and (Test-Path $tifPath) -and ((Test-Path $mp4Path) -or (Test-Path $bin4kPath))
    $all12Count = 0
    foreach ($p in @($csvPath, $xlsxPath, $tifPath, $svgPath, $pdfPath, $stlPath, $objPath, $dxfPath, $jsonlPath, $zipPath, $sqlPath)) {
        if ((Test-Path $p) -and ((Get-Item $p).Length -gt 1024)) { $all12Count++ }
    }
    if (((Test-Path $mp4Path) -and ((Get-Item $mp4Path).Length -gt 1024)) -or ((Test-Path $bin4kPath) -and ((Get-Item $bin4kPath).Length -gt 1024))) {
        $all12Count++
    }

    $totalBytes = 0L
    if (Test-Path $ArqDir) {
        try {
            $m = Get-ChildItem -LiteralPath $ArqDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum
            if ($m -and $m.Sum) { $totalBytes = [int64]$m.Sum }
        } catch { }
    }

    return [PSCustomObject]@{
        FurMarkOk   = $furOk
        LhmOk       = $lhmOk
        ToolsOk     = ($furOk -and $lhmOk)
        PawnIoOk    = $pawnOk
        CoreHeavyOk = $coreReady
        HeavyCount  = $all12Count
        HeavyGB     = [Math]::Round($totalBytes / 1GB, 2)
    }
}

function Install-PortableTool {
    param(
        [string]$Name,
        [string]$Url,
        [string]$Sha256,
        [string]$DestDir,
        [string]$ExeCheck,
        [string]$LicenseUrl = ""
    )
    if (-not $ForcarRegerar -and (Test-Path (Join-Path $DestDir $ExeCheck))) {
        Write-PrepOk "$Name ja instalado."
        return
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $zipTmp = Join-Path $env:TEMP ("fb_tool_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
    $extTmp = Join-Path $env:TEMP ("fb_ext_"  + [Guid]::NewGuid().ToString("N").Substring(0, 8))
    try {
        Write-PrepInfo "Baixando $Name..."
        Invoke-WebRequest -Uri $Url -OutFile $zipTmp -UseBasicParsing -TimeoutSec 240
        $hash = (Get-FileHash -LiteralPath $zipTmp -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne $Sha256.ToLowerInvariant()) {
            throw "SHA-256 divergente para ${Name}: esperado $Sha256, obtido $hash"
        }
        Write-PrepOk "$Name SHA-256 verificado."
        if (Test-Path $DestDir) { Remove-Item -LiteralPath $DestDir -Recurse -Force }
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
        Expand-Archive -LiteralPath $zipTmp -DestinationPath $extTmp -Force
        $top = @(Get-ChildItem -LiteralPath $extTmp)
        if ($top.Count -eq 1 -and $top[0].PSIsContainer) {
            Copy-Item -Path (Join-Path $top[0].FullName "*") -Destination $DestDir -Recurse -Force
        } else {
            Copy-Item -Path (Join-Path $extTmp "*") -Destination $DestDir -Recurse -Force
        }
        if ($LicenseUrl) {
            try { Invoke-WebRequest -Uri $LicenseUrl -OutFile (Join-Path $DestDir "LICENSE") -UseBasicParsing -TimeoutSec 30 } catch { }
        }
        Write-PrepOk "$Name instalado em $DestDir."
    } finally {
        Remove-Item -LiteralPath $extTmp -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $zipTmp -Force -ErrorAction SilentlyContinue
    }
}

function Install-AllPortableTools {
    Write-PrepSec "1/2 - Verificando Ferramentas Portateis (FurMark 2 + LibreHardwareMonitor)"
    Install-PortableTool `
        -Name "Geeks3D FurMark 2.10.2" `
        -Url "https://gpumagick.com/downloads/files/2025/fm2/2_10_dbc69dd0a08da5ff09169a4fc759ddaa/FurMark_2.10.2_win64.zip" `
        -Sha256 "27ab2e723e2e65df720bcafea681d2104744eda4a1e0a0374d7e61eaa820e63b" `
        -DestDir $FurDest `
        -ExeCheck "furmark.exe"

    Install-PortableTool `
        -Name "LibreHardwareMonitor v0.9.6" `
        -Url "https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/download/v0.9.6/LibreHardwareMonitor.zip" `
        -Sha256 "086d9f1b5a99e643edc2cfaaac16051685b551e4c5ac0b32a57c58c0e529c001" `
        -DestDir $LhmDest `
        -ExeCheck "LibreHardwareMonitorLib.dll" `
        -LicenseUrl "https://raw.githubusercontent.com/LibreHardwareMonitor/LibreHardwareMonitor/v0.9.6/LICENSE"
}

function Install-PawnIoDriverNow {
    if (Test-PawnIoDriver) {
        Write-PrepOk "Driver PawnIO ja esta instalado nesta maquina."
        return
    }
    $pawnTmp = Join-Path $env:TEMP "PawnIO_setup_furybench.exe"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Write-PrepInfo "Baixando instalador oficial PawnIO (~3.3 MB) de github.com/namazso/PawnIO.Setup..."
        Invoke-WebRequest -Uri "https://github.com/namazso/PawnIO.Setup/releases/latest/download/PawnIO_setup.exe" -OutFile $pawnTmp -UseBasicParsing -TimeoutSec 90
        if (Test-Path $pawnTmp) {
            Write-PrepInfo "Abrindo instalador (confirme a elevacao Administrador se solicitado)..."
            Start-Process -FilePath $pawnTmp -Verb RunAs -Wait
        }
        if (Test-PawnIoDriver) { Write-PrepOk "Driver PawnIO instalado!" }
        else { Write-PrepWarn "PawnIO ainda nao detectado (verifique se a instalacao foi concluida)." }
    } finally {
        Remove-Item -LiteralPath $pawnTmp -Force -ErrorAction SilentlyContinue
    }
}

$NativePrepCsharp = @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Text;

namespace KitPrep
{
    public static class NativeGen
    {
        private static void EnsureParent(string path)
        {
            string dir = Path.GetDirectoryName(path);
            if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                Directory.CreateDirectory(dir);
        }

        public static void GenerateCsv2M(string path)
        {
            EnsureParent(path);
            string[] filiais = new[] { "Matriz-SP", "Filial-RJ", "Filial-MG", "Filial-PR", "Filial-RS", "Filial-BA", "Filial-PE", "Filial-DF" };
            string[] ufs     = new[] { "SP", "RJ", "MG", "PR", "RS", "BA", "PE", "DF" };
            string[] cats    = new[] { "Hardware", "Software", "Servicos", "Redes", "Automacao", "Suprimentos", "Cloud" };
            string[] pags    = new[] { "Boleto", "PIX", "Cartao_Corp", "TED", "Faturado_30d" };
            string[] sts     = new[] { "Faturado", "Entregue", "Em_Separacao", "Cancelado" };

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 4 * 1024 * 1024))
            using (StreamWriter sw = new StreamWriter(fs, new UTF8Encoding(false), 1024 * 1024))
            {
                sw.WriteLine("id_pedido,data_pedido,filial,uf,vendedor,categoria,sku,quantidade,valor_unitario,desconto_pct,valor_total,forma_pagamento,status");
                StringBuilder sb = new StringBuilder(1024 * 1024);
                CultureInfo inv = CultureInfo.InvariantCulture;
                for (int i = 1; i <= 2000000; i++)
                {
                    int fi = i & 7;
                    int qtd = (i % 28) + 1;
                    double vu = 25.0 + ((i * 37) % 3150) + ((i % 99) / 100.0);
                    double desc = (i % 21) * 0.01;
                    double vtot = Math.Round(qtd * vu * (1.0 - desc), 2);
                    int ano = 2023 + (i % 3);
                    int mes = (i % 12) + 1;
                    int dia = (i % 28) + 1;

                    sb.Append(i).Append(',')
                      .Append(ano).Append('-').Append(mes.ToString("00", inv)).Append('-').Append(dia.ToString("00", inv)).Append(',')
                      .Append(filiais[fi]).Append(',')
                      .Append(ufs[fi]).Append(',')
                      .Append("Vendedor_").Append(((i % 150) + 1).ToString("000", inv)).Append(',')
                      .Append(cats[i % cats.Length]).Append(',')
                      .Append("SKU-").Append(((i % 2000) + 1).ToString("00000", inv)).Append(',')
                      .Append(qtd).Append(',')
                      .Append(vu.ToString("0.00", inv)).Append(',')
                      .Append(desc.ToString("0.000", inv)).Append(',')
                      .Append(vtot.ToString("0.00", inv)).Append(',')
                      .Append(pags[i % pags.Length]).Append(',')
                      .Append(sts[(i % 10 == 0) ? 2 : (i % 20 == 0 ? 3 : (i & 1))]).Append('\n');

                    if (sb.Length >= 950000)
                    {
                        sw.Write(sb.ToString());
                        sb.Clear();
                    }
                }
                if (sb.Length > 0) sw.Write(sb.ToString());
            }
        }

        public static void GenerateJsonl250M(string path)
        {
            EnsureParent(path);
            string[] services  = new[] { "auth-api", "billing-worker", "orders-service", "catalog-cache", "gateway-edge", "report-engine" };
            string[] levels    = new[] { "INFO", "INFO", "INFO", "WARN", "ERROR", "DEBUG" };
            string[] endpoints = new[] { "/api/v2/orders", "/api/v2/invoices", "/api/v2/customers", "/api/v2/reports/export", "/healthz" };
            int[]    statuses  = new[] { 200, 200, 201, 204, 400, 404, 429, 500 };
            string[] msgs = new[]
            {
                "Requisicao processada dentro do SLA operacional esperado para o tenant corporativo.",
                "Cache hit parcial no cluster de leitura; fallback executado no replica set primario.",
                "Timeout parcial ao consultar servico externo de validacao fiscal; nova tentativa concluida.",
                "Exportacao em lote concluida com compressao gzip e envio para fila de auditoria."
            };

            long target = 255L * 1024L * 1024L;
            long written = 0;
            int seq = 0;
            CultureInfo inv = CultureInfo.InvariantCulture;

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 4 * 1024 * 1024))
            using (StreamWriter sw = new StreamWriter(fs, new UTF8Encoding(false), 1024 * 1024))
            {
                StringBuilder sb = new StringBuilder(1024 * 1024);
                while (written < target)
                {
                    seq++;
                    int st = statuses[(seq * 7) % statuses.Length];
                    int lat = 4 + ((seq * 53) % 1840);
                    int byt = 256 + ((seq * 197) % 65000);
                    sb.Append("{\"seq\":").Append(seq)
                      .Append(",\"timestamp\":\"2026-12-").Append(((seq % 28) + 1).ToString("00", inv))
                      .Append("T").Append((seq % 24).ToString("00", inv)).Append(':').Append((seq % 60).ToString("00", inv))
                      .Append(':').Append(((seq * 7) % 60).ToString("00", inv)).Append(".000Z\"")
                      .Append(",\"request_id\":\"req-").Append(seq.ToString("x9", inv)).Append('"')
                      .Append(",\"service\":\"").Append(services[seq % services.Length]).Append('"')
                      .Append(",\"level\":\"").Append(levels[seq % levels.Length]).Append('"')
                      .Append(",\"user_id\":").Append(1000 + (seq % 98000))
                      .Append(",\"ip\":\"10.").Append((seq % 250) + 1).Append('.').Append(((seq * 3) % 250) + 1).Append('.').Append(((seq * 7) % 250) + 1).Append('"')
                      .Append(",\"endpoint\":\"").Append(endpoints[seq % endpoints.Length]).Append('"')
                      .Append(",\"status_code\":").Append(st)
                      .Append(",\"latency_ms\":").Append(lat)
                      .Append(",\"payload_bytes\":").Append(byt)
                      .Append(",\"message\":\"").Append(msgs[seq % msgs.Length]).Append("\"}\n");

                    if (sb.Length >= 1024 * 1024)
                    {
                        string blk = sb.ToString();
                        sw.Write(blk);
                        written += Encoding.UTF8.GetByteCount(blk);
                        sb.Clear();
                    }
                }
                if (sb.Length > 0)
                {
                    sw.Write(sb.ToString());
                }
            }
        }

        public static void GenerateZip15k(string path)
        {
            EnsureParent(path);
            if (File.Exists(path)) File.Delete(path);

            StringBuilder jsSb = new StringBuilder();
            string chunk = "// Modulo de processamento de teste - FURYBENCH\n" +
                           "export function processarLote(dados) {\n" +
                           "  let acumulado = 0;\n" +
                           "  for (let i = 0; i < dados.length; i++) { acumulado += dados[i] * 1.18; }\n" +
                           "  return { total: acumulado, status: 'OK' };\n}\n";
            for (int r = 0; r < 18; r++) jsSb.Append(chunk);
            byte[] jsBytes = Encoding.UTF8.GetBytes(jsSb.ToString());
            byte[] jsonBytes = Encoding.UTF8.GetBytes("{\n  \"service\": \"erp-worker\",\n  \"version\": \"3.1.0\",\n  \"limits\": {\"maxBatch\": 5000, \"timeoutMs\": 30000}\n}\n");
            byte[] mdBytes = Encoding.UTF8.GetBytes("# Registro de Teste I/O\nConteudo tecnico simulado para extracao em lote.\n");

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 2 * 1024 * 1024))
            using (ZipArchive za = new ZipArchive(fs, ZipArchiveMode.Create))
            {
                for (int i = 0; i < 15000; i++)
                {
                    int grp = i & 3;
                    int bkt = i / 300;
                    string entryName;
                    byte[] data;
                    if (grp == 0)      { entryName = "src/modulos/m_" + bkt.ToString("00") + "/servico_" + i.ToString("00000") + ".ts"; data = jsBytes; }
                    else if (grp == 1) { entryName = "node_modules_sim/pkg_" + (i % 250).ToString("000") + "/lib/arquivo_" + i.ToString("00000") + ".js"; data = jsBytes; }
                    else if (grp == 2) { entryName = "configs/ambiente_" + bkt.ToString("00") + "/config_" + i.ToString("00000") + ".json"; data = jsonBytes; }
                    else               { entryName = "docs_e_logs/lote_" + bkt.ToString("00") + "/nota_" + i.ToString("00000") + ".md"; data = mdBytes; }

                    ZipArchiveEntry ent = za.CreateEntry(entryName, CompressionLevel.Fastest);
                    using (Stream es = ent.Open()) es.Write(data, 0, data.Length);
                }

                // 3 blobs pseudo-aleatorios incompressiveis (28 MB cada -> ~84 MB no ZIP)
                byte[] blob = new byte[28 * 1024 * 1024];
                ulong x = 88172645463325252UL;
                for (int b = 1; b <= 3; b++)
                {
                    x += (ulong)(b * 97);
                    for (int k = 0; k < blob.Length; k += 8)
                    {
                        x ^= x << 13;
                        x ^= x >> 7;
                        x ^= x << 17;
                        blob[k]     = (byte)(x);
                        blob[k + 1] = (byte)(x >> 8);
                        blob[k + 2] = (byte)(x >> 16);
                        blob[k + 3] = (byte)(x >> 24);
                        blob[k + 4] = (byte)(x >> 32);
                        blob[k + 5] = (byte)(x >> 40);
                        blob[k + 6] = (byte)(x >> 48);
                        blob[k + 7] = (byte)(x >> 56);
                    }
                    ZipArchiveEntry bent = za.CreateEntry("assets/pacote_0" + b + ".bin", CompressionLevel.NoCompression);
                    using (Stream es = bent.Open()) es.Write(blob, 0, blob.Length);
                }
            }
        }

        private static void WriteIfdEntry(BinaryWriter bw, ushort tag, ushort type, uint count, uint valueOrOffset)
        {
            bw.Write(tag);
            bw.Write(type);
            bw.Write(count);
            bw.Write(valueOrOffset);
        }

        public static void GenerateTiff96MP(string path)
        {
            EnsureParent(path);
            const uint w = 12000;
            const uint h = 8000;
            const uint pixelBytes = w * h * 3u;
            const uint bitsOffset = 8u + 2u + (10u * 12u) + 4u; // 134
            const uint dataOffset = 144u;

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 8 * 1024 * 1024))
            using (BinaryWriter bw = new BinaryWriter(fs))
            {
                // Header TIFF Little Endian
                bw.Write((byte)'I'); bw.Write((byte)'I');
                bw.Write((ushort)42);
                bw.Write((uint)8);

                // IFD (10 entries ordenadas)
                bw.Write((ushort)10);
                WriteIfdEntry(bw, 256, 4, 1, w);           // ImageWidth
                WriteIfdEntry(bw, 257, 4, 1, h);           // ImageLength
                WriteIfdEntry(bw, 258, 3, 3, bitsOffset);  // BitsPerSample
                WriteIfdEntry(bw, 259, 3, 1, 1);           // Compression = None
                WriteIfdEntry(bw, 262, 3, 1, 2);           // Photometric = RGB
                WriteIfdEntry(bw, 273, 4, 1, dataOffset);  // StripOffsets
                WriteIfdEntry(bw, 277, 3, 1, 3);           // SamplesPerPixel
                WriteIfdEntry(bw, 278, 4, 1, h);           // RowsPerStrip
                WriteIfdEntry(bw, 279, 4, 1, pixelBytes);  // StripByteCounts
                WriteIfdEntry(bw, 284, 3, 1, 1);           // PlanarConfiguration = Chunky
                bw.Write((uint)0); // next IFD

                // BitsPerSample array (offset 134..139) + 4 padding bytes -> 144
                bw.Write((ushort)8); bw.Write((ushort)8); bw.Write((ushort)8);
                bw.Write((uint)0);

                // Grava 8.000 linhas RGB com gradiente e grade tecnica a cada 250px
                byte[] rowBuf = new byte[w * 3];
                byte[] gridBuf = new byte[w * 3];
                for (int px = 0; px < (int)gridBuf.Length; px++) gridBuf[px] = 240;

                for (uint y = 0; y < h; y++)
                {
                    if ((y % 250) == 0 || y < 6 || y >= h - 6)
                    {
                        fs.Write(gridBuf, 0, gridBuf.Length);
                    }
                    else
                    {
                        byte g = (byte)((y * 220) / h);
                        for (uint x = 0; x < w; x++)
                        {
                            uint o = x * 3;
                            if ((x % 250) == 0)
                            {
                                rowBuf[o] = 240; rowBuf[o + 1] = 240; rowBuf[o + 2] = 240;
                            }
                            else
                            {
                                byte r = (byte)((x * 230) / w);
                                byte b = (byte)(210 - ((x * 160) / w));
                                rowBuf[o] = r; rowBuf[o + 1] = g; rowBuf[o + 2] = b;
                            }
                        }
                        fs.Write(rowBuf, 0, rowBuf.Length);
                    }
                }
            }
        }

        public static void GenerateStreamingBin(string path, int sizeMB)
        {
            EnsureParent(path);
            byte[] buf = new byte[4 * 1024 * 1024];
            ulong x = 0x9E3779B97F4A7C15UL;
            for (int k = 0; k < buf.Length; k += 8)
            {
                x ^= x >> 12; x ^= x << 25; x ^= x >> 27;
                ulong v = x * 0x2545F4914F6CDD1DUL;
                buf[k] = (byte)v; buf[k + 1] = (byte)(v >> 8); buf[k + 2] = (byte)(v >> 16); buf[k + 3] = (byte)(v >> 24);
                buf[k + 4] = (byte)(v >> 32); buf[k + 5] = (byte)(v >> 40); buf[k + 6] = (byte)(v >> 48); buf[k + 7] = (byte)(v >> 56);
            }
            long totalBytes = (long)sizeMB * 1024L * 1024L;
            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, buf.Length))
            {
                long rem = totalBytes;
                while (rem > 0)
                {
                    int w = (int)Math.Min(buf.Length, rem);
                    buf[0] ^= (byte)(rem & 0xFF);
                    fs.Write(buf, 0, w);
                    rem -= w;
                }
            }
        }

        public static void GenerateSvg100k(string path)
        {
            EnsureParent(path);
            string[] pal = new[] { "#0F172A", "#1E40AF", "#0284C7", "#0D9488", "#D97706", "#DC2626", "#7C3AED", "#475569" };
            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 1024 * 1024))
            using (StreamWriter sw = new StreamWriter(fs, new UTF8Encoding(false), 512 * 1024))
            {
                sw.WriteLine("<?xml version=\"1.0\" encoding=\"UTF-8\"?>");
                sw.WriteLine("<svg xmlns=\"http://www.w3.org/2000/svg\" version=\"1.1\" viewBox=\"0 0 4000 4000\" width=\"4000\" height=\"4000\">");
                sw.WriteLine("  <rect x=\"0\" y=\"0\" width=\"4000\" height=\"4000\" fill=\"#F1F5F9\"/>");
                sw.WriteLine("  <g id=\"vetores_100k\" opacity=\"0.82\">");
                StringBuilder sb = new StringBuilder(512 * 1024);
                for (int i = 0; i < 100000; i++)
                {
                    int x = (i * 73) % 3940 + 15;
                    int y = (i * 137) % 3940 + 15;
                    int w = (i % 45) + 8;
                    int h = ((i * 7) % 45) + 8;
                    string col = pal[i & 7];
                    if ((i % 3) == 0)
                        sb.Append("    <circle cx=\"").Append(x).Append("\" cy=\"").Append(y).Append("\" r=\"").Append((i % 12) + 2).Append("\" fill=\"").Append(col).Append("\"/>\n");
                    else
                        sb.Append("    <rect x=\"").Append(x).Append("\" y=\"").Append(y).Append("\" width=\"").Append(w).Append("\" height=\"").Append(h).Append("\" fill=\"").Append(col).Append("\"/>\n");
                    if (sb.Length >= 500000) { sw.Write(sb.ToString()); sb.Clear(); }
                }
                if (sb.Length > 0) sw.Write(sb.ToString());
                sw.WriteLine("  </g>\n</svg>");
            }
        }

        public static void GenerateStl15M(string path)
        {
            EnsureParent(path);
            const int n = 868; // 1.503.378 triangulos
            int numTris = (n - 1) * (n - 1) * 2;
            byte[] header = new byte[80];
            Encoding.ASCII.GetBytes("FURYBENCH 3D Mesh 1.5M Triangles").CopyTo(header, 0);

            float[] gx = new float[n];
            float[] gz = new float[n * n];
            for (int i = 0; i < n; i++) gx[i] = -100.0f + (200.0f * i / (n - 1));
            for (int r = 0; r < n; r++)
            {
                float y = gx[r];
                int rowOff = r * n;
                for (int c = 0; c < n; c++)
                {
                    float x = gx[c];
                    float d = (float)Math.Sqrt(x * x + y * y);
                    gz[rowOff + c] = (float)(18.0 * Math.Cos(d * 0.08) * Math.Exp(-d * 0.012) + 6.0 * Math.Sin(x * 0.14) * Math.Cos(y * 0.14));
                }
            }

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 4 * 1024 * 1024))
            using (BinaryWriter bw = new BinaryWriter(fs))
            {
                bw.Write(header);
                bw.Write((uint)numTris);
                byte[] triBuf = new byte[50 * 4096];
                int pos = 0;
                for (int r = 0; r < n - 1; r++)
                {
                    float y0 = gx[r], y1 = gx[r + 1];
                    int r0 = r * n, r1 = (r + 1) * n;
                    for (int c = 0; c < n - 1; c++)
                    {
                        float x0 = gx[c], x1 = gx[c + 1];
                        float z00 = gz[r0 + c], z01 = gz[r0 + c + 1], z10 = gz[r1 + c], z11 = gz[r1 + c + 1];
                        WriteTri(triBuf, ref pos, x0, y0, z00, x0, y1, z10, x1, y0, z01);
                        if (pos == triBuf.Length) { fs.Write(triBuf, 0, pos); pos = 0; }
                        WriteTri(triBuf, ref pos, x0, y1, z10, x1, y1, z11, x1, y0, z01);
                        if (pos == triBuf.Length) { fs.Write(triBuf, 0, pos); pos = 0; }
                    }
                }
                if (pos > 0) fs.Write(triBuf, 0, pos);
            }
        }

        private static void WriteFloat(byte[] b, int o, float v)
        {
            byte[] f = BitConverter.GetBytes(v);
            b[o] = f[0]; b[o + 1] = f[1]; b[o + 2] = f[2]; b[o + 3] = f[3];
        }

        private static void WriteTri(byte[] b, ref int pos, float x1, float y1, float z1, float x2, float y2, float z2, float x3, float y3, float z3)
        {
            WriteFloat(b, pos, 0f); WriteFloat(b, pos + 4, 0f); WriteFloat(b, pos + 8, 1f);
            WriteFloat(b, pos + 12, x1); WriteFloat(b, pos + 16, y1); WriteFloat(b, pos + 20, z1);
            WriteFloat(b, pos + 24, x2); WriteFloat(b, pos + 28, y2); WriteFloat(b, pos + 32, z2);
            WriteFloat(b, pos + 36, x3); WriteFloat(b, pos + 40, y3); WriteFloat(b, pos + 44, z3);
            b[pos + 48] = 0; b[pos + 49] = 0;
            pos += 50;
        }

        public static void GenerateObj(string path)
        {
            EnsureParent(path);
            CultureInfo inv = CultureInfo.InvariantCulture;
            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 2 * 1024 * 1024))
            using (StreamWriter sw = new StreamWriter(fs, Encoding.ASCII, 1024 * 1024))
            {
                sw.WriteLine("# Cena Arquitetura Complexa - FURYBENCH");
                int vOff = 1;
                for (int objIdx = 1; objIdx <= 24; objIdx++)
                {
                    sw.WriteLine("o Bloco_" + objIdx.ToString("00"));
                    int rows = 96, cols = 96;
                    float baseZ = (objIdx % 5) * 8.0f;
                    StringBuilder sb = new StringBuilder(512 * 1024);
                    for (int r = 0; r < rows; r++)
                    {
                        for (int c = 0; c < cols; c++)
                        {
                            float vx = ((objIdx % 6) * 45.0f) + c * 0.4f;
                            float vy = ((objIdx / 6) * 45.0f) + r * 0.4f;
                            float vz = baseZ + (float)(2.5 * Math.Sin(c * 0.2) * Math.Cos(r * 0.2));
                            sb.Append("v ").Append(vx.ToString("0.00", inv)).Append(' ').Append(vy.ToString("0.00", inv)).Append(' ').Append(vz.ToString("0.00", inv)).Append('\n');
                        }
                    }
                    for (int r = 0; r < rows - 1; r++)
                    {
                        for (int c = 0; c < cols - 1; c++)
                        {
                            int i00 = vOff + r * cols + c;
                            int i10 = i00 + cols;
                            sb.Append("f ").Append(i00).Append(' ').Append(i10).Append(' ').Append(i00 + 1).Append('\n');
                            sb.Append("f ").Append(i10).Append(' ').Append(i10 + 1).Append(' ').Append(i00 + 1).Append('\n');
                        }
                    }
                    vOff += rows * cols;
                    sw.Write(sb.ToString());
                }
            }
        }

        public static void GenerateDxf(string path)
        {
            EnsureParent(path);
            CultureInfo inv = CultureInfo.InvariantCulture;
            string[] layers = new[] { "PAREDES", "ESTRUTURA", "ELETRICA", "HIDRAULICA", "HVAC", "EQUIPAMENTOS" };
            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 2 * 1024 * 1024))
            using (StreamWriter sw = new StreamWriter(fs, Encoding.ASCII, 1024 * 1024))
            {
                sw.Write("0\nSECTION\n2\nHEADER\n9\n$ACADVER\n1\nAC1009\n0\nENDSEC\n");
                sw.Write("0\nSECTION\n2\nTABLES\n0\nTABLE\n2\nLAYER\n70\n6\n");
                for (int i = 0; i < layers.Length; i++)
                    sw.Write("0\nLAYER\n2\n" + layers[i] + "\n70\n0\n62\n" + (i + 1) + "\n6\nCONTINUOUS\n");
                sw.Write("0\nENDTAB\n0\nENDSEC\n0\nSECTION\n2\nENTITIES\n");

                StringBuilder sb = new StringBuilder(1024 * 1024);
                for (int gx = 0; gx < 22; gx++)
                {
                    for (int gy = 0; gy < 22; gy++)
                    {
                        double ox = gx * 100.0, oy = gy * 100.0;
                        for (int k = 0; k < 420; k++)
                        {
                            double x1 = ox + (k % 20) * 4.5, y1 = oy + (k / 20) * 4.5;
                            string lyr = layers[k % layers.Length];
                            sb.Append("0\nLINE\n8\n").Append(lyr).Append("\n10\n").Append(x1.ToString("0.0", inv))
                              .Append("\n20\n").Append(y1.ToString("0.0", inv)).Append("\n30\n0.0\n11\n")
                              .Append((x1 + 3.8).ToString("0.0", inv)).Append("\n21\n").Append((y1 + 2.4).ToString("0.0", inv)).Append("\n31\n0.0\n");
                        }
                        if (sb.Length >= 900000) { sw.Write(sb.ToString()); sb.Clear(); }
                    }
                }
                if (sb.Length > 0) sw.Write(sb.ToString());
                sw.Write("0\nENDSEC\n0\nEOF\n");
            }
        }

        public static void GenerateXlsxHeavy(string path)
        {
            EnsureParent(path);
            if (File.Exists(path)) File.Delete(path);

            string[] filiais = new[] { "Matriz-SP", "Filial-RJ", "Filial-MG", "Filial-PR", "Filial-RS", "Filial-BA", "Filial-PE", "Filial-DF" };
            string[] deptos  = new[] { "Comercial", "Operacoes", "Engenharia", "TI", "Logistica", "Financeiro" };
            string[] cats    = new[] { "Hardware", "Licencas", "Servicos", "Insumos", "Infraestrutura" };
            CultureInfo inv = CultureInfo.InvariantCulture;

            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 2 * 1024 * 1024))
            using (ZipArchive za = new ZipArchive(fs, ZipArchiveMode.Create))
            {
                WriteZipText(za, "[Content_Types].xml",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                    "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
                    "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>" +
                    "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
                    "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>" +
                    "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
                    "</Types>");

                WriteZipText(za, "_rels/.rels",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
                    "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>" +
                    "</Relationships>");

                WriteZipText(za, "xl/workbook.xml",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                    "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\">" +
                    "<sheets><sheet name=\"Base_Lancamentos\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>");

                WriteZipText(za, "xl/_rels/workbook.xml.rels",
                    "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>" +
                    "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
                    "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
                    "</Relationships>");

                ZipArchiveEntry sheet = za.CreateEntry("xl/worksheets/sheet1.xml", CompressionLevel.Fastest);
                using (Stream es = sheet.Open())
                using (StreamWriter sw = new StreamWriter(es, new UTF8Encoding(false), 1024 * 1024))
                {
                    sw.Write("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>");
                    sw.Write("<row r=\"1\"><c r=\"A1\" t=\"inlineStr\"><is><t>ID</t></is></c><c r=\"B1\" t=\"inlineStr\"><is><t>Filial</t></is></c><c r=\"C1\" t=\"inlineStr\"><is><t>Depto</t></is></c><c r=\"D1\" t=\"inlineStr\"><is><t>Categoria</t></is></c><c r=\"E1\" t=\"inlineStr\"><is><t>Qtd</t></is></c><c r=\"F1\" t=\"inlineStr\"><is><t>Preco</t></is></c><c r=\"G1\" t=\"inlineStr\"><is><t>Desconto</t></is></c><c r=\"H1\" t=\"inlineStr\"><is><t>Bruto</t></is></c><c r=\"I1\" t=\"inlineStr\"><is><t>Liquido</t></is></c><c r=\"J1\" t=\"inlineStr\"><is><t>Imposto</t></is></c><c r=\"K1\" t=\"inlineStr\"><is><t>Faixa</t></is></c></row>");
                    StringBuilder sb = new StringBuilder(1024 * 1024);
                    for (int i = 1; i <= 250000; i++)
                    {
                        int r = i + 1;
                        int qtd = (i % 44) + 1;
                        double preco = 35.0 + ((i * 29) % 2350) + ((i % 97) / 100.0);
                        double desc = (i % 25) * 0.01;
                        sb.Append("<row r=\"").Append(r).Append("\">")
                          .Append("<c r=\"A").Append(r).Append("\"><v>").Append(i).Append("</v></c>")
                          .Append("<c r=\"B").Append(r).Append("\" t=\"inlineStr\"><is><t>").Append(filiais[i & 7]).Append("</t></is></c>")
                          .Append("<c r=\"C").Append(r).Append("\" t=\"inlineStr\"><is><t>").Append(deptos[i % 6]).Append("</t></is></c>")
                          .Append("<c r=\"D").Append(r).Append("\" t=\"inlineStr\"><is><t>").Append(cats[i % 5]).Append("</t></is></c>")
                          .Append("<c r=\"E").Append(r).Append("\"><v>").Append(qtd).Append("</v></c>")
                          .Append("<c r=\"F").Append(r).Append("\"><v>").Append(preco.ToString("0.00", inv)).Append("</v></c>")
                          .Append("<c r=\"G").Append(r).Append("\"><v>").Append(desc.ToString("0.00", inv)).Append("</v></c>")
                          .Append("<c r=\"H").Append(r).Append("\"><f>E").Append(r).Append("*F").Append(r).Append("</f></c>")
                          .Append("<c r=\"I").Append(r).Append("\"><f>H").Append(r).Append("*(1-G").Append(r).Append(")</f></c>")
                          .Append("<c r=\"J").Append(r).Append("\"><f>I").Append(r).Append("*0.18</f></c>")
                          .Append("<c r=\"K").Append(r).Append("\" t=\"str\"><f>IF(I").Append(r).Append("&gt;5000,\"Alto\",\"Normal\")</f></c>")
                          .Append("</row>");
                        if (sb.Length >= 900000) { sw.Write(sb.ToString()); sb.Clear(); }
                    }
                    if (sb.Length > 0) sw.Write(sb.ToString());
                    sw.Write("</sheetData></worksheet>");
                }
            }
        }

        private static void WriteZipText(ZipArchive za, string name, string content)
        {
            ZipArchiveEntry e = za.CreateEntry(name, CompressionLevel.Fastest);
            byte[] b = Encoding.UTF8.GetBytes(content);
            using (Stream s = e.Open()) s.Write(b, 0, b.Length);
        }

        public static void GeneratePdf50(string path)
        {
            EnsureParent(path);
            const int pw = 2400;
            const int ph = 1700;
            const int pages = 50;

            ImageCodecInfo jpegCodec = null;
            foreach (ImageCodecInfo c in ImageCodecInfo.GetImageEncoders())
            {
                if (c.MimeType == "image/jpeg") { jpegCodec = c; break; }
            }
            EncoderParameters encParams = new EncoderParameters(1);
            encParams.Param[0] = new EncoderParameter(System.Drawing.Imaging.Encoder.Quality, 90L);

            List<long> offsets = new List<long>();
            using (FileStream fs = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None, 2 * 1024 * 1024))
            using (Bitmap bmp = new Bitmap(pw, ph, PixelFormat.Format24bppRgb))
            using (Graphics g = Graphics.FromImage(bmp))
            using (Font fTitle = new Font("Arial", 42, FontStyle.Bold))
            using (Font fSub = new Font("Arial", 22, FontStyle.Regular))
            {
                byte[] hdr = Encoding.ASCII.GetBytes("%PDF-1.4\n%\xE2\xE3\xCF\xD3\n");
                fs.Write(hdr, 0, hdr.Length);

                // Obj 1: Catalog (pages=2), Obj 2: Pages -> reserve ids 1 and 2; per page 3 objs: Page (3+3i), Contents (4+3i), Image (5+3i)
                offsets.Add(0); // obj 0 free
                offsets.Add(0); // obj 1 placeholder
                offsets.Add(0); // obj 2 placeholder

                // Generate noisy pattern pixels once into LockBits to keep PDF heavy (~1MB/page)
                byte[] noise = new byte[pw * ph * 3];
                ulong rnd = 0x123456789ABCDEF1UL;
                for (int i = 0; i < noise.Length; i++)
                {
                    rnd ^= rnd << 13; rnd ^= rnd >> 7; rnd ^= rnd << 17;
                    noise[i] = (byte)(rnd & 0xFF);
                }

                List<int> pageObjIds = new List<int>();
                for (int p = 0; p < pages; p++)
                {
                    Rectangle rect = new Rectangle(0, 0, pw, ph);
                    BitmapData bd = bmp.LockBits(rect, ImageLockMode.WriteOnly, PixelFormat.Format24bppRgb);
                    System.Runtime.InteropServices.Marshal.Copy(noise, 0, bd.Scan0, Math.Min(noise.Length, Math.Abs(bd.Stride) * ph));
                    bmp.UnlockBits(bd);

                    using (SolidBrush brBg = new SolidBrush(Color.FromArgb(200, 15, 23, 42)))
                    using (SolidBrush brAcc = new SolidBrush(Color.FromArgb(220, (p * 37) % 180 + 40, (p * 59) % 160 + 60, 210)))
                    {
                        g.FillRectangle(brBg, 60, 50, pw - 120, 180);
                        g.DrawString("CATALOGO CORPORATIVO FURYBENCH - PAGINA " + (p + 1).ToString("00") + " / 50", fTitle, Brushes.White, 90, 75);
                        g.DrawString("Renderizacao de miniaturas e imagens em alta resolucao (2400x1700)", fSub, Brushes.LightSkyBlue, 92, 155);
                        for (int c = 0; c < 4; c++)
                        {
                            int x0 = 70 + c * 575;
                            g.FillRectangle(brAcc, x0, 280, 530, 380 + ((p * 29 + c * 70) % 240));
                            g.DrawRectangle(Pens.White, x0, 280, 530, 700);
                        }
                    }

                    byte[] jpgBytes;
                    using (MemoryStream ms = new MemoryStream())
                    {
                        if (jpegCodec != null) bmp.Save(ms, jpegCodec, encParams);
                        else bmp.Save(ms, ImageFormat.Jpeg);
                        jpgBytes = ms.ToArray();
                    }

                    int pageId = 3 + p * 3;
                    int contId = pageId + 1;
                    int imgId  = pageId + 2;
                    pageObjIds.Add(pageId);

                    // Ensure offsets slots
                    while (offsets.Count <= imgId) offsets.Add(0);

                    offsets[pageId] = fs.Position;
                    WritePdfObj(fs, pageId, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 842 595] /Resources << /XObject << /Im0 " + imgId + " 0 R >> >> /Contents " + contId + " 0 R >>");

                    string cmd = "q\n842 0 0 595 0 0 cm\n/Im0 Do\nQ\n";
                    byte[] cmdBytes = Encoding.ASCII.GetBytes(cmd);
                    offsets[contId] = fs.Position;
                    WritePdfStreamObj(fs, contId, "<< /Length " + cmdBytes.Length + " >>", cmdBytes);

                    offsets[imgId] = fs.Position;
                    string imgDict = "<< /Type /XObject /Subtype /Image /Width " + pw + " /Height " + ph + " /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length " + jpgBytes.Length + " >>";
                    WritePdfStreamObj(fs, imgId, imgDict, jpgBytes);
                }

                offsets[1] = fs.Position;
                WritePdfObj(fs, 1, "<< /Type /Catalog /Pages 2 0 R >>");

                StringBuilder kids = new StringBuilder();
                foreach (int pid in pageObjIds) kids.Append(pid).Append(" 0 R ");
                offsets[2] = fs.Position;
                WritePdfObj(fs, 2, "<< /Type /Pages /Kids [ " + kids.ToString() + "] /Count " + pages + " >>");

                long xrefPos = fs.Position;
                StringBuilder xr = new StringBuilder();
                xr.Append("xref\n0 ").Append(offsets.Count).Append("\n0000000000 65535 f \n");
                for (int i = 1; i < offsets.Count; i++)
                {
                    xr.Append(offsets[i].ToString("0000000000", CultureInfo.InvariantCulture)).Append(" 00000 n \n");
                }
                xr.Append("trailer\n<< /Size ").Append(offsets.Count).Append(" /Root 1 0 R >>\nstartxref\n").Append(xrefPos).Append("\n%%EOF\n");
                byte[] xrBytes = Encoding.ASCII.GetBytes(xr.ToString());
                fs.Write(xrBytes, 0, xrBytes.Length);
            }
        }

        private static void WritePdfObj(Stream fs, int id, string body)
        {
            byte[] b = Encoding.ASCII.GetBytes(id + " 0 obj\n" + body + "\nendobj\n");
            fs.Write(b, 0, b.Length);
        }

        private static void WritePdfStreamObj(Stream fs, int id, string dict, byte[] streamData)
        {
            byte[] pre = Encoding.ASCII.GetBytes(id + " 0 obj\n" + dict + "\nstream\n");
            byte[] post = Encoding.ASCII.GetBytes("\nendstream\nendobj\n");
            fs.Write(pre, 0, pre.Length);
            fs.Write(streamData, 0, streamData.Length);
            fs.Write(post, 0, post.Length);
        }
    }
}
"@

function Ensure-HeavyKitFiles {
    Write-PrepSec "2/2 - Verificando/Preparando Arquivos Pesados (~1.3 a 1.5 GB)"
    $invBefore = Get-FuryKitInventory
    if (-not $ForcarRegerar -and $invBefore.HeavyCount -ge 11 -and $invBefore.CoreHeavyOk) {
        Write-PrepOk ("Arquivos pesados ja estao prontos ({0} arquivos / {1} GB)." -f $invBefore.HeavyCount, $invBefore.HeavyGB)
        return
    }

    # Checa espaco livre no disco de destino (precisa >= 2.5 GB)
    $driveRoot = [System.IO.Path]::GetPathRoot($KitRoot).TrimEnd('\')
    try {
        $drvInfo = New-Object System.IO.DriveInfo($driveRoot)
        $freeGb = [Math]::Round($drvInfo.AvailableFreeSpace / 1GB, 2)
        if ($freeGb -lt 2.5) {
            throw "Espaco insuficiente em $driveRoot ($freeGb GB livres). Sao necessarios pelo menos 2.5 GB livres para os arquivos pesados."
        }
        Write-PrepInfo "Espaco disponivel em ${driveRoot}: $freeGb GB livres."
    } catch {
        if ($_.Exception.Message -match "Espaco insuficiente") { throw }
    }

    if (-not (Test-Path $ArqDir)) { New-Item -ItemType Directory -Path $ArqDir -Force | Out-Null }

    # Passo A: Tenta importar pacote pronto da Pasta Central ou Downloads / URL configurada
    $imported = $false
    if ($PastaCentral -and (Test-Path (Join-Path $PastaCentral "arquivos_pesados\01_planilhas_e_dados\dados_vendas_2M_linhas.csv"))) {
        Write-PrepInfo "Encontrado espelho de arquivos pesados na Pasta Central ($PastaCentral). Copiando..."
        $null = & robocopy (Join-Path $PastaCentral "arquivos_pesados") $ArqDir /E /R:2 /W:2 /NP /NFL /NDL
        $imported = $true
    } else {
        $zipCandidates = New-Object System.Collections.Generic.List[string]
        if ($PastaCentral) { $zipCandidates.Add((Join-Path $PastaCentral "arquivos_pesados_v1.zip")) }
        $zipCandidates.Add((Join-Path $KitRoot "arquivos_pesados_v1.zip"))
        $zipCandidates.Add((Join-Path $env:USERPROFILE "Downloads\arquivos_pesados_v1.zip"))
        foreach ($zc in $zipCandidates) {
            if (Test-Path -LiteralPath $zc) {
                Write-PrepInfo "Encontrado pacote ZIP local ($zc). Extraindo em arquivos_pesados..."
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [System.IO.Compression.ZipFile]::ExtractToDirectory($zc, $ArqDir)
                # Caso o ZIP tenha subpasta arquivos_pesados interna, normaliza
                $nested = Join-Path $ArqDir "arquivos_pesados"
                if (Test-Path $nested) {
                    Get-ChildItem -LiteralPath $nested | ForEach-Object {
                        Move-Item -LiteralPath $_.FullName -Destination $ArqDir -Force
                    }
                    Remove-Item -LiteralPath $nested -Recurse -Force -ErrorAction SilentlyContinue
                }
                $imported = $true
                break
            }
        }
    }

    if (-not $imported -and -not [string]::IsNullOrWhiteSpace($UrlPesados)) {
        $tmpZip = Join-Path $env:TEMP ("fb_heavy_" + [Guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            Write-PrepInfo "Baixando pacote de arquivos pesados de $UrlPesados..."
            Invoke-WebRequest -Uri $UrlPesados -OutFile $tmpZip -UseBasicParsing -TimeoutSec 600
            if (Test-Path $tmpZip) {
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [System.IO.Compression.ZipFile]::ExtractToDirectory($tmpZip, $ArqDir)
                $nested = Join-Path $ArqDir "arquivos_pesados"
                if (Test-Path $nested) {
                    Get-ChildItem -LiteralPath $nested | ForEach-Object { Move-Item -LiteralPath $_.FullName -Destination $ArqDir -Force }
                    Remove-Item -LiteralPath $nested -Recurse -Force -ErrorAction SilentlyContinue
                }
                $imported = $true
            }
        } catch {
            Write-PrepWarn "Download via UrlPesados falhou ($($_.Exception.Message)). Usando gerador nativo do Windows..."
        } finally {
            Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue
        }
    }

    # Passo B: Gera arquivos faltantes 100% nativamente via C# (.NET do Windows - zero dependencias)
    $csvPath   = Join-Path $ArqDir "01_planilhas_e_dados\dados_vendas_2M_linhas.csv"
    $xlsxPath  = Join-Path $ArqDir "01_planilhas_e_dados\planilha_financeira_pesada.xlsx"
    $tifPath   = Join-Path $ArqDir "02_design_imagem_e_video\imagem_ultra_alta_res_12000x8000.tif"
    $svgPath   = Join-Path $ArqDir "02_design_imagem_e_video\arte_vetorial_complexa_100k_objetos.svg"
    $pdfPath   = Join-Path $ArqDir "02_design_imagem_e_video\catalogo_pesado_50_paginas_alta_res.pdf"
    $mp4Path   = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_60fps_alto_bitrate.mp4"
    $bin4kPath = Join-Path $ArqDir "02_design_imagem_e_video\video_4k_streaming_pesado_270MB.bin"
    $stlPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\modelo_3d_alta_densidade_1_5M_triangulos.stl"
    $objPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\cena_arquitetura_complexa.obj"
    $dxfPath   = Join-Path $ArqDir "03_3d_arquitetura_e_cad\planta_industrial_pesada_200k_entidades.dxf"
    $jsonlPath = Join-Path $ArqDir "04_dev_banco_e_compactacao\dataset_logs_json_250MB.jsonl"
    $zipPath   = Join-Path $ArqDir "04_dev_banco_e_compactacao\projeto_dev_15000_arquivos.zip"
    $sqlPath   = Join-Path $ArqDir "04_dev_banco_e_compactacao\banco_erp_empresa.sqlite"

    $needAnyNative = $ForcarRegerar -or -not (
        (Test-Path $csvPath) -and (Test-Path $xlsxPath) -and (Test-Path $tifPath) -and
        (Test-Path $svgPath) -and (Test-Path $pdfPath) -and (Test-Path $stlPath) -and
        (Test-Path $objPath) -and (Test-Path $dxfPath) -and (Test-Path $jsonlPath) -and
        (Test-Path $zipPath) -and ((Test-Path $mp4Path) -or (Test-Path $bin4kPath))
    )

    if ($needAnyNative) {
        Write-PrepInfo "Compilando gerador nativo Windows (.NET / C# — execucao local independente de Python ou rede)..."
        Add-Type -TypeDefinition $NativePrepCsharp -ReferencedAssemblies @("System.Drawing.dll", "System.IO.Compression.dll", "System.IO.Compression.FileSystem.dll")

        if ($ForcarRegerar -or -not (Test-Path $csvPath))   { Write-PrepInfo "[1/11] Gerando CSV 2M linhas (~201 MB)..."; [KitPrep.NativeGen]::GenerateCsv2M($csvPath) }
        if ($ForcarRegerar -or -not (Test-Path $xlsxPath))  { Write-PrepInfo "[2/11] Gerando XLSX 250k linhas + formulas..."; [KitPrep.NativeGen]::GenerateXlsxHeavy($xlsxPath) }
        if ($ForcarRegerar -or -not (Test-Path $tifPath))   { Write-PrepInfo "[3/11] Gerando TIFF 96 MP 12000x8000 (~275 MB)..."; [KitPrep.NativeGen]::GenerateTiff96MP($tifPath) }
        if ($ForcarRegerar -or -not (Test-Path $svgPath))   { Write-PrepInfo "[4/11] Gerando SVG 100k vetores..."; [KitPrep.NativeGen]::GenerateSvg100k($svgPath) }
        if ($ForcarRegerar -or -not (Test-Path $pdfPath))   { Write-PrepInfo "[5/11] Gerando PDF 50 paginas alta resolucao..."; [KitPrep.NativeGen]::GeneratePdf50($pdfPath) }
        if ($ForcarRegerar -or -not (Test-Path $stlPath))   { Write-PrepInfo "[6/11] Gerando STL 3D 1.5M triangulos (~72 MB)..."; [KitPrep.NativeGen]::GenerateStl15M($stlPath) }
        if ($ForcarRegerar -or -not (Test-Path $objPath))   { Write-PrepInfo "[7/11] Gerando OBJ Arquitetura..."; [KitPrep.NativeGen]::GenerateObj($objPath) }
        if ($ForcarRegerar -or -not (Test-Path $dxfPath))   { Write-PrepInfo "[8/11] Gerando DXF CAD R12..."; [KitPrep.NativeGen]::GenerateDxf($dxfPath) }
        if ($ForcarRegerar -or -not (Test-Path $zipPath))   { Write-PrepInfo "[9/11] Gerando ZIP Dev 15.000 arquivos (~89 MB)..."; [KitPrep.NativeGen]::GenerateZip15k($zipPath) }
        if ($ForcarRegerar -or -not (Test-Path $jsonlPath)) { Write-PrepInfo "[10/11] Gerando JSONL Logs 255 MB..."; [KitPrep.NativeGen]::GenerateJsonl250M($jsonlPath) }

        # Se Python + libs ja estiverem presentes, opcionalmente gera MP4 e SQLite reais; senao gera arquivo streaming 270MB
        $pyScript = Join-Path $ScriptDir "gerar_arquivos.py"
        if (($ForcarRegerar -or -not (Test-Path $mp4Path) -or -not (Test-Path $sqlPath)) -and (Test-Path $pyScript)) {
            $hasPyCv = $false
            try {
                $null = & python -c "import cv2, numpy" 2>$null
                if ($LASTEXITCODE -eq 0) { $hasPyCv = $true }
            } catch { }
            if ($hasPyCv) {
                $targets = @()
                if ($ForcarRegerar -or -not (Test-Path $mp4Path)) { $targets += "mp4" }
                if ($ForcarRegerar -or -not (Test-Path $sqlPath)) { $targets += "sqlite" }
                if ($targets.Count -gt 0) {
                    Write-PrepInfo ("[11/11] Python + OpenCV detectados! Gerando " + ($targets -join ", ") + " reais...")
                    & python $pyScript @targets
                }
            }
        }
        if ((Test-Path $mp4Path) -and (Test-Path $bin4kPath)) {
            Remove-Item -LiteralPath $bin4kPath -Force -ErrorAction SilentlyContinue
        } elseif (-not (Test-Path $mp4Path) -and ($ForcarRegerar -or -not (Test-Path $bin4kPath))) {
            Write-PrepInfo "[11/11] Gerando carga streaming 270 MB (sem depender de OpenCV/Python)..."
            [KitPrep.NativeGen]::GenerateStreamingBin($bin4kPath, 270)
        }
    }

    $invAfter = Get-FuryKitInventory
    Write-PrepOk ("Massa de dados provisionada: {0} arquivos ({1} GB) em {2}" -f $invAfter.HeavyCount, $invAfter.HeavyGB, $ArqDir)
}

function Copy-HeavyToLocalDisk {
    Write-PrepSec "Copiando Massa de Dados para Disco Local (C:\TesteMaquinas_Local)"
    $inv = Get-FuryKitInventory
    if ($inv.HeavyCount -lt 5) {
        Write-PrepWarn "Massa de dados ausente neste diretorio. Executando provisionamento inicial..."
        Ensure-HeavyKitFiles
    }
    $dest = "C:\TesteMaquinas_Local"
    if (-not (Test-Path $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
    Write-PrepInfo "Copiando de '$ArqDir' para '$dest'..."
    & robocopy $ArqDir $dest /E /R:2 /W:2 /NP /ETA
    if ($LASTEXITCODE -lt 8) {
        Write-PrepOk "Copia concluida em $dest! Abrindo pasta no Explorer..."
        Start-Process explorer.exe -ArgumentList "`"$dest`""
    } else {
        throw "Robocopy retornou codigo $LASTEXITCODE ao copiar para $dest."
    }
}

switch ($Acao) {
    "SomenteVerificar" {
        $inv = Get-FuryKitInventory
        $inv | ConvertTo-Json -Compress
        exit 0
    }
    "Ferramentas" {
        Install-AllPortableTools
        if ($IncluirPawnIo) { Install-PawnIoDriverNow }
    }
    "Pesados" {
        Ensure-HeavyKitFiles
    }
    "PawnIO" {
        Install-PawnIoDriverNow
    }
    "CopiarLocal" {
        Copy-HeavyToLocalDisk
    }
    "Tudo" {
        Install-AllPortableTools
        Ensure-HeavyKitFiles
        if ($IncluirPawnIo) { Install-PawnIoDriverNow }
        Write-PrepOk "Provisionamento concluido com exito. Suite preparada para ensaios de carga sustentada."
    }
}
