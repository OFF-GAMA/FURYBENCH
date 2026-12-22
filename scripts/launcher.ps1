param(
    [switch]$TestLoadOnly
)

$ErrorActionPreference = "Stop"

$ScriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($ScriptDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}
$KitRoot      = Split-Path -Parent $ScriptDir
$BenchScript  = Join-Path $ScriptDir "benchmark.ps1"
$ResDir       = Join-Path $KitRoot "resultados"
$DashboardHtml = Join-Path $ResDir "DASHBOARD_FURYBENCH.html"
$FurGuiExe    = Join-Path $KitRoot "ferramentas\FurMark\FurMark_GUI.exe"
$FurCliExe    = Join-Path $KitRoot "ferramentas\FurMark\furmark.exe"
$LhmExe       = Join-Path $KitRoot "ferramentas\LibreHardwareMonitor\LibreHardwareMonitor.exe"
$LhmDll       = Join-Path $KitRoot "ferramentas\LibreHardwareMonitor\LibreHardwareMonitorLib.dll"
$BaixarToolsBat = Join-Path $KitRoot "BAIXAR_FERRAMENTAS_PORTATEIS.bat"
$BaixarFurBat = Join-Path $KitRoot "BAIXAR_FURMARK_PORTATIL.bat"
$SelfScript   = $MyInvocation.MyCommand.Path
$ConfigFile   = Join-Path $KitRoot "furybench_config.json"

function Test-PawnIoInstalled {
    if (Test-Path "$env:ProgramFiles\PawnIO\PawnIO.sys") { return $true }
    if (Test-Path "$env:SystemRoot\System32\drivers\PawnIO.sys") { return $true }
    try {
        if (Get-Service -Name "PawnIO*" -ErrorAction SilentlyContinue) { return $true }
    } catch {}
    try {
        $uninst = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue |
                  Where-Object { $_.DisplayName -match "PawnIO" }
        if ($uninst) { return $true }
    } catch {}
    return $false
}

function Load-FuryLauncherConfig {
    $def = [pscustomobject]@{
        TecnicoPadrao = ""
        PastaCentral  = ""
        WebhookUrl    = ""
        AlertarSempre = $false
    }
    if (Test-Path $ConfigFile) {
        try {
            $raw = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($raw) {
                if ($null -ne $raw.TecnicoPadrao) { $def.TecnicoPadrao = [string]$raw.TecnicoPadrao }
                if ($null -ne $raw.PastaCentral)  { $def.PastaCentral  = [string]$raw.PastaCentral }
                if ($null -ne $raw.WebhookUrl)    { $def.WebhookUrl    = [string]$raw.WebhookUrl }
                if ($null -ne $raw.AlertarSempre) { $def.AlertarSempre = [bool]$raw.AlertarSempre }
            }
        } catch {}
    }
    return $def
}

$script:Cfg = Load-FuryLauncherConfig
$PawnIoInstalled = Test-PawnIoInstalled

$IsAdmin = $false
try {
    $IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }

Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase, System.Xaml

# Coleta rapida de hardware para o cabecalho do Launcher
$Hostname = $env:COMPUTERNAME
$CpuName  = "Processador Windows"
$RamGB    = 0.0
$GpuName  = "Placa de Video"
$DetectedType = "Desktop"
$PowerNote    = "Alimentacao AC Direta"

try {
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cpu -and $cpu.Name) { $CpuName = ($cpu.Name -replace '\s+', ' ').Trim() }
} catch { }
try {
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    if ($cs -and $cs.TotalPhysicalMemory) { $RamGB = [Math]::Round($cs.TotalPhysicalMemory / 1GB, 1) }
} catch { }
try {
    $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name })
    if ($gpus.Count -gt 0) {
        $ded = $gpus | Where-Object { $_.Name -match "NVIDIA|GeForce|RTX|GTX|Quadro|Radeon RX|Radeon Pro|Intel Arc" } | Select-Object -First 1
        $GpuName = if ($ded) { $ded.Name.Trim() } else { $gpus[0].Name.Trim() }
    }
} catch { }
try {
    $bats = @(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    $enc  = @(Get-CimInstance -ClassName Win32_SystemEnclosure -ErrorAction SilentlyContinue)
    $codes = @()
    foreach ($e in $enc) { if ($e.ChassisTypes) { $codes += $e.ChassisTypes } }
    $laptopCodes = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    $isLap = ($codes | Where-Object { $_ -in $laptopCodes }).Count -gt 0
    if ($bats.Count -gt 0 -or $isLap) {
        $DetectedType = "Notebook"
        if ($bats.Count -gt 0) {
            $b0 = $bats[0]
            $pct = if ($b0.EstimatedChargeRemaining -ne $null) { "$($b0.EstimatedChargeRemaining)%" } else { "N/D" }
            $onAc = ($b0.BatteryStatus -in @(2, 6, 7, 8, 9))
            $PowerNote = if ($onAc) { "Na Tomada (AC) - $pct" } else { "ATENCAO: Na Bateria ($pct)!" }
        } else {
            $PowerNote = "Chassi Portatil"
        }
    }
} catch { }

$FurInstalled = (Test-Path $FurCliExe)
$LhmInstalled = (Test-Path $LhmDll)

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="FURYBENCH PRO v3.0 - Homologacao Corporativa, Raio-X, SMART, Rede &amp; Estresse"
        Width="1120" Height="770" MinWidth="980" MinHeight="700"
        WindowStartupLocation="CenterScreen"
        Background="#070A0F" Foreground="#E2E8F0" FontFamily="Segoe UI">
  <Window.Resources>
    <Style TargetType="TabItem">
      <Setter Property="Background" Value="#0B111B"/>
      <Setter Property="Foreground" Value="#94A3B8"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Padding" Value="18,10"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TabItem">
            <Border Name="Bd" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1,1,1,0" CornerRadius="8,8,0,0" Margin="0,0,6,0" Padding="20,10">
              <ContentPresenter ContentSource="Header" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#131D2E"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="#38BDF8"/>
                <Setter Property="Foreground" Value="#F8FAFC"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#111A29"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#CBD5E1"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Margin" Value="0,4,16,4"/>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Background" Value="#111827"/>
      <Setter Property="Foreground" Value="#F1F5F9"/>
      <Setter Property="Padding" Value="8,5"/>
    </Style>
  </Window.Resources>

  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Cabecalho Executivo -->
    <Border Grid.Row="0" Background="#0F1520" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="12" Padding="18,14" Margin="0,0,0,14">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0">
          <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
            <Border Background="#0EA5E9" CornerRadius="4" Padding="7,2" Margin="0,0,10,0" VerticalAlignment="Center">
              <TextBlock Text="FURYBENCH PRO v3.0" Foreground="#070A0F" FontWeight="ExtraBold" FontSize="11"/>
            </Border>
            <TextBlock Name="TxtDetectedBadge" Text="ESTACAO DETECTADA" Foreground="#A78BFA" FontWeight="Bold" FontSize="11.5" VerticalAlignment="Center"/>
          </StackPanel>
          <TextBlock Text="Homologacao Corporativa, Raio-X 5s, SMART/Bateria, Rede &amp; FurMark 2" FontSize="17" FontWeight="Bold" Foreground="#F8FAFC"/>
          <TextBlock Name="TxtHwSummary" Text="Carregando hardware..." FontSize="12" Foreground="#94A3B8" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <Border Name="BadgePrivilege" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="8" Padding="11,8" Margin="0,0,8,0">
            <StackPanel>
              <TextBlock Text="LIMPEZA &amp; SENSORES" FontSize="10" Foreground="#64748B" FontWeight="Bold"/>
              <TextBlock Name="TxtPrivStatus" Text="Verificando..." FontSize="12" FontWeight="Bold" Foreground="#F59E0B"/>
            </StackPanel>
          </Border>
          <Border Name="BadgeFurMark" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="8" Padding="11,8" Margin="0,0,8,0">
            <StackPanel>
              <TextBlock Text="FURMARK 2 OFICIAL" FontSize="10" Foreground="#64748B" FontWeight="Bold"/>
              <TextBlock Name="TxtFurStatus" Text="Verificando..." FontSize="12" FontWeight="Bold" Foreground="#22C55E"/>
            </StackPanel>
          </Border>
          <Border Name="BadgeLhm" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="8" Padding="11,8">
            <StackPanel>
              <TextBlock Text="SENSORES C (LHM)" FontSize="10" Foreground="#64748B" FontWeight="Bold"/>
              <TextBlock Name="TxtLhmStatus" Text="Verificando..." FontSize="12" FontWeight="Bold" Foreground="#22C55E"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Abas: NOTEBOOK vs DESKTOP / WORKSTATION -->
    <TabControl Name="StationTabs" Grid.Row="1" Background="#0F1520" BorderBrush="#1E293B" BorderThickness="1" Padding="14">

      <!-- ABA 1: NOTEBOOK -->
      <TabItem Name="TabNotebook" Header="  NOTEBOOK  ">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Border Grid.Row="0" Background="#131026" BorderBrush="#4C1D95" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,0,12">
            <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#DDD6FE">
              <Run FontWeight="Bold">Perfil Notebook:</Run> avalia fluidez corporativa, consumo de RAM com varias abas abertas e estabilidade termica tipica de chassi compacto. Recomenda-se testar conectado na tomada (AC).
            </TextBlock>
          </Border>

          <Grid Grid.Row="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="12"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- Notebook Corporativo -->
            <Border Name="BorderNbCorp" Grid.Column="0" Background="#0B111B" BorderBrush="#22C55E" BorderThickness="1.5" CornerRadius="10" Padding="16" Cursor="Hand">
              <StackPanel>
                <RadioButton Name="RbNbCorp" GroupName="NbMode" IsChecked="True" Foreground="#4ADE80" FontWeight="Bold" FontSize="14.5" Content="USO CORPORATIVO"/>
                <Border Background="#052E16" CornerRadius="4" Padding="8,3" HorizontalAlignment="Left" Margin="22,6,0,10">
                  <TextBlock Text="PADRAO ~6 MIN | MULTI-ABAS + MULTITAREFA" FontSize="10.5" FontWeight="Bold" Foreground="#4ADE80"/>
                </Border>
                <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#CBD5E1" LineHeight="20">
                  • Abre navegador isolado com 18 abas corporativas reais (Edge/Chrome)<LineBreak/>
                  • Simula 24 abas SaaS + Planilha FP64 + Reuniao 1080p + Docs I/O<LineBreak/>
                  • GPU FurBench OpenGL + FurMark 2 Oficial 720p + Disco NVMe/SSD<LineBreak/>
                  • Gera nota 0 a 100 por area e veredito do que vai aguentar
                </TextBlock>
              </StackPanel>
            </Border>

            <!-- Notebook Pesado -->
            <Border Name="BorderNbPesado" Grid.Column="2" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1.5" CornerRadius="10" Padding="16" Cursor="Hand">
              <StackPanel>
                <RadioButton Name="RbNbPesado" GroupName="NbMode" Foreground="#FB923C" FontWeight="Bold" FontSize="14.5" Content="MODO PESADO / EXTREMO"/>
                <Border Background="#431407" CornerRadius="4" Padding="8,3" HorizontalAlignment="Left" Margin="22,6,0,10">
                  <TextBlock Text="BURN-IN ~12 MIN | ESTRESSE MAXIMO CONTINUO" FontSize="10.5" FontWeight="Bold" Foreground="#FB923C"/>
                </Border>
                <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#CBD5E1" LineHeight="20">
                  • Carga maxima prolongada: inicia em 95% -&gt; 100%, RAM ate 74%, Disco 256MB<LineBreak/>
                  • CPU Single/Multi dobrada, Raytrace 720p, Imagem 4K x14, Cripto 512MB<LineBreak/>
                  • FurBench 1600x900 (42s) + FurMark 2 Oficial Full HD 1080p (60s)<LineBreak/>
                  • Detecta superaquecimento (throttling) e mostra o Teto Real
                </TextBlock>
              </StackPanel>
            </Border>
          </Grid>
        </Grid>
      </TabItem>

      <!-- ABA 2: DESKTOP / WORKSTATION -->
      <TabItem Name="TabDesktop" Header="  DESKTOP / WORKSTATION  ">
        <Grid>
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <Border Grid.Row="0" Background="#0B1D2E" BorderBrush="#0284C7" BorderThickness="1" CornerRadius="8" Padding="12,10" Margin="0,0,0,12">
            <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#BAE6FD">
              <Run FontWeight="Bold">Perfil Desktop / Workstation:</Run> regua corporativa mais exigente, mais abas simultaneas, maior carga 3D/VRAM em Full HD e burn-in estendido de CPU, memoria, fonte e GPU.
            </TextBlock>
          </Border>

          <Grid Grid.Row="1">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="12"/>
              <ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>

            <!-- Desktop Corporativo -->
            <Border Name="BorderDkCorp" Grid.Column="0" Background="#0B111B" BorderBrush="#22C55E" BorderThickness="1.5" CornerRadius="10" Padding="16" Cursor="Hand">
              <StackPanel>
                <RadioButton Name="RbDkCorp" GroupName="DkMode" IsChecked="True" Foreground="#4ADE80" FontWeight="Bold" FontSize="14.5" Content="USO CORPORATIVO DESKTOP"/>
                <Border Background="#052E16" CornerRadius="4" Padding="8,3" HorizontalAlignment="Left" Margin="22,6,0,10">
                  <TextBlock Text="PADRAO ~6 MIN | 25-32 ABAS + MULTITAREFA INTENSA" FontSize="10.5" FontWeight="Bold" Foreground="#4ADE80"/>
                </Border>
                <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#CBD5E1" LineHeight="20">
                  • Abre navegador isolado com 25 abas corporativas pesadas (Edge/Chrome)<LineBreak/>
                  • Simula 32 abas SaaS + Excel 250k + Reuniao 1080p + Docs I/O<LineBreak/>
                  • FurBench OpenGL + FurMark 2 Oficial 720p + Banco/QD8 SSD<LineBreak/>
                  • Gera nota 0 a 100 Workstation/Escritorio e relatorio Dark Mode
                </TextBlock>
              </StackPanel>
            </Border>

            <!-- Desktop Pesado -->
            <Border Name="BorderDkPesado" Grid.Column="2" Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1.5" CornerRadius="10" Padding="16" Cursor="Hand">
              <StackPanel>
                <RadioButton Name="RbDkPesado" GroupName="DkMode" Foreground="#FB923C" FontWeight="Bold" FontSize="14.5" Content="MODO PESADO / EXTREMO DESKTOP"/>
                <Border Background="#431407" CornerRadius="4" Padding="8,3" HorizontalAlignment="Left" Margin="22,6,0,10">
                  <TextBlock Text="BURN-IN ~15 MIN | WORKSTATION NO LIMITE MAXIMO" FontSize="10.5" FontWeight="Bold" Foreground="#FB923C"/>
                </Border>
                <TextBlock TextWrapping="Wrap" FontSize="12.5" Foreground="#CBD5E1" LineHeight="20">
                  • Estresse combinado bruto CPU Matrizes 64x64 + RAM 74% + Disco 2GB/QD8<LineBreak/>
                  • Raytrace 720p x16, Imagem 4K x14, Cripto 512MB, ERP 4,5M linhas<LineBreak/>
                  • FurBench Full HD 1920x1080 (42s) + FurMark 2 Oficial Full HD 1080p (60s)<LineBreak/>
                  • Estresse GPU 1024x600 simultaneo — testa VRM, fonte e GPU dedicada
                </TextBlock>
              </StackPanel>
            </Border>
          </Grid>
        </Grid>
      </TabItem>
    </TabControl>

    <!-- Parametros Adicionais -->
    <Border Grid.Row="2" Background="#0F1520" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,12,0,12">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <WrapPanel Grid.Column="0" Orientation="Horizontal">
          <CheckBox Name="ChkLimpeza" IsChecked="True" Content="Limpeza Segura (Temp/Cache)"/>
          <CheckBox Name="ChkOutrosUsuarios" IsChecked="True" Content="Limpar cache de outros usuarios (C:\Users\*)"/>
          <CheckBox Name="ChkEnergia" IsChecked="True" Content="Alto Desempenho Automatico"/>
          <CheckBox Name="ChkAbasReais" IsChecked="True" Content="Abrir Navegador Multi-Abas Real (Corporativo)"/>
          <CheckBox Name="ChkFurOficial" IsChecked="True" Content="Rodar FurMark 2 Oficial"/>
          <CheckBox Name="ChkQuick" IsChecked="False" Content="Modo Rapido (~1 min)"/>
        </WrapPanel>
        <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="10,0,0,0">
          <TextBlock Text="Duracao:" Foreground="#94A3B8" VerticalAlignment="Center" Margin="0,0,8,0" FontWeight="SemiBold"/>
          <ComboBox Name="CmbDuracao" Width="135" SelectedIndex="0" Background="#1E293B" Foreground="#0F172A" FontWeight="SemiBold">
            <ComboBoxItem Content="Padrao do Modo" Tag="0"/>
            <ComboBoxItem Content="5 minutos" Tag="5"/>
            <ComboBoxItem Content="6 minutos" Tag="6"/>
            <ComboBoxItem Content="10 minutos" Tag="10"/>
            <ComboBoxItem Content="12 minutos" Tag="12"/>
            <ComboBoxItem Content="15 minutos" Tag="15"/>
            <ComboBoxItem Content="20 minutos" Tag="20"/>
            <ComboBoxItem Content="30 minutos" Tag="30"/>
          </ComboBox>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Barra de Ativo / Rede e Barra de Acoes -->
    <StackPanel Grid.Row="3">
      <Border Background="#0B111B" BorderBrush="#1E293B" BorderThickness="1" CornerRadius="8" Padding="12,8" Margin="0,0,0,10">
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="Patrimonio:" Foreground="#94A3B8" FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBox Name="TxtPatrimonio" Width="115" Height="26" VerticalContentAlignment="Center"
                     Background="#070A0F" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="6,2" Margin="6,0,14,0"
                     ToolTip="Codigo ou tag de patrimonio da maquina (opcional)"/>
            <TextBlock Text="Setor:" Foreground="#94A3B8" FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBox Name="TxtSetor" Width="130" Height="26" VerticalContentAlignment="Center"
                     Background="#070A0F" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="6,2" Margin="6,0,14,0"
                     ToolTip="Departamento ou setor corporativo (opcional)"/>
            <TextBlock Text="Tecnico:" Foreground="#94A3B8" FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBox Name="TxtTecnico" Width="135" Height="26" VerticalContentAlignment="Center"
                     Background="#070A0F" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="6,2" Margin="6,0,14,0"
                     ToolTip="Nome do tecnico responsavel (carregado de furybench_config.json se configurado)"/>
            <TextBlock Name="TxtRedeBadge" Text="Modo Local" Foreground="#64748B" FontSize="11.5" FontWeight="SemiBold" VerticalAlignment="Center"/>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Horizontal" HorizontalAlignment="Right">
            <Button Name="BtnPawnIo" Content="Driver CPU C (PawnIO)" Padding="10,6" Margin="0,0,8,0"
                    Background="#422006" Foreground="#FBBF24" BorderBrush="#D97706" BorderThickness="1" FontSize="11.5" FontWeight="Bold" Cursor="Hand"
                    Visibility="Collapsed" ToolTip="Baixar e instalar driver oficial PawnIO (~3.3 MB) para leitura termica de CPU no Windows 11"/>
            <Button Name="BtnConfig" Content="Rede / Alertas" Padding="11,6"
                    Background="#0F172A" Foreground="#A78BFA" BorderBrush="#6D28D9" BorderThickness="1" FontSize="11.5" FontWeight="Bold" Cursor="Hand"
                    ToolTip="Configurar Pasta Central na Rede, Webhook Discord/Teams e Tecnico Padrao"/>
          </StackPanel>
        </Grid>
      </Border>
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <StackPanel Grid.Column="0" Orientation="Horizontal">
          <Button Name="BtnDashboard" Content="Dashboard Geral" Padding="10,10" Margin="0,0,6,0"
                  Background="#0F172A" Foreground="#38BDF8" BorderBrush="#0284C7" BorderThickness="1" FontWeight="Bold" Cursor="Hand"/>
          <Button Name="BtnRelatorios" Content="Pasta Relatorios" Padding="10,10" Margin="0,0,6,0"
                  Background="#111827" Foreground="#E2E8F0" BorderBrush="#334155" BorderThickness="1" FontWeight="SemiBold" Cursor="Hand"/>
          <Button Name="BtnFurMark" Content="Abrir FurMark 2" Padding="10,10" Margin="0,0,6,0"
                  Background="#111827" Foreground="#FB923C" BorderBrush="#7C2D12" BorderThickness="1" FontWeight="SemiBold" Cursor="Hand"/>
          <Button Name="BtnLhm" Content="Sensores C (LHM)" Padding="10,10" Margin="0,0,6,0"
                  Background="#111827" Foreground="#4ADE80" BorderBrush="#166534" BorderThickness="1" FontWeight="SemiBold" Cursor="Hand"/>
          <Button Name="BtnElevarAdmin" Content="Elevar p/ Admin" Padding="10,10"
                  Background="#172554" Foreground="#93C5FD" BorderBrush="#3B82F6" BorderThickness="1" FontWeight="SemiBold" Cursor="Hand"/>
        </StackPanel>
        <TextBlock Name="TxtReadySummary" Grid.Column="1" Text="" Foreground="#94A3B8" FontSize="11.5" VerticalAlignment="Center" HorizontalAlignment="Center" Margin="8,0" TextTrimming="CharacterEllipsis"/>
        <StackPanel Grid.Column="2" Orientation="Horizontal">
          <Button Name="BtnRaioX" Content="RAIO-X 5s" Padding="14,12" Margin="0,0,8,0"
                  Background="#0F766E" Foreground="#FFFFFF" BorderBrush="#2DD4BF" BorderThickness="1" FontSize="12.5" FontWeight="Bold" Cursor="Hand"
                  ToolTip="Auditoria instantanea (~5s): inventario, SMART/Bateria, WHEA/BSOD 7d, Compliance e Rede sem estresse"/>
          <Button Name="BtnIniciar" Content="INICIAR BENCHMARK FURYBENCH" Padding="16,12"
                  Background="#2563EB" Foreground="#FFFFFF" BorderBrush="#38BDF8" BorderThickness="1" FontSize="13" FontWeight="Bold" Cursor="Hand"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win = [Windows.Markup.XamlReader]::Load($reader)

$StationTabs     = $win.FindName("StationTabs")
$TabNotebook     = $win.FindName("TabNotebook")
$TabDesktop      = $win.FindName("TabDesktop")
$RbNbCorp        = $win.FindName("RbNbCorp")
$RbNbPesado      = $win.FindName("RbNbPesado")
$RbDkCorp        = $win.FindName("RbDkCorp")
$RbDkPesado      = $win.FindName("RbDkPesado")
$BorderNbCorp    = $win.FindName("BorderNbCorp")
$BorderNbPesado  = $win.FindName("BorderNbPesado")
$BorderDkCorp    = $win.FindName("BorderDkCorp")
$BorderDkPesado  = $win.FindName("BorderDkPesado")
$ChkLimpeza        = $win.FindName("ChkLimpeza")
$ChkOutrosUsuarios = $win.FindName("ChkOutrosUsuarios")
$ChkEnergia        = $win.FindName("ChkEnergia")
$ChkAbasReais      = $win.FindName("ChkAbasReais")
$ChkFurOficial     = $win.FindName("ChkFurOficial")
$ChkQuick          = $win.FindName("ChkQuick")
$CmbDuracao        = $win.FindName("CmbDuracao")
$BtnDashboard      = $win.FindName("BtnDashboard")
$BtnRelatorios     = $win.FindName("BtnRelatorios")
$BtnFurMark        = $win.FindName("BtnFurMark")
$BtnLhm            = $win.FindName("BtnLhm")
$BtnElevarAdmin    = $win.FindName("BtnElevarAdmin")
$BtnIniciar        = $win.FindName("BtnIniciar")
$TxtDetectedBadge  = $win.FindName("TxtDetectedBadge")
$TxtHwSummary      = $win.FindName("TxtHwSummary")
$TxtPrivStatus     = $win.FindName("TxtPrivStatus")
$TxtFurStatus      = $win.FindName("TxtFurStatus")
$TxtLhmStatus      = $win.FindName("TxtLhmStatus")
$TxtReadySummary   = $win.FindName("TxtReadySummary")

$TxtDetectedBadge.Text = ("CHASSI DETECTADO: {0} | {1}" -f $DetectedType.ToUpper(), $PowerNote)
$TxtHwSummary.Text     = ("{0}  |  {1}  |  {2} GB RAM  |  {3}" -f $Hostname, $CpuName, $RamGB, $GpuName)

if ($IsAdmin) {
    $TxtPrivStatus.Text = "ADMIN: PERFIS + C OK"
    $TxtPrivStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#22C55E")
    $BtnElevarAdmin.Visibility = "Collapsed"
} else {
    $TxtPrivStatus.Text = "PADRAO (SEM ADMIN)"
    $TxtPrivStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F59E0B")
    $BtnElevarAdmin.Visibility = "Visible"
}

if ($FurInstalled) {
    $TxtFurStatus.Text = "PORTATIL PRONTO"
    $TxtFurStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#22C55E")
    $BtnFurMark.Content = "Abrir FurMark 2 GUI"
} else {
    $TxtFurStatus.Text = "NAO INSTALADO"
    $TxtFurStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F59E0B")
    $ChkFurOficial.IsChecked = $false
    $BtnFurMark.Content = "Baixar FurMark 2"
}

if ($LhmInstalled) {
    $TxtLhmStatus.Text = "PORTATIL PRONTO"
    $TxtLhmStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#22C55E")
    $BtnLhm.Content = "Sensores C (LHM)"
} else {
    $TxtLhmStatus.Text = "NAO INSTALADO"
    $TxtLhmStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString("#F59E0B")
    $BtnLhm.Content = "Baixar Ferramentas"
}

if ($DetectedType -eq "Desktop") {
    $StationTabs.SelectedIndex = 1
} else {
    $StationTabs.SelectedIndex = 0
}

$bc = New-Object System.Windows.Media.BrushConverter
$brGreen = $bc.ConvertFromString("#22C55E")
$brOrange = $bc.ConvertFromString("#F97316")
$brDim = $bc.ConvertFromString("#1E293B")

function Get-SelectionState {
    $est = if ($StationTabs.SelectedIndex -eq 1) { "Desktop" } else { "Notebook" }
    $md  = if ($est -eq "Desktop") {
        if ($RbDkPesado.IsChecked) { "Pesado" } else { "Corporativo" }
    } else {
        if ($RbNbPesado.IsChecked) { "Pesado" } else { "Corporativo" }
    }
    return @{ Estacao = $est; Modo = $md }
}

$syncUi = {
    $st = Get-SelectionState
    $BorderNbCorp.BorderBrush   = if ($RbNbCorp.IsChecked) { $brGreen } else { $brDim }
    $BorderNbPesado.BorderBrush = if ($RbNbPesado.IsChecked) { $brOrange } else { $brDim }
    $BorderDkCorp.BorderBrush   = if ($RbDkCorp.IsChecked) { $brGreen } else { $brDim }
    $BorderDkPesado.BorderBrush = if ($RbDkPesado.IsChecked) { $brOrange } else { $brDim }

    $defMin = if ($st.Modo -eq "Pesado") { $(if ($st.Estacao -eq "Desktop") { 15 } else { 12 }) } else { 6 }
    $durTxt = if ($ChkQuick.IsChecked) { "~1 min (-Quick)" }
        elseif ($CmbDuracao.SelectedIndex -gt 0) { $CmbDuracao.SelectedItem.Content }
        else { "~$defMin min" }

    $TxtReadySummary.Text = "Selecionado: $($st.Estacao) / $($st.Modo) ($durTxt)"
}

$StationTabs.Add_SelectionChanged($syncUi)
$BorderNbCorp.Add_MouseLeftButtonDown({ $RbNbCorp.IsChecked = $true })
$BorderNbPesado.Add_MouseLeftButtonDown({ $RbNbPesado.IsChecked = $true })
$BorderDkCorp.Add_MouseLeftButtonDown({ $RbDkCorp.IsChecked = $true })
$BorderDkPesado.Add_MouseLeftButtonDown({ $RbDkPesado.IsChecked = $true })
$RbNbCorp.Add_Checked($syncUi)
$RbNbPesado.Add_Checked($syncUi)
$RbDkCorp.Add_Checked($syncUi)
$RbDkPesado.Add_Checked($syncUi)
$ChkQuick.Add_Checked($syncUi)
$ChkQuick.Add_Unchecked($syncUi)
$ChkLimpeza.Add_Checked({ $ChkOutrosUsuarios.IsEnabled = $true })
$ChkLimpeza.Add_Unchecked({ $ChkOutrosUsuarios.IsEnabled = $false })
$CmbDuracao.Add_SelectionChanged($syncUi)
& $syncUi

$BtnElevarAdmin.Add_Click({
    try {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList "-STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$SelfScript`""
        $win.Close()
    } catch {
        [System.Windows.MessageBox]::Show("Elevacao cancelada pelo usuario.", "FURYBENCH PRO")
    }
})

$BtnDashboard.Add_Click({
    if (Test-Path $DashboardHtml) {
        Start-Process $DashboardHtml
    } else {
        $ans = [System.Windows.MessageBox]::Show("O Dashboard Geral ainda nao foi gerado porque nenhum teste foi concluido nesta pasta.`n`nDeseja abrir a pasta resultados mesmo assim?", "FURYBENCH PRO - Dashboard Geral", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Information)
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
    } elseif (Test-Path $BaixarToolsBat) {
        Start-Process cmd.exe -ArgumentList "/c `"`"$BaixarToolsBat`"`""
    } elseif (Test-Path $BaixarFurBat) {
        Start-Process cmd.exe -ArgumentList "/c `"`"$BaixarFurBat`"`""
    } else {
        [System.Windows.MessageBox]::Show("Execute BAIXAR_FERRAMENTAS_PORTATEIS.bat na raiz do kit.", "FURYBENCH PRO")
    }
})

$BtnLhm.Add_Click({
    if (Test-Path $LhmExe) {
        Start-Process -FilePath $LhmExe -WorkingDirectory (Split-Path -Parent $LhmExe)
    } elseif (Test-Path $BaixarToolsBat) {
        Start-Process cmd.exe -ArgumentList "/c `"`"$BaixarToolsBat`"`""
    } else {
        [System.Windows.MessageBox]::Show("Execute BAIXAR_FERRAMENTAS_PORTATEIS.bat para baixar o LibreHardwareMonitor portatil.", "FURYBENCH PRO")
    }
})

$TxtPatrimonio = $win.FindName("TxtPatrimonio")
$TxtSetor      = $win.FindName("TxtSetor")
$TxtTecnico    = $win.FindName("TxtTecnico")
$TxtRedeBadge  = $win.FindName("TxtRedeBadge")
$BtnRaioX      = $win.FindName("BtnRaioX")
$BtnConfig     = $win.FindName("BtnConfig")
$BtnPawnIo     = $win.FindName("BtnPawnIo")
$BadgeLhmRef   = $win.FindName("BadgeLhm")
$TxtLhmRef     = $win.FindName("TxtLhmStatus")

if ($script:Cfg.TecnicoPadrao -and [string]::IsNullOrWhiteSpace($TxtTecnico.Text)) {
    $TxtTecnico.Text = $script:Cfg.TecnicoPadrao
}

function Update-FuryLauncherBadges {
    $hasShare = -not [string]::IsNullOrWhiteSpace($script:Cfg.PastaCentral)
    $hasHook  = -not [string]::IsNullOrWhiteSpace($script:Cfg.WebhookUrl)
    if ($hasShare -and $hasHook) {
        $TxtRedeBadge.Text = "Central + Webhook"
        $TxtRedeBadge.Foreground = "#38BDF8"
    } elseif ($hasShare) {
        $TxtRedeBadge.Text = "Pasta Central OK"
        $TxtRedeBadge.Foreground = "#4ADE80"
    } elseif ($hasHook) {
        $TxtRedeBadge.Text = "Webhook Ativo"
        $TxtRedeBadge.Foreground = "#A78BFA"
    } else {
        $TxtRedeBadge.Text = "Modo Local"
        $TxtRedeBadge.Foreground = "#64748B"
    }

    if ($LhmInstalled) {
        if ($PawnIoInstalled) {
            $TxtLhmRef.Text = "LHM + PAWNIO OK"
            $TxtLhmRef.Foreground = "#22C55E"
            $BadgeLhmRef.BorderBrush = "#166534"
            $BtnPawnIo.Visibility = [System.Windows.Visibility]::Collapsed
        } else {
            $TxtLhmRef.Text = "LHM OK (SEM PAWNIO)"
            $TxtLhmRef.Foreground = "#F59E0B"
            $BadgeLhmRef.BorderBrush = "#92400E"
            $BtnPawnIo.Visibility = [System.Windows.Visibility]::Visible
        }
    }
}
Update-FuryLauncherBadges

function Add-FuryV3CommonArgs {
    param([System.Collections.IList]$ArgList)
    $pat = if ($TxtPatrimonio.Text) { $TxtPatrimonio.Text.Trim().Replace('"', '') } else { "" }
    $set = if ($TxtSetor.Text) { $TxtSetor.Text.Trim().Replace('"', '') } else { "" }
    $tec = if ($TxtTecnico.Text) { $TxtTecnico.Text.Trim().Replace('"', '') } else { "" }
    $shr = if ($script:Cfg.PastaCentral) { $script:Cfg.PastaCentral.Trim().Replace('"', '') } else { "" }
    $whk = if ($script:Cfg.WebhookUrl) { $script:Cfg.WebhookUrl.Trim().Replace('"', '') } else { "" }
    if ($pat) { $ArgList.Add("-Patrimonio"); $ArgList.Add("`"$pat`"") }
    if ($set) { $ArgList.Add("-Setor");      $ArgList.Add("`"$set`"") }
    if ($tec) { $ArgList.Add("-Tecnico");    $ArgList.Add("`"$tec`"") }
    if ($shr) { $ArgList.Add("-PastaCentral"); $ArgList.Add("`"$shr`"") }
    if ($whk) { $ArgList.Add("-WebhookUrl");   $ArgList.Add("`"$whk`"") }
    if ($script:Cfg.AlertarSempre) { $ArgList.Add("-AlertarSempre") }
}

$BtnRaioX.Add_Click({
    $psArgs = New-Object System.Collections.Generic.List[string]
    @("-NoExit", "-STA", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$BenchScript`"", "-SomenteAuditoria") | ForEach-Object { $psArgs.Add($_) }
    Add-FuryV3CommonArgs -ArgList $psArgs
    Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs.ToArray() -WorkingDirectory $KitRoot
    $win.Close()
})

$BtnPawnIo.Add_Click({
    $msg = "O driver oficial PawnIO (~3.3 MB, assinado digitalmente em github.com/namazso/PawnIO.Setup) permite ao LibreHardwareMonitor ler temperaturas reais da CPU e sensores internos no Windows 11.`n`nDeseja baixar e iniciar o instalador oficial agora (sera solicitada permissao de Administrador)?"
    $resp = [System.Windows.MessageBox]::Show($win, $msg, "Instalar Driver PawnIO (Sensores CPU)", [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Question)
    if ($resp -ne [System.Windows.MessageBoxResult]::Yes) { return }
    $pawnTmp = Join-Path $env:TEMP "PawnIO_setup_furybench.exe"
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri "https://github.com/namazso/PawnIO.Setup/releases/latest/download/PawnIO_setup.exe" -OutFile $pawnTmp -UseBasicParsing -TimeoutSec 60
        if (Test-Path $pawnTmp) {
            Start-Process -FilePath $pawnTmp -Verb RunAs -Wait
        }
    } catch {
        [System.Windows.MessageBox]::Show($win, "Falha ao baixar ou executar o PawnIO_setup.exe:`n$($_.Exception.Message)", "FURYBENCH PRO v3.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
    } finally {
        if (Test-Path $pawnTmp) { Remove-Item -LiteralPath $pawnTmp -Force -ErrorAction SilentlyContinue }
    }
    $PawnIoInstalled = Test-PawnIoInstalled
    Update-FuryLauncherBadges
})

$BtnConfig.Add_Click({
    [xml]$cfgXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        Title="Configuracao de Rede Central e Webhooks - FURYBENCH PRO v3.0"
        Width="560" Height="395" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        Background="#070A0F" Foreground="#E2E8F0" FontFamily="Segoe UI">
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0" Margin="0,0,0,12">
      <TextBlock Text="REDE CENTRAL &amp; ALERTAS (furybench_config.json)" FontSize="14" FontWeight="Bold" Foreground="#38BDF8"/>
      <TextBlock Text="Salvo localmente na pasta do kit (ignorado pelo Git para manter URLs seguras)." FontSize="11.5" Foreground="#94A3B8" Margin="0,3,0,0"/>
    </StackPanel>
    <StackPanel Grid.Row="1">
      <TextBlock Text="Tecnico Padrao:" FontSize="12" FontWeight="SemiBold" Foreground="#CBD5E1" Margin="0,0,0,4"/>
      <TextBox Name="CfgTecnico" Height="28" VerticalContentAlignment="Center" Background="#0B111B" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="7,2" Margin="0,0,0,10"/>
      <TextBlock Text="Pasta Central na Rede (UNC ex: \\SERVIDOR\FuryBench ou pasta local):" FontSize="12" FontWeight="SemiBold" Foreground="#CBD5E1" Margin="0,0,0,4"/>
      <TextBox Name="CfgPasta" Height="28" VerticalContentAlignment="Center" Background="#0B111B" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="7,2" Margin="0,0,0,10"/>
      <TextBlock Text="Webhook URL (Discord, Teams / Power Automate ou JSON POST):" FontSize="12" FontWeight="SemiBold" Foreground="#CBD5E1" Margin="0,0,0,4"/>
      <TextBox Name="CfgWebhook" Height="28" VerticalContentAlignment="Center" Background="#0B111B" Foreground="#F8FAFC" BorderBrush="#334155" BorderThickness="1" Padding="7,2" Margin="0,0,0,10"/>
      <CheckBox Name="CfgSempre" Content="Alertar no Webhook sempre (inclusive maquinas 100% saudaveis)" Foreground="#E2E8F0" FontSize="12" Margin="0,4,0,0"/>
    </StackPanel>
    <Grid Grid.Row="2" Margin="0,12,0,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <Button Name="BtnTestarHook" Grid.Column="0" Content="Testar Webhook" Padding="12,8" Background="#1E1B4B" Foreground="#C4B5FD" BorderBrush="#6D28D9" BorderThickness="1" FontWeight="SemiBold" Cursor="Hand"/>
      <StackPanel Grid.Column="2" Orientation="Horizontal">
        <Button Name="BtnCfgCancelar" Content="Cancelar" Padding="14,8" Margin="0,0,8,0" Background="#111827" Foreground="#CBD5E1" BorderBrush="#334155" BorderThickness="1" Cursor="Hand"/>
        <Button Name="BtnCfgSalvar" Content="Salvar Configuracao" Padding="16,8" Background="#2563EB" Foreground="#FFFFFF" BorderBrush="#38BDF8" BorderThickness="1" FontWeight="Bold" Cursor="Hand"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
"@
    $cfgReader = New-Object System.Xml.XmlNodeReader $cfgXaml
    $cfgWin = [Windows.Markup.XamlReader]::Load($cfgReader)
    $cfgWin.Owner = $win
    $cTec = $cfgWin.FindName("CfgTecnico"); $cPas = $cfgWin.FindName("CfgPasta")
    $cWhk = $cfgWin.FindName("CfgWebhook"); $cSem = $cfgWin.FindName("CfgSempre")
    $cTec.Text = if ($TxtTecnico.Text) { $TxtTecnico.Text.Trim() } else { $script:Cfg.TecnicoPadrao }
    $cPas.Text = $script:Cfg.PastaCentral
    $cWhk.Text = $script:Cfg.WebhookUrl
    $cSem.IsChecked = [bool]$script:Cfg.AlertarSempre

    $cfgWin.FindName("BtnCfgCancelar").Add_Click({ $cfgWin.Close() })
    $cfgWin.FindName("BtnTestarHook").Add_Click({
        $url = $cWhk.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($url)) {
            [System.Windows.MessageBox]::Show($cfgWin, "Informe uma Webhook URL antes de testar.", "FURYBENCH PRO v3.0", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Warning) | Out-Null
            return
        }
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $body = @{
                content = "[FURYBENCH PRO v3.0] Teste de conexao Webhook OK na estacao $env:COMPUTERNAME."
                text    = "[FURYBENCH PRO v3.0] Teste de conexao Webhook OK na estacao $env:COMPUTERNAME."
                evento  = "teste_webhook"
                maquina = $env:COMPUTERNAME
            } | ConvertTo-Json -Depth 3
            $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
            $null = Invoke-RestMethod -Uri $url -Method Post -Body $bytes -ContentType "application/json; charset=utf-8" -TimeoutSec 10
            [System.Windows.MessageBox]::Show($cfgWin, "Webhook respondeu com sucesso!", "Teste de Webhook", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Information) | Out-Null
        } catch {
            [System.Windows.MessageBox]::Show($cfgWin, "Falha ao enviar teste:`n$($_.Exception.Message)", "Teste de Webhook", [System.Windows.MessageBoxButton]::OK, [System.Windows.MessageBoxImage]::Error) | Out-Null
        }
    })
    $cfgWin.FindName("BtnCfgSalvar").Add_Click({
        $newCfg = [ordered]@{
            TecnicoPadrao = $cTec.Text.Trim()
            PastaCentral  = $cPas.Text.Trim()
            WebhookUrl    = $cWhk.Text.Trim()
            AlertarSempre = [bool]$cSem.IsChecked
        }
        $json = $newCfg | ConvertTo-Json -Depth 3
        $utf8Bom = New-Object System.Text.UTF8Encoding($true)
        [System.IO.File]::WriteAllText($ConfigFile, $json, $utf8Bom)
        $script:Cfg = [pscustomobject]$newCfg
        if ($script:Cfg.TecnicoPadrao) { $TxtTecnico.Text = $script:Cfg.TecnicoPadrao }
        Update-FuryLauncherBadges
        $cfgWin.Close()
    })
    $null = $cfgWin.ShowDialog()
})

$BtnIniciar.Add_Click({
    $st = Get-SelectionState
    $psArgs = New-Object System.Collections.Generic.List[string]
    @(
        "-NoExit",
        "-STA",
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$BenchScript`"",
        "-TipoEstacao", $st.Estacao,
        "-Modo", $st.Modo
    ) | ForEach-Object { $psArgs.Add($_) }
    $durTag = [int]$CmbDuracao.SelectedItem.Tag
    if ($durTag -gt 0) { $psArgs.Add("-DuracaoMinutos"); $psArgs.Add("$durTag") }
    if ($ChkQuick.IsChecked) { $psArgs.Add("-Quick") }
    if (-not $ChkLimpeza.IsChecked) {
        $psArgs.Add("-SemLimpeza")
    } elseif (-not $ChkOutrosUsuarios.IsChecked) {
        $psArgs.Add("-SomenteUsuarioAtual")
    }
    if (-not $ChkEnergia.IsChecked) { $psArgs.Add("-SemAltoDesempenho") }
    if (-not $ChkAbasReais.IsChecked) { $psArgs.Add("-SemNavegadorAbas") }
    if (-not $ChkFurOficial.IsChecked) { $psArgs.Add("-SemFurMarkOficial") }
    Add-FuryV3CommonArgs -ArgList $psArgs

    Start-Process -FilePath "powershell.exe" -ArgumentList $psArgs.ToArray() -WorkingDirectory $KitRoot
    $win.Close()
})

if ($TestLoadOnly) {
    $null = $win.FindName("StationTabs")
    $null = $win.FindName("TabNotebook")
    $null = $win.FindName("TabDesktop")
    $null = $win.FindName("ChkOutrosUsuarios")
    $null = $win.FindName("BtnDashboard")
    $null = $win.FindName("BtnLhm")
    $null = $win.FindName("TxtLhmStatus")
    $null = $win.FindName("BtnElevarAdmin")
    $null = $win.FindName("BtnIniciar")
    $null = $win.FindName("TxtPatrimonio")
    $null = $win.FindName("TxtSetor")
    $null = $win.FindName("TxtTecnico")
    $null = $win.FindName("TxtRedeBadge")
    $null = $win.FindName("BtnRaioX")
    $null = $win.FindName("BtnConfig")
    $null = $win.FindName("BtnPawnIo")
    Write-Host ("LAUNCHER_LOAD_OK Estacao={0} Modo={1} FurInstalled={2} LhmInstalled={3} PawnIoInstalled={4} IsAdmin={5} Tabs={6}" -f $DetectedType, (Get-SelectionState).Modo, $FurInstalled, $LhmInstalled, $PawnIoInstalled, $IsAdmin, $StationTabs.Items.Count)
    exit 0
}

$null = $win.ShowDialog()
